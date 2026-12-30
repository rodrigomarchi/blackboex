defmodule BlackboexWeb.Plugs.MultipartParser do
  @moduledoc """
  The usual parser of forms with files, except in the addresses of flows. There the controller reads
  the form (`BlackboexWeb.MultipartForm`), after it knows who sends it.
  """

  @behaviour Plug.Parsers

  alias Plug.Parsers.MULTIPART

  @impl true
  @spec init(keyword()) :: term()
  defdelegate init(options), to: MULTIPART

  @impl true
  @spec parse(Plug.Conn.t(), String.t(), String.t(), Plug.Conn.Utils.params(), term()) ::
          {:ok, map(), Plug.Conn.t()}
          | {:error, :too_large, Plug.Conn.t()}
          | {:next, Plug.Conn.t()}
  def parse(
        %{path_info: ["webhooks", "flows" | _flow]} = conn,
        _type,
        _subtype,
        _headers,
        _state
      ),
      do: {:next, conn}

  def parse(conn, type, subtype, headers, state),
    do: MULTIPART.parse(conn, type, subtype, headers, state)
end
