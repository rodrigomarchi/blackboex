defmodule BlackboexWeb.GuideController do
  @moduledoc "Opens the page of the guide that explains a screen."
  use BlackboexWeb, :controller

  alias Blackboex.Projects
  alias Blackboex.Samples

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, params) do
    %{organization: org, user: user} = conn.assigns.current_scope
    page = Samples.guide_page(org.id, screen(params))

    cond do
      page == nil ->
        back(conn, org, "The guide is in the Examples project, and it was deleted.")

      not Projects.can_enter?(user, page.project) ->
        back(conn, org, "The guide is in the Examples project. Ask an admin to add you to it.")

      true ->
        redirect(conn, to: ~p"/orgs/#{org.slug}/projects/#{page.project.slug}/pages/#{page.slug}")
    end
  end

  defp screen(%{"screen" => screen}) when is_binary(screen), do: screen
  # Without a screen, the guide opens in its first page
  defp screen(_params), do: ""

  defp back(conn, org, message),
    do: conn |> put_flash(:error, message) |> redirect(to: ~p"/orgs/#{org.slug}/projects")
end
