defmodule BlackboexWeb.Plugs.SetProjectFromUrl do
  @moduledoc """
  Plug that sets the current project from the `:project_slug` URL param.

  Requires `SetOrganizationFromUrl` (or equivalent) to have run first so
  that `current_scope` already carries the organization and membership.

  - Returns 404 when the project slug is invalid.
  - Returns 403 when the user cannot enter the project (`Blackboex.Projects.enter/2`).
  """

  import Plug.Conn

  alias Blackboex.Accounts.Scope
  alias Blackboex.Projects

  @behaviour Plug

  @impl Plug
  @spec init(keyword()) :: keyword()
  def init(opts), do: opts

  @impl Plug
  @spec call(Plug.Conn.t(), keyword()) :: Plug.Conn.t()
  def call(%{params: %{"project_slug" => slug}} = conn, _opts) do
    case conn.assigns[:current_scope] do
      %Scope{organization: %{id: org_id}} = scope ->
        enter(conn, scope, Projects.get_project_by_slug(org_id, slug))

      _no_organization ->
        conn
    end
  end

  def call(conn, _opts), do: conn

  defp enter(conn, _scope, nil), do: refuse(conn, 404, :"404")

  defp enter(conn, scope, project) do
    case Projects.enter(scope, project) do
      {:ok, scope} -> assign(conn, :current_scope, scope)
      {:error, :forbidden} -> refuse(conn, 403, :"403")
    end
  end

  defp refuse(conn, status, template) do
    conn
    |> put_status(status)
    |> Phoenix.Controller.put_view(html: BlackboexWeb.ErrorHTML, json: BlackboexWeb.ErrorJSON)
    |> Phoenix.Controller.render(template)
    |> halt()
  end
end
