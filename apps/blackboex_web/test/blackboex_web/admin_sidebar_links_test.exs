defmodule BlackboexWeb.AdminSidebarLinksTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  @layout Path.expand("../../lib/blackboex_web/components/layouts/admin.html.heex", __DIR__)

  test "every sidebar link points to an existing admin route" do
    paths =
      ~r/navigate="([^"]+)"/
      |> Regex.scan(File.read!(@layout), capture: :all_but_first)
      |> List.flatten()

    assert paths != []
    assert Enum.reject(paths, &live_route?/1) == []
  end

  defp live_route?(path) do
    match?(
      %{phoenix_live_view: _live_view},
      Phoenix.Router.route_info(BlackboexWeb.Router, "GET", path, "localhost")
    )
  end
end
