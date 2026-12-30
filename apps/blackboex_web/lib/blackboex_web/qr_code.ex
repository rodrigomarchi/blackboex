defmodule BlackboexWeb.QrCode do
  @moduledoc """
  A QR code from a text, as the squares to draw (ISO/IEC 18004).

  Only what an address needs: bytes, up to 230 of them, with the lowest level of correction, which is
  enough for a screen. The mask is always the first one: a reader accepts any.
  """

  import Bitwise

  # Version => {bytes of correction in a block, bytes of data of each block, centers of alignment}
  @versions %{
    1 => {7, [19], []},
    2 => {10, [34], [6, 18]},
    3 => {15, [55], [6, 22]},
    4 => {20, [80], [6, 26]},
    5 => {26, [108], [6, 30]},
    6 => {18, [68, 68], [6, 34]},
    7 => {20, [78, 78], [6, 22, 38]},
    8 => {24, [97, 97], [6, 24, 42]},
    9 => {30, [116, 116], [6, 26, 46]}
  }

  @doc "The number of squares of a side, and the position `{row, column}` of the dark ones."
  @spec encode(String.t()) :: %{
          size: pos_integer(),
          dark: [{non_neg_integer(), non_neg_integer()}]
        }
  def encode(text) do
    version = Enum.find(1..9, &(byte_size(text) + 2 <= capacity(&1)))
    size = 17 + 4 * version
    fixed = version |> patterns(size) |> Map.merge(information(version, size))

    bits = for <<bit::1 <- codewords(text, version)>>, do: bit
    data = size |> path() |> Enum.reject(&is_map_key(fixed, &1)) |> fill(bits)

    dark = for {position, 1} <- Map.merge(data, fixed), do: position
    %{size: size, dark: Enum.sort(dark)}
  end

  defp capacity(version) do
    {_correction, blocks, _centers} = @versions[version]
    Enum.sum(blocks)
  end

  # ── Data ─────────────────────────────────────────────────────

  defp codewords(text, version) do
    {correction, blocks, _centers} = @versions[version]
    # The kind (bytes), the length, the text, and the end
    data = <<4::4, byte_size(text)::8, text::binary, 0::4>>
    data = data <> padding(capacity(version) - byte_size(data))

    {blocks, ""} =
      Enum.map_reduce(blocks, data, fn length, data ->
        <<block::binary-size(^length), rest::binary>> = data
        {:binary.bin_to_list(block), rest}
      end)

    # The first byte of each block, then the second one...
    corrections = Enum.map(blocks, &correct(&1, correction))
    for part <- [blocks, corrections], bytes <- Enum.zip(part), into: "", do: join(bytes)
  end

  defp join(bytes), do: bytes |> Tuple.to_list() |> :binary.list_to_bin()

  defp padding(count), do: <<0xEC, 0x11>> |> :binary.copy(count) |> binary_part(0, count)

  # ── Correction of errors (Reed-Solomon) ──────────────────────

  defp correct(block, count) do
    [_one | generator] =
      Enum.reduce(0..(count - 1), [1], fn power, polynomial ->
        shifted = Enum.map([0 | polynomial], &multiply(&1, power_of_two(power)))
        Enum.zip_with(polynomial ++ [0], shifted, &bxor/2)
      end)

    Enum.reduce(block, List.duplicate(0, count), fn byte, [first | rest] ->
      factor = bxor(byte, first)
      Enum.zip_with(rest ++ [0], generator, &bxor(&1, multiply(&2, factor)))
    end)
  end

  defp power_of_two(power), do: Enum.reduce(List.duplicate(2, power), 1, &multiply/2)

  defp multiply(_a, 0), do: 0

  defp multiply(a, b) do
    double = if a >= 128, do: bxor(a * 2, 0x11D), else: a * 2
    rest = multiply(double, b >>> 1)
    if (b &&& 1) == 1, do: bxor(a, rest), else: rest
  end

  # ── What is always in the same place ─────────────────────────

  defp patterns(version, size) do
    {_correction, _blocks, centers} = @versions[version]

    timing =
      for n <- 8..(size - 9),
          position <- [{6, n}, {n, 6}],
          into: %{},
          do: {position, 1 - rem(n, 2)}

    alignments =
      for row <- centers,
          column <- centers,
          not corner?(row, column, size),
          square <- rings(row, column, 2),
          into: %{},
          do: square

    finders =
      for {row, column} <- [{3, 3}, {3, size - 4}, {size - 4, 3}],
          {{r, c}, _dark} = square <- rings(row, column, 4),
          r in 0..(size - 1)//1 and c in 0..(size - 1)//1,
          into: %{},
          do: square

    timing |> Map.merge(alignments) |> Map.merge(finders)
  end

  defp corner?(row, column, size) do
    (row < 9 and column < 9) or (row < 9 and column > size - 10) or
      (row > size - 10 and column < 9)
  end

  # Squares inside squares: only the second ring, and the fourth, are light
  defp rings(row, column, radius) do
    light = if radius == 4, do: [2, 4], else: [1]

    for r <- -radius..radius, c <- -radius..radius do
      ring = max(abs(r), abs(c))
      {{row + r, column + c}, if(ring in light, do: 0, else: 1)}
    end
  end

  # The level of correction and the mask, twice, and the version of the big ones
  defp information(version, size) do
    # Level L is 01, and the mask is 000
    format = bxor(with_remainder(0b01000, 10, 0x537), 0x5412)

    first =
      for(n <- 0..5, do: {n, 8}) ++ [{7, 8}, {8, 8}, {8, 7}] ++ for n <- 5..0//-1, do: {8, n}

    second = for(n <- 1..8, do: {8, size - n}) ++ for n <- 7..1//-1, do: {size - n, 8}

    [first, second]
    |> Enum.flat_map(&bits(&1, format))
    |> Map.new()
    |> Map.put({size - 8, 8}, 1)
    |> Map.merge(version_bits(version, size))
  end

  defp version_bits(version, _size) when version < 7, do: %{}

  defp version_bits(version, size) do
    positions = for a <- 0..5, b <- (size - 11)..(size - 9), do: {a, b}
    turned = for {a, b} <- positions, do: {b, a}
    bits = with_remainder(version, 12, 0x1F25)
    Map.new(bits(positions, bits) ++ bits(turned, bits))
  end

  # The first position has the lowest bit
  defp bits(positions, number),
    do: for({position, n} <- Enum.with_index(positions), do: {position, number >>> n &&& 1})

  defp with_remainder(number, degree, generator) do
    remainder =
      Enum.reduce(1..degree, number, fn _step, rest ->
        rest = rest <<< 1
        if (rest >>> degree &&& 1) == 1, do: bxor(rest, generator), else: rest
      end)

    bor(number <<< degree, remainder)
  end

  # ── Where the data goes ──────────────────────────────────────

  # Two columns at a time, from the right, up and then down. The timing column does not count
  defp path(size) do
    columns = for column <- (size - 1)..0//-2, do: column
    columns = Enum.map(columns, &if(&1 <= 6, do: &1 - 1, else: &1))

    for {column, turn} <- Enum.with_index(columns),
        row <- if(rem(turn, 2) == 0, do: (size - 1)..0//-1, else: 0..(size - 1)),
        c <- [column, column - 1],
        c >= 0,
        do: {row, c}
  end

  defp fill(positions, bits) do
    positions
    |> Enum.zip(Stream.concat(bits, Stream.cycle([0])))
    |> Map.new(fn {{row, column} = position, bit} ->
      {position, if(rem(row + column, 2) == 0, do: 1 - bit, else: bit)}
    end)
  end
end
