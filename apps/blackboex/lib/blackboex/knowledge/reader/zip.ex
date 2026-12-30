defmodule Blackboex.Knowledge.Reader.Zip do
  @moduledoc "One file from inside a ZIP file, in memory. The others stay closed."

  alias Blackboex.Knowledge.Reader.Inflate

  @spec read(binary(), String.t()) :: {:ok, binary()} | :error
  def read(data, name) do
    with [_ | _] = ends <- :binary.matches(data, "PK\x05\x06"),
         {start, _length} = List.last(ends),
         <<_::binary-size(^start), "PK", 5, 6, _::48, _count::16, _size::32, list::little-32,
           _::binary>> <- data,
         <<_::binary-size(^list), files::binary>> <- data do
      find(files, name, data)
    else
      _not_a_zip -> :error
    end
  end

  # The list at the end says where each file starts
  defp find(
         <<"PK", 1, 2, _::48, method::little-16, _::64, size::little-32, _::32,
           name_size::little-16, extra::little-16, comment::little-16, _::64, start::little-32,
           name::binary-size(name_size), _::binary-size(extra), _::binary-size(comment),
           rest::binary>>,
         wanted,
         data
       ) do
    if name == wanted, do: content(data, start, size, method), else: find(rest, wanted, data)
  end

  defp find(_end, _wanted, _data), do: :error

  defp content(data, start, size, method) do
    case data do
      <<_::binary-size(^start), "PK", 3, 4, _::176, name::little-16, extra::little-16,
        _::binary-size(name), _::binary-size(extra), content::binary-size(^size), _::binary>> ->
        unpack(method, content)

      _broken ->
        :error
    end
  end

  defp unpack(0, content), do: {:ok, content}
  defp unpack(8, content), do: {:ok, Inflate.open(content, :raw)}
  defp unpack(_unknown, _content), do: :error
end
