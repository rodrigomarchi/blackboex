defmodule Blackboex.Knowledge.Reader.Pdf.Font do
  @moduledoc """
  Which letters a code of a font is, and how wide each one is.

  Most files say it in a table, `ToUnicode`. The others use one of the old encodings, sometimes with
  the name of some letters.
  """

  alias Blackboex.Knowledge.Reader.Pdf.Objects
  alias Blackboex.Knowledge.Reader.Pdf.Syntax

  defstruct bytes: 1, letters: %{}, unicode?: false, widths: %{}, width: 500, unit: 0.001

  @type t :: %__MODULE__{}
  @type glyph :: {text :: String.t(), width :: number(), space? :: boolean()}

  @windows Enum.zip(
             0x80..0x9F,
             String.graphemes("€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008DŽ\u008F\u0090‘’“”•–—˜™š›œ\u009DžŸ")
           )
  @mac Enum.zip(
         0x80..0xFF,
         String.graphemes(
           "\u00C4\u00C5\u00C7\u00C9\u00D1\u00D6\u00DC\u00E1\u00E0\u00E2\u00E4\u00E3\u00E5\u00E7\u00E9\u00E8" <>
             "\u00EA\u00EB\u00ED\u00EC\u00EE\u00EF\u00F1\u00F3\u00F2\u00F4\u00F6\u00F5\u00FA\u00F9\u00FB\u00FC" <>
             "\u2020\u00B0\u00A2\u00A3\u00A7\u2022\u00B6\u00DF\u00AE\u00A9\u2122\u00B4\u00A8\u2260\u00C6\u00D8" <>
             "\u221E\u00B1\u2264\u2265\u00A5\u00B5\u2202\u2211\u220F\u03C0\u222B\u00AA\u00BA\u03A9\u00E6\u00F8" <>
             "\u00BF\u00A1\u00AC\u221A\u0192\u2248\u2206\u00AB\u00BB\u2026\u00A0\u00C0\u00C3\u00D5\u0152\u0153" <>
             "\u2013\u2014\u201C\u201D\u2018\u2019\u00F7\u25CA\u00FF\u0178\u2044\u20AC\u2039\u203A\uFB01\uFB02" <>
             "\u2021\u00B7\u201A\u201E\u2030\u00C2\u00CA\u00C1\u00CB\u00C8\u00CD\u00CE\u00CF\u00CC\u00D3\u00D4" <>
             "\uF8FF\u00D2\u00DA\u00DB\u00D9\u0131\u02C6\u02DC\u00AF\u02D8\u02D9\u02DA\u00B8\u02DD\u02DB\u02C7"
         )
       )

  @names %{
    "space" => " ",
    "exclam" => "!",
    "quotedbl" => "\"",
    "numbersign" => "#",
    "dollar" => "$",
    "percent" => "%",
    "ampersand" => "&",
    "quotesingle" => "'",
    "quoteright" => "’",
    "quoteleft" => "‘",
    "parenleft" => "(",
    "parenright" => ")",
    "asterisk" => "*",
    "plus" => "+",
    "comma" => ",",
    "hyphen" => "-",
    "minus" => "−",
    "period" => ".",
    "slash" => "/",
    "zero" => "0",
    "one" => "1",
    "two" => "2",
    "three" => "3",
    "four" => "4",
    "five" => "5",
    "six" => "6",
    "seven" => "7",
    "eight" => "8",
    "nine" => "9",
    "colon" => ":",
    "semicolon" => ";",
    "less" => "<",
    "equal" => "=",
    "greater" => ">",
    "question" => "?",
    "at" => "@",
    "bracketleft" => "[",
    "backslash" => "\\",
    "bracketright" => "]",
    "asciicircum" => "^",
    "underscore" => "_",
    "grave" => "`",
    "braceleft" => "{",
    "bar" => "|",
    "braceright" => "}",
    "asciitilde" => "~",
    "quotedblleft" => "“",
    "quotedblright" => "”",
    "quotedblbase" => "„",
    "quotesinglbase" => "‚",
    "guillemotleft" => "«",
    "guillemotright" => "»",
    "endash" => "–",
    "emdash" => "—",
    "bullet" => "•",
    "ellipsis" => "…",
    "fi" => "fi",
    "fl" => "fl",
    "ff" => "ff",
    "ffi" => "ffi",
    "ffl" => "ffl",
    "germandbls" => "ß",
    "ae" => "æ",
    "AE" => "Æ",
    "oe" => "œ",
    "OE" => "Œ",
    "oslash" => "ø",
    "Oslash" => "Ø",
    "lslash" => "ł",
    "Lslash" => "Ł",
    "eth" => "ð",
    "thorn" => "þ",
    "dotlessi" => "ı",
    "ordfeminine" => "ª",
    "ordmasculine" => "º",
    "degree" => "°",
    "section" => "§",
    "paragraph" => "¶",
    "copyright" => "©",
    "registered" => "®",
    "trademark" => "™",
    "Euro" => "€",
    "sterling" => "£",
    "yen" => "¥",
    "cent" => "¢",
    "exclamdown" => "¡",
    "questiondown" => "¿",
    "multiply" => "×",
    "divide" => "÷",
    "plusminus" => "±",
    "periodcentered" => "·",
    "nbspace" => " ",
    "onehalf" => "½",
    "onequarter" => "¼",
    "threequarters" => "¾",
    "mu" => "µ"
  }

  @accents %{
    "grave" => "\u0300",
    "acute" => "\u0301",
    "circumflex" => "\u0302",
    "tilde" => "\u0303",
    "macron" => "\u0304",
    "breve" => "\u0306",
    "dotaccent" => "\u0307",
    "dieresis" => "\u0308",
    "ring" => "\u030A",
    "hungarumlaut" => "\u030B",
    "caron" => "\u030C",
    "cedilla" => "\u0327",
    "ogonek" => "\u0328"
  }

  @spec load(Objects.t(), Syntax.value()) :: t()
  def load(file, value) do
    case Objects.get(file, value) do
      %{"Subtype" => {:name, "Type0"}} = font -> composite(file, font)
      %{} = font -> simple(file, font)
      _missing -> %__MODULE__{letters: windows()}
    end
  end

  @doc "The letters of a text of the drawing. A code that nobody explains is an empty text."
  @spec glyphs(t(), binary()) :: [glyph()]
  def glyphs(%{bytes: 2} = font, data),
    do: for(<<code::16 <- data>>, do: {letter(font, code), width(font, code), false})

  def glyphs(font, data),
    do: for(<<code <- data>>, do: {letter(font, code), width(font, code), code == 32})

  defp letter(%{unicode?: true, letters: letters}, code) when not is_map_key(letters, code),
    do: utf16(<<code::16>>)

  defp letter(font, code), do: Map.get(font.letters, code, "")

  defp width(font, code), do: Map.get(font.widths, code, font.width) * font.unit

  # ── Simple: one byte for each letter ─────────────────────────

  defp simple(file, font) do
    {_sizes, letters} = table(file, font["ToUnicode"])
    first = number(Objects.get(file, font["FirstChar"]), 0)
    widths = file |> Objects.get(font["Widths"]) |> List.wrap()

    %__MODULE__{
      letters: Map.merge(encoding(file, Objects.get(file, font["Encoding"])), letters),
      widths:
        for(
          {width, index} <- Enum.with_index(widths),
          into: %{},
          do: {first + index, number(Objects.get(file, width), 500)}
        ),
      unit: unit(Objects.get(file, font["FontMatrix"]))
    }
  end

  defp unit([unit | _rest]) when is_number(unit) and unit != 0, do: unit
  defp unit(_none), do: 0.001

  defp encoding(_file, {:name, "MacRomanEncoding"}), do: mac()

  defp encoding(file, %{} = encoding) do
    base = encoding(file, Objects.get(file, encoding["BaseEncoding"]))

    {letters, _code} =
      file
      |> Objects.get(encoding["Differences"])
      |> List.wrap()
      |> Enum.reduce({base, 0}, fn
        {:name, name}, {letters, code} -> {Map.put(letters, code, named(name)), code + 1}
        code, {letters, _code} when is_integer(code) -> {letters, code}
        _other, state -> state
      end)

    letters
  end

  defp encoding(_file, _windows_or_none), do: windows()

  defp windows, do: Map.merge(latin(), Map.new(@windows))
  defp mac, do: Map.merge(latin(), Map.new(@mac))
  defp latin, do: Map.new(32..255, &{&1, <<&1::utf8>>})

  defp named(name) do
    name = name |> String.split(".") |> hd()

    cond do
      is_map_key(@names, name) -> @names[name]
      byte_size(name) == 1 -> name
      true -> accented(name) || by_code(name) || ""
    end
  end

  defp accented(<<letter, accent::binary>>) when is_map_key(@accents, accent),
    do: String.normalize(<<letter>> <> @accents[accent], :nfc)

  defp accented(_name), do: nil

  defp by_code(name) do
    case Regex.run(~r/\Au(?:ni)?([0-9A-F]{4})/, name) do
      [_all, code] -> code |> Base.decode16!() |> utf16()
      nil -> nil
    end
  end

  # ── Composite: usually two bytes for each letter ─────────────

  defp composite(file, font) do
    {sizes, letters} = table(file, font["ToUnicode"])
    inside = file |> Objects.get(font["DescendantFonts"]) |> List.wrap() |> List.first()
    inside = if is_map(Objects.get(file, inside)), do: Objects.get(file, inside), else: %{}

    %__MODULE__{
      bytes: if(sizes == [1], do: 1, else: 2),
      letters: letters,
      unicode?: unicode?(Objects.get(file, font["Encoding"])),
      widths: file |> Objects.get(inside["W"]) |> List.wrap() |> widths(file, %{}),
      width: number(Objects.get(file, inside["DW"]), 1000)
    }
  end

  # The codes of these tables are already the letters
  defp unicode?({:name, name}), do: name =~ ~r/UCS2|UTF16/
  defp unicode?(_other), do: false

  # `first [w w w]` or `first last w`
  defp widths([first, second | rest], file, widths) when is_integer(first) do
    case {Objects.get(file, second), rest} do
      {list, _rest} when is_list(list) ->
        list =
          for {width, index} <- Enum.with_index(list), do: {first + index, number(width, 1000)}

        widths(rest, file, Map.merge(widths, Map.new(list)))

      {last, [width | rest]} when last in first..0xFFFF//1 ->
        widths(rest, file, Map.merge(widths, Map.new(first..last, &{&1, number(width, 1000)})))

      _wrong ->
        widths
    end
  end

  defp widths(_end, _file, widths), do: widths

  defp number(number, _default) when is_number(number), do: number
  defp number(_other, default), do: default

  # ── ToUnicode ────────────────────────────────────────────────

  # The sizes of the codes, in bytes, and the letters by code
  defp table(file, value), do: file |> Objects.content(value) |> table([], {[], %{}})

  defp table(data, values, {sizes, letters} = done) do
    case Syntax.read(data) do
      :end ->
        {Enum.uniq(sizes), letters}

      {{:word, "begin" <> _what}, rest} ->
        table(rest, [], done)

      {{:word, "endcodespacerange"}, rest} ->
        table(rest, [], {for({:text, code} <- values, do: byte_size(code)) ++ sizes, letters})

      {{:word, "endbfchar"}, rest} ->
        table(rest, [], {sizes, values |> Enum.reverse() |> characters() |> Enum.into(letters)})

      {{:word, "endbfrange"}, rest} ->
        table(rest, [], {sizes, values |> Enum.reverse() |> ranges() |> Enum.into(letters)})

      {value, rest} ->
        table(rest, [value | values], done)
    end
  end

  defp characters(values) do
    for [{:text, code}, {:text, letters}] <- Enum.chunk_every(values, 2),
        do: {:binary.decode_unsigned(code), utf16(letters)}
  end

  defp ranges(values), do: values |> Enum.chunk_every(3) |> Enum.flat_map(&range/1)

  defp range([{:text, first}, {:text, last}, to]) do
    [first, last] = Enum.map([first, last], &:binary.decode_unsigned/1)
    codes = first..min(last, first + 0xFFFF)//1

    case to do
      {:text, letters} ->
        Enum.map(codes, &{&1, letters |> next(&1 - first) |> utf16()})

      list when is_list(list) ->
        for {code, {:text, letters}} <- Enum.zip(codes, list), do: {code, utf16(letters)}

      _wrong ->
        []
    end
  end

  defp range(_wrong), do: []

  # Only the last letter changes along a range
  defp next(letters, step) when byte_size(letters) >= 2 do
    start = binary_part(letters, 0, byte_size(letters) - 2)
    <<last::16>> = binary_part(letters, byte_size(letters), -2)
    <<start::binary, last + step::16>>
  end

  defp next(<<letter>>, step), do: <<letter + step::16>>
  defp next("", _step), do: ""

  defp utf16(<<letter>>), do: utf16(<<letter::16>>)

  defp utf16(data) do
    case :unicode.characters_to_binary(data, {:utf16, :big}) do
      text when is_binary(text) -> text
      {_problem, text, _rest} -> text
    end
  end
end
