defmodule Blackboex.Knowledge.Reader.Inflate do
  @moduledoc """
  Opens compressed data a part at a time, so the limit of memory of `Blackboex.Knowledge.Reader`
  stops a small file that becomes a very large one.
  """

  @type kind :: :zlib | :raw

  # In a ZIP file there is nothing around the data
  @bits %{zlib: 15, raw: -15}

  @doc "A broken end still has a good start."
  @spec open(binary(), kind()) :: binary()
  def open(data, kind) do
    zlib = :zlib.open()

    try do
      :zlib.inflateInit(zlib, @bits[kind])
      zlib |> parts(data, []) |> Enum.reverse() |> IO.iodata_to_binary()
    after
      :zlib.close(zlib)
    end
  end

  defp parts(zlib, data, done) do
    case next(zlib, data) do
      {:continue, output} -> parts(zlib, [], [output | done])
      {:finished, output} -> [output | done]
      :broken -> done
    end
  end

  defp next(zlib, data) do
    :zlib.safeInflate(zlib, data)
  rescue
    ErlangError -> :broken
  end
end
