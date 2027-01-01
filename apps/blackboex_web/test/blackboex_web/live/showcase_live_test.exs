defmodule BlackboexWeb.ShowcaseLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias BlackboexWeb.ShowcaseLive

  defmodule Section do
    @moduledoc false
    use Phoenix.LiveComponent

    def render(assigns), do: ~H"<div>{ShowcaseLive.render(@showcase)}</div>"
  end

  # The routes exist only in development, so the page is rendered without them
  defp show(section) do
    {:ok, socket} = ShowcaseLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
    {:noreply, socket} = ShowcaseLive.handle_params(%{"section" => section}, "", socket)

    socket
  end

  # Inside a component, because a section can show other live components
  defp html(socket), do: render_component(Section, id: "section", showcase: socket.assigns)

  test "each section in the sidebar opens" do
    slugs =
      ~r{href="/showcase/([a-z-]+)"}
      |> Regex.scan(html(show("tokens")), capture: :all_but_first)
      |> List.flatten()

    assert length(slugs) > 60

    for slug <- slugs do
      socket = show(slug)
      assert socket.assigns[:section] == slug
      assert html(socket) =~ socket.assigns.page_title |> String.replace(" — Showcase", "")
    end
  end

  test "an unknown section goes to the first one" do
    assert {:live, :redirect, %{to: "/showcase/tokens"}} = show("nope").redirected
  end
end
