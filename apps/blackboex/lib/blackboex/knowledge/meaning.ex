defmodule Blackboex.Knowledge.Meaning do
  @moduledoc "The numbers that a provider gives for the meaning of a text."

  @type vector :: binary()

  @doc "The vector with the length one, as 32 bit numbers, and one bit for the sign of each number."
  @spec encode([number()]) :: {vector(), bitstring()}
  def encode(numbers) do
    length = numbers |> Enum.reduce(0.0, &(&1 * &1 + &2)) |> :math.sqrt()
    length = if length == 0.0, do: 1.0, else: length

    {for(number <- numbers, into: <<>>, do: <<number / length::float-32>>),
     for(number <- numbers, into: <<>>, do: if(number > 0, do: <<1::1>>, else: <<0::1>>))}
  end

  @doc "From -1, the opposite, to 1, the same."
  @spec similarity(vector(), vector()) :: float()
  def similarity(a, b), do: sum(a, b, 0.0)

  defp sum(<<a::float-32, rest_a::binary>>, <<b::float-32, rest_b::binary>>, total),
    do: sum(rest_a, rest_b, total + a * b)

  defp sum(_a, _b, total), do: total
end
