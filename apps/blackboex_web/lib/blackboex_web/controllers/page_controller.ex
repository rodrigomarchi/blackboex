defmodule BlackboexWeb.PageController do
  use BlackboexWeb, :controller

  alias BlackboexWeb.LastVisited

  @doc "Sends the visitor to their last project, or to the login page."
  @spec home(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def home(%{assigns: %{current_scope: %{user: %{} = user}}} = conn, _params) do
    case LastVisited.resolve(user) do
      {:ok, org, project} -> redirect(conn, to: ~p"/orgs/#{org.slug}/projects/#{project.slug}")
      {:org_only, org} -> redirect(conn, to: ~p"/orgs/#{org.slug}")
      :none -> redirect(conn, to: ~p"/users/settings")
    end
  end

  def home(conn, _params), do: redirect(conn, to: ~p"/users/log-in")
end
