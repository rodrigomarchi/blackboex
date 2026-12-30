defmodule Blackboex.Knowledge.Reader.Pdf.Syntax do
  @moduledoc """
  Reads one value of the language of PDF files.

  Texts are `{:text, binary}`, names `{:name, name}` and references `{:ref, number}`. Numbers, lists,
  maps with the names as keys, `true`, `false` and `nil` are as in Elixir. Any other word is
  `{:word, word}`: in the drawing of a page, an instruction.
  """

  @type value ::
          number()
          | boolean()
          | nil
          | {:text, binary()}
          | {:name, String.t()}
          | {:ref, non_neg_integer()}
          | {:word, binary()}
          | [value()]
          | %{String.t() => value()}

  @max_depth 100

  defguardp space?(char) when char in [0, 9, 10, 12, 13, 32]
  defguardp end?(char) when char in ~c"()<>[]{}/%" or space?(char)

  @doc "The next value and the rest. `:end` when there is nothing else."
  @spec read(binary()) :: {value(), binary()} | :end
  def read(data) do
    case value(data, 0) do
      {:close, _bracket, rest} -> read(rest)
      result -> result
    end
  end

  defp value(<<char, rest::binary>>, depth) when space?(char), do: value(rest, depth)
  defp value("%" <> rest, depth), do: rest |> skip_line() |> value(depth)
  defp value("", _depth), do: :end
  defp value(_data, depth) when depth > @max_depth, do: :end
  defp value("/" <> rest, _depth), do: name(rest)
  defp value("(" <> rest, _depth), do: text(rest, 0, [])
  defp value("<<" <> rest, depth), do: map(rest, depth, [])
  defp value("<" <> rest, _depth), do: hex(rest)
  defp value(">>" <> rest, _depth), do: {:close, :map, rest}
  defp value("[" <> rest, depth), do: list(rest, depth, [])
  defp value("]" <> rest, _depth), do: {:close, :list, rest}
  defp value(<<char, rest::binary>>, depth) when char in ~c")>{}", do: value(rest, depth)

  defp value(data, _depth) do
    {word, rest} = word(data, 0)

    case number(word) do
      nil -> {constant(word), rest}
      number when is_integer(number) and number >= 0 -> reference(number, rest)
      number -> {number, rest}
    end
  end

  defp word(data, size) do
    case data do
      <<_word::binary-size(^size), char, _rest::binary>> when not end?(char) ->
        word(data, size + 1)

      <<word::binary-size(^size), rest::binary>> ->
        {word, rest}
    end
  end

  defp constant("true"), do: true
  defp constant("false"), do: false
  defp constant("null"), do: nil
  defp constant(word), do: {:word, word}

  # Some programs write "+5", ".5", "5." and "--5"
  defp number(<<char, _rest::binary>> = word) when char in ~c"+-.0123456789" do
    case Integer.parse(word) do
      {number, ""} -> number
      _other -> decimal(word)
    end
  end

  defp number(_word), do: nil

  defp decimal(word) do
    case Regex.run(~r/\A([+-]*)(\d*)\.?(\d*)\z/, word) do
      [_all, _sign, "", ""] ->
        nil

      [_all, sign, whole, part] ->
        number = String.to_float("0#{whole}.#{String.slice(part, 0, 10)}0")
        if sign =~ "-", do: -number, else: number

      nil ->
        nil
    end
  end

  # "12 0 R"
  defp reference(number, rest) do
    case Regex.run(
           ~r/\A\s+\d{1,5}\s+R(?=[\s\/<>\[\]()]|\z)/,
           binary_part(rest, 0, min(byte_size(rest), 20))
         ) do
      [found] ->
        {{:ref, number}, binary_part(rest, byte_size(found), byte_size(rest) - byte_size(found))}

      nil ->
        {number, rest}
    end
  end

  defp name(data) do
    {word, rest} = word(data, 0)

    name =
      Regex.replace(~r/#([0-9a-fA-F]{2})/, word, fn _all, code ->
        <<String.to_integer(code, 16)>>
      end)

    {{:name, name}, rest}
  end

  defp list(data, depth, done) do
    case value(data, depth + 1) do
      {:close, :list, rest} -> {Enum.reverse(done), rest}
      {:close, :map, rest} -> list(rest, depth, done)
      :end -> :end
      {value, rest} -> list(rest, depth, [value | done])
    end
  end

  defp map(data, depth, done) do
    case value(data, depth + 1) do
      {:close, :map, rest} -> {done |> Enum.reverse() |> pairs(), rest}
      {:close, :list, rest} -> map(rest, depth, done)
      :end -> :end
      {value, rest} -> map(rest, depth, [value | done])
    end
  end

  defp pairs(values),
    do: for([{:name, name}, value] <- Enum.chunk_every(values, 2), into: %{}, do: {name, value})

  # ── Texts ────────────────────────────────────────────────────

  defp text(")" <> rest, 0, done),
    do: {{:text, done |> Enum.reverse() |> IO.iodata_to_binary()}, rest}

  defp text(")" <> rest, depth, done), do: text(rest, depth - 1, [?) | done])
  defp text("(" <> rest, depth, done), do: text(rest, depth + 1, [?( | done])
  defp text("\\\r\n" <> rest, depth, done), do: text(rest, depth, done)

  defp text(<<"\\", char, rest::binary>>, depth, done) when char in ~c"\r\n",
    do: text(rest, depth, done)

  defp text(<<"\\", digit, rest::binary>>, depth, done) when digit in ?0..?7 do
    {code, rest} = octal(rest, digit - ?0, 2)
    text(rest, depth, [rem(code, 256) | done])
  end

  defp text(<<"\\", char, rest::binary>>, depth, done),
    do: text(rest, depth, [escaped(char) | done])

  defp text(<<char, rest::binary>>, depth, done), do: text(rest, depth, [char | done])
  defp text("", _depth, _done), do: :end

  defp octal(<<digit, rest::binary>>, code, left) when left > 0 and digit in ?0..?7,
    do: octal(rest, code * 8 + digit - ?0, left - 1)

  defp octal(rest, code, _left), do: {code, rest}

  defp escaped(?n), do: ?\n
  defp escaped(?r), do: ?\r
  defp escaped(?t), do: ?\t
  defp escaped(?b), do: ?\b
  defp escaped(?f), do: ?\f
  defp escaped(char), do: char

  defp hex(data) do
    case :binary.split(data, ">") do
      [code, rest] -> {{:text, from_hex(code)}, rest}
      [_no_end] -> :end
    end
  end

  @doc "The bytes of a text in hexadecimal. A last digit alone counts as if it had a zero after it."
  @spec from_hex(binary()) :: binary()
  def from_hex(code) do
    code = Regex.replace(~r/[^0-9a-fA-F]/, code, "")
    code = if rem(byte_size(code), 2) == 1, do: code <> "0", else: code
    Base.decode16!(code, case: :mixed)
  end

  defp skip_line(data) do
    case :binary.split(data, ["\n", "\r"]) do
      [_comment, rest] -> rest
      [_last] -> ""
    end
  end
end
