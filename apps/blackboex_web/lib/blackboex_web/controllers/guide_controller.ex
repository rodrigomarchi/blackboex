defmodule BlackboexWeb.GuideController do
  @moduledoc "Opens the page of the guide that explains a screen."
  use BlackboexWeb, :controller

  alias Blackboex.Organizations
  alias Blackboex.Projects
  alias Blackboex.Samples

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, params) do
    %{organization: org, user: user} = conn.assigns.current_scope
    page = Samples.guide_page(org.id, screen(params))

    cond do
      page == nil ->
        back(conn, org, "The guide is in the Examples project, and it was deleted.")

      not Projects.user_has_project_access?(
        org,
        Organizations.get_user_membership(org, user),
        page.project,
        user
      ) ->
        back(conn, org, "The guide is in the Examples project. Ask an admin to add you to it.")

      true ->
        redirect(conn, to: ~p"/orgs/#{org.slug}/projects/#{page.project.slug}/pages/#{page.slug}")
    end
  end

  defp screen(%{"screen" => screen}) when is_binary(screen), do: screen
  defp screen(_params), do: "/"

  defp back(conn, org, message),
    do: conn |> put_flash(:error, message) |> redirect(to: ~p"/orgs/#{org.slug}/projects")
end
