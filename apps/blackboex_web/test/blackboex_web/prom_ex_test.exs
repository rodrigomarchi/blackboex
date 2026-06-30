defmodule BlackboexWeb.PromExTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :integration

  describe "Blackboex.PromEx.plugins/0" do
    test "includes Ecto before the Repo starts" do
      assert {PromEx.Plugins.Ecto,
              repos: [Blackboex.Repo], metric_prefix: [:blackboex_web, :prom_ex, :ecto]} in Blackboex.PromEx.plugins()
    end

    test "skips Oban polling in tests" do
      refute Enum.any?(Blackboex.PromEx.plugins(), fn
               {PromEx.Plugins.Oban, _opts} -> true
               _plugin -> false
             end)
    end
  end

  describe "BlackboexWeb.PromEx.plugins/0" do
    test "includes web runtime and custom metrics" do
      plugins = BlackboexWeb.PromEx.plugins()

      assert PromEx.Plugins.Application in plugins
      assert PromEx.Plugins.Beam in plugins

      assert {PromEx.Plugins.Phoenix,
              router: BlackboexWeb.Router, endpoint: BlackboexWeb.Endpoint} in plugins

      assert PromEx.Plugins.PhoenixLiveView in plugins
      assert BlackboexWeb.PromEx.Plugins.ApiMetrics in plugins
      assert BlackboexWeb.PromEx.Plugins.LlmMetrics in plugins

      refute Enum.any?(plugins, fn
               {PromEx.Plugins.Ecto, _opts} -> true
               {PromEx.Plugins.Oban, _opts} -> true
               _plugin -> false
             end)
    end
  end

  describe "dashboards/0" do
    test "declares the built-in dashboards provisioned by infra" do
      assert {:prom_ex, "ecto.json"} in Blackboex.PromEx.dashboards()
      assert {:prom_ex, "oban.json"} in Blackboex.PromEx.dashboards()

      assert {:prom_ex, "application.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "beam.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "phoenix.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "phoenix_live_view.json"} in BlackboexWeb.PromEx.dashboards()
    end
  end

  describe "GET /metrics" do
    test "returns Prometheus text format", %{conn: conn} do
      conn = get(conn, "/metrics")

      assert response_content_type(conn, :text) =~ "text/plain"
      assert response(conn, 200) =~ "blackboex_web_prom_ex"
      assert response(conn, 200) =~ "blackboex_web_prom_ex_ecto_repo_init_status_info"
      assert response(conn, 200) =~ ~s(repo="Blackboex.Repo")
    end
  end
end
