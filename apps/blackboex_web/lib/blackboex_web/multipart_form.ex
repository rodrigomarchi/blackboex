defmodule BlackboexWeb.MultipartForm do
  @moduledoc """
  Reads a form with files (`multipart/form-data`) into memory, with each file as a
  `Blackboex.Files.Upload`.

  `Plugs.MultipartParser` leaves the forms of webhooks unread, so the controller reads them only
  after it knows who sends them.
  """

  alias Blackboex.Files
  alias Blackboex.Files.Upload
  alias Plug.Conn
  alias Plug.Conn.Query
  alias Plug.Conn.Utils

  # What is around the files
  @extra 1_000_000
  @max_parts 1_000

  @doc "Whether the request has one."
  @spec form?(Conn.t()) :: boolean()
  def form?(conn) do
    conn
    |> Conn.get_req_header("content-type")
    |> Enum.any?(&match?({:ok, "multipart", _form_data, _params}, Utils.content_type(&1)))
  end

  @doc "All the request has the limit of one file. The error is for people."
  @spec read(Conn.t()) :: {:ok, map(), Conn.t()} | {:error, String.t()}
  def read(conn) do
    next(conn, Files.max_size() + @extra, @max_parts, Query.decode_init())
  rescue
    # Plug raises when the form ends in the middle
    _incomplete in RuntimeError -> {:error, "the form is not complete"}
  end

  defp next(_conn, _left, 0, _form), do: {:error, "the form has too many fields"}

  defp next(conn, left, parts, form) do
    case Conn.read_part_headers(conn) do
      {:ok, headers, conn} ->
        with {:ok, data, conn} <- read_part(conn, left, []) do
          form = add(form, name(headers), data)
          next(conn, left - byte_size(data), parts - 1, form)
        end

      {:done, conn} ->
        {:ok, Query.decode_done(form), conn}

      {:error, :too_large, _conn} ->
        {:error, "the form is not right"}
    end
  end

  defp read_part(conn, left, pieces) do
    case Conn.read_part_body(conn, length: @extra) do
      {:done, _conn} ->
        {:ok, IO.iodata_to_binary(pieces), conn}

      {_more_or_ok, piece, _conn} when byte_size(piece) > left ->
        {:error, "the form is larger than #{Files.size_text(Files.max_size())}"}

      {:more, piece, conn} ->
        read_part(conn, left - byte_size(piece), [pieces, piece])

      {:ok, piece, conn} ->
        {:ok, IO.iodata_to_binary([pieces, piece]), conn}
    end
  end

  defp name(headers) do
    with {_name, disposition} <- List.keyfind(headers, "content-disposition", 0),
         [_form_data, params] <- :binary.split(disposition, ";") do
      Utils.params(params)
    else
      _no_name -> %{}
    end
  end

  # A field for a file that the person left empty
  defp add(form, %{"filename" => ""}, _data), do: form

  defp add(form, %{"name" => name, "filename*" => "utf-8''" <> file}, data),
    do: Query.decode_each({name, %Upload{name: URI.decode(file), content: data}}, form)

  defp add(form, %{"name" => name, "filename" => file}, data),
    do: Query.decode_each({name, %Upload{name: file, content: data}}, form)

  defp add(form, %{"name" => name}, data),
    do: Query.decode_each({name, String.replace_invalid(data)}, form)

  defp add(form, _no_name, _data), do: form
end
