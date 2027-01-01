defmodule BlackboexWeb.Plugs.DraftAccess do
  @moduledoc """
  Decides who can call an API that is not published: only users with access to its project. From the editor
  they can also call the published ones without a key (`from_editor?/2`).

  Called inline from DynamicApiRouter, not as a Plug. The user comes from the session of the
  browser, or from `preview/2` when the editor makes the call.
  """

  alias Blackboex.Accounts.Scope
  alias Blackboex.Accounts.User
  alias Blackboex.Apis.Api
  alias Blackboex.Projects
  alias Blackboex.Projects.Project
  alias BlackboexWeb.UserAuth

  @preview_user :blackboex_preview_user

  @doc """
  Calls the endpoint in this process, on behalf of a user. The user travels in the private
  fields of the conn, which a request from the network cannot fill.
  """
  @spec preview(Plug.Conn.t(), User.t()) :: Plug.Conn.t()
  def preview(conn, %User{} = user) do
    conn
    |> Plug.Conn.put_private(@preview_user, user)
    |> BlackboexWeb.Endpoint.call(BlackboexWeb.Endpoint.init([]))
  end

  @spec allowed?(Plug.Conn.t(), Api.t()) :: boolean()
  def allowed?(_conn, %Api{status: "published"}), do: true

  def allowed?(conn, %Api{} = api), do: conn |> user() |> can_enter?(api)

  @doc "If the call comes from the editor (`preview/2`), from a user with access to the project."
  @spec from_editor?(Plug.Conn.t(), Api.t()) :: boolean()
  def from_editor?(%Plug.Conn{private: %{@preview_user => user}}, api), do: can_enter?(user, api)
  def from_editor?(_conn, _api), do: false

  defp can_enter?(user, api) do
    with %User{} <- user,
         %Project{} = project <- Projects.get_project(api.organization_id, api.project_id) do
      Projects.can_enter?(user, project)
    else
      nil -> false
    end
  end

  defp user(%Plug.Conn{private: %{@preview_user => user}}), do: user

  defp user(conn) do
    conn = conn |> Plug.Conn.fetch_session() |> UserAuth.fetch_current_scope_for_user([])

    case conn.assigns.current_scope do
      %Scope{user: user} -> user
      nil -> nil
    end
  end
end
