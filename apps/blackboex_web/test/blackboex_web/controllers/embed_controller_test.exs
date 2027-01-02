defmodule BlackboexWeb.EmbedControllerTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias BlackboexWeb.Components.Shared.ColorSwatches

  @shop "https://shop.example"

  defp shop_chat(attrs \\ %{}), do: chat_fixture(Map.merge(%{sites: [@shop]}, attrs))
  defp from(conn, origin), do: put_req_header(conn, "origin", origin)

  defp frame_ancestors(conn) do
    [policy] = get_resp_header(conn, "content-security-policy")
    [_, sites] = Regex.run(~r/frame-ancestors ([^;]*)/, policy)
    sites
  end

  describe "what the script asks" do
    test "says what to show to a site that can", %{conn: conn} do
      chat = shop_chat(%{title: "Help desk", color: "rose", look: "light"})
      conn = conn |> from(@shop) |> get("/embed/#{chat.token}")

      assert json_response(conn, 200) == %{
               "kind" => "chat",
               "title" => "Help desk",
               "path" => "/embed/c/#{chat.token}",
               "color" => "hsl(347 77% 42%)",
               "look" => "light"
             }

      assert get_resp_header(conn, "access-control-allow-origin") == [@shop]
      assert get_resp_header(conn, "vary") == ["origin"]
    end

    test "gives the address of a form", %{conn: conn} do
      form = form_fixture()
      path = "/embed/f/#{form.token}"

      assert %{"kind" => "form", "path" => ^path} =
               json_response(get(conn, "/embed/#{form.token}"), 200)
    end

    test "the browser of another site cannot read it", %{conn: conn} do
      conn = conn |> from("https://other.example") |> get("/embed/#{shop_chat().token}")
      assert get_resp_header(conn, "access-control-allow-origin") == []
    end

    test "there is nothing when it is closed, only for the project, or does not exist", ctx do
      closed = shop_chat(%{published: false})
      private = shop_chat(%{access: "project"})

      for token <- [closed.token, private.token, "nothing"], path <- ["", "/site"] do
        assert ctx.conn |> from(@shop) |> get("/embed/#{token}#{path}") |> response(404)
      end
    end
  end

  describe "who can show the page" do
    test "only its sites, and this one", %{conn: conn} do
      chat = shop_chat(%{sites: [@shop, "https://*.shop.example"]})

      assert conn |> get("/embed/c/#{chat.token}") |> frame_ancestors() ==
               "'self' https://shop.example https://*.shop.example"

      # The page with a session never leaves this site
      assert conn |> get("/c/#{chat.token}") |> frame_ancestors() == "'self'"
    end

    test "no other site when it is only for the project", %{conn: conn} do
      {:ok, chat} = Interfaces.update(shop_chat(), %{access: "project"})
      assert conn |> get("/embed/c/#{chat.token}") |> frame_ancestors() == "'self'"
      assert conn |> get("/embed/c/nothing") |> frame_ancestors() == "'self'"
    end
  end

  test "gives no cookie to other sites", %{conn: conn} do
    conn = get(conn, "/embed/c/#{shop_chat().token}")
    assert get_resp_header(conn, "set-cookie") == []
  end

  test "has an example of a site, with the script", %{conn: conn} do
    form = form_fixture()
    html = conn |> get("/embed/#{form.token}/site") |> html_response(200)
    assert html =~ ~s(data-page="#{form.token}")
    assert html =~ "/assets/js/embed.js"
  end

  test "the colors are the ones of the design" do
    css = File.read!(Path.expand("../../../assets/css/app.css", __DIR__))

    [dark, light] = String.split(css, ".look-light {")

    for {look, css} <- [{"dark", dark}, {"light", light}], color <- Interface.colors() do
      "hsl(" <> value = ColorSwatches.css_color(color, look)
      assert css =~ "--accent-#{color}: #{String.trim_trailing(value, ")")};"
    end
  end
end
