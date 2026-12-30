defmodule Blackboex.Knowledge.Reader.Pdf.Objects do
  @moduledoc """
  The objects of a PDF file.

  A PDF file has an index of its objects, which many programs write wrong. This reads the file from
  the start instead, and the last object with a number is the one that counts.
  """

  alias Blackboex.Knowledge.Reader.Inflate
  alias Blackboex.Knowledge.Reader.Pdf.Syntax

  defstruct objects: %{}, root: nil, protected?: false

  @type stream :: {:stream, %{String.t() => Syntax.value()}, binary()}
  @type t :: %__MODULE__{
          objects: %{non_neg_integer() => Syntax.value() | stream()},
          root: Syntax.value(),
          protected?: boolean()
        }

  @spec load(binary()) :: t()
  def load(data) do
    file = scan(data, %__MODULE__{}) |> trailers(data)

    for {_id, {:stream, %{"Type" => {:name, "ObjStm"}}, _data} = stream} <- file.objects,
        not file.protected?,
        reduce: file do
      file -> %{file | objects: Map.merge(inside(file, stream), file.objects)}
    end
  end

  @doc "The value, or the one that a reference points to."
  @spec get(t(), Syntax.value() | stream()) :: Syntax.value() | stream()
  def get(file, value), do: get(file, value, 0)

  defp get(file, {:ref, number}, depth) when depth < 20,
    do: get(file, file.objects[number], depth + 1)

  defp get(_file, {:ref, _number}, _depth), do: nil
  defp get(_file, value, _depth), do: value

  @doc "The content of a stream, open. Empty when it is an image, or when it is broken."
  @spec content(t(), Syntax.value() | stream()) :: binary()
  def content(file, value) do
    case get(file, value) do
      {:stream, info, data} ->
        filters = file |> get(info["Filter"]) |> List.wrap()
        params = file |> get(info["DecodeParms"]) |> List.wrap()

        filters
        |> Enum.with_index()
        |> Enum.reduce(data, fn {filter, index}, data ->
          open(get(file, filter), data, get(file, Enum.at(params, index)) || %{}, file)
        end)

      _no_content ->
        ""
    end
  end

  # ── The file ─────────────────────────────────────────────────

  defp scan(data, file) do
    with [{start, size}, {at, length}] <-
           Regex.run(~r/(\d{1,10})\s+\d{1,5}\s+obj\b/, data, return: :index),
         number = data |> binary_part(at, length) |> String.to_integer(),
         rest = from(data, start + size),
         {value, rest} <- Syntax.read(rest) do
      {value, rest} = with_stream(value, rest, file)
      scan(rest, %{file | objects: Map.put(file.objects, number, value)})
    else
      _the_end -> file
    end
  end

  defp from(data, at), do: binary_part(data, at, byte_size(data) - at)

  defp with_stream(%{} = info, rest, file) do
    case Regex.run(~r/\A\s*stream\r?\n?/, binary_part(rest, 0, min(byte_size(rest), 40))) do
      [start] ->
        {data, rest} = rest |> from(byte_size(start)) |> stream_data(get(file, info["Length"]))
        {{:stream, info, data}, rest}

      nil ->
        {info, rest}
    end
  end

  defp with_stream(value, rest, _file), do: {value, rest}

  # The length can be wrong, or in an object that comes later
  defp stream_data(data, length)
       when is_integer(length) and length >= 0 and length <= byte_size(data) do
    rest = from(data, length)

    if Regex.match?(~r/\A\s*endstream/, binary_part(rest, 0, min(byte_size(rest), 20))),
      do: {binary_part(data, 0, length), rest},
      else: stream_data(data, nil)
  end

  defp stream_data(data, _no_length) do
    case :binary.split(data, "endstream") do
      [content, rest] -> {content, rest}
      [content] -> {content, ""}
    end
  end

  # The end of the file, in its two forms. The last one counts
  defp trailers(file, data) do
    old =
      for [{at, size}] <- Regex.scan(~r/\btrailer\b/, data, return: :index),
          {%{} = trailer, _rest} <- [Syntax.read(from(data, at + size))],
          do: trailer

    new =
      for {_id, {:stream, %{"Type" => {:name, "XRef"}} = info, _data}} <- file.objects, do: info

    trailers = new ++ old

    %{
      file
      | root: trailers |> Enum.reverse() |> Enum.find_value(& &1["Root"]) || catalog(file),
        protected?: Enum.any?(trailers, &(&1["Encrypt"] != nil))
    }
  end

  defp catalog(file) do
    Enum.find_value(file.objects, fn
      {number, %{"Type" => {:name, "Catalog"}}} -> {:ref, number}
      _other -> nil
    end)
  end

  # Many small objects in one stream: the numbers and places first, and then the objects
  defp inside(file, {:stream, info, _data} = stream) do
    content = content(file, stream)

    with first when is_integer(first) and first <= byte_size(content) <- get(file, info["First"]) do
      content
      |> binary_part(0, first)
      |> String.split()
      |> Enum.map(&String.to_integer/1)
      |> Enum.chunk_every(2, 2, :discard)
      |> Enum.flat_map(fn [number, at] -> object_at(content, number, first + at) end)
      |> Map.new()
    else
      _broken -> %{}
    end
  rescue
    ArgumentError -> %{}
  end

  defp object_at(content, number, at) when at <= byte_size(content) do
    case Syntax.read(from(content, at)) do
      {value, _rest} -> [{number, value}]
      :end -> []
    end
  end

  defp object_at(_content, _number, _at), do: []

  # ── Filters ──────────────────────────────────────────────────

  defp open({:name, name}, data, params, file) when name in ["FlateDecode", "Fl"],
    do: data |> Inflate.open(:zlib) |> unpredict(params, file)

  defp open({:name, name}, data, _params, _file) when name in ["ASCIIHexDecode", "AHx"],
    do: data |> :binary.split(">") |> hd() |> Syntax.from_hex()

  defp open({:name, name}, data, _params, _file) when name in ["ASCII85Decode", "A85"],
    do: data |> :binary.split("~>") |> hd() |> ascii85(<<>>, [])

  defp open(_image, _data, _params, _file), do: ""

  defp unpredict(data, params, file) do
    case get(file, params["Predictor"]) do
      predictor when is_integer(predictor) and predictor >= 10 ->
        columns = get(file, params["Columns"]) || 1
        colors = get(file, params["Colors"]) || 1
        bits = get(file, params["BitsPerComponent"]) || 8
        pixel = max(div(colors * bits, 8), 1)
        width = div(columns * colors * bits + 7, 8)
        rows(data, width, pixel, :binary.copy(<<0>>, width), [])

      _none ->
        data
    end
  end

  defp rows(data, width, pixel, above, done) do
    case data do
      <<kind, row::binary-size(^width), rest::binary>> ->
        row = row(kind, row, above, pixel)
        rows(rest, width, pixel, row, [row | done])

      _the_end ->
        done |> Enum.reverse() |> IO.iodata_to_binary()
    end
  end

  defp row(0, row, _above, _pixel), do: row

  defp row(kind, row, above, pixel) do
    zeros = List.duplicate(0, pixel)
    above = :binary.bin_to_list(above)

    # The last `pixel` bytes of this row and of the one above, from the oldest
    {row, _state} =
      row
      |> :binary.bin_to_list()
      |> Enum.zip(above)
      |> Enum.map_reduce({zeros, zeros}, fn {byte, up}, {[left | lefts], [corner | corners]} ->
        byte = rem(byte + guess(kind, left, up, corner), 256)
        {byte, {lefts ++ [byte], corners ++ [up]}}
      end)

    :binary.list_to_bin(row)
  end

  defp guess(1, left, _up, _corner), do: left
  defp guess(2, _left, up, _corner), do: up
  defp guess(3, left, up, _corner), do: div(left + up, 2)

  defp guess(4, left, up, corner) do
    guess = left + up - corner
    Enum.min_by([left, up, corner], &abs(guess - &1))
  end

  defp guess(_unknown, _left, _up, _corner), do: 0

  defp ascii85(<<"z", rest::binary>>, done, []), do: ascii85(rest, done <> <<0::32>>, [])

  defp ascii85(<<char, rest::binary>>, done, group) when char in ?!..?u do
    case [char - ?! | group] do
      [e, d, c, b, a] -> ascii85(rest, done <> group85([a, b, c, d, e]), [])
      group -> ascii85(rest, done, group)
    end
  end

  defp ascii85(<<_space, rest::binary>>, done, group), do: ascii85(rest, done, group)
  defp ascii85("", done, group) when length(group) < 2, do: done

  defp ascii85("", done, group) do
    missing = 5 - length(group)
    full = Enum.reverse(group) ++ List.duplicate(84, missing)
    done <> binary_part(group85(full), 0, 4 - missing)
  end

  defp group85(digits), do: <<Enum.reduce(digits, 0, &(&2 * 85 + &1))::32>>
end
