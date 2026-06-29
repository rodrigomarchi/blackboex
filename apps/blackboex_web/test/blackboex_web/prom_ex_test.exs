defmodule BlackboexWeb.PromExTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :integration

  describe "plugins/0" do
    test "includes Phoenix LiveView metrics" do
      assert PromEx.Plugins.PhoenixLiveView in BlackboexWeb.PromEx.plugins()
    end
  end

  describe "dashboards/0" do
    test "declares the built-in dashboards provisioned by infra" do
      assert {:prom_ex, "application.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "beam.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "phoenix.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "phoenix_live_view.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "ecto.json"} in BlackboexWeb.PromEx.dashboards()
      assert {:prom_ex, "oban.json"} in BlackboexWeb.PromEx.dashboards()
    end
  end

  describe "GET /metrics" do
    test "returns 200 with Prometheus text format" do
      conn = build_conn(:get, "/metrics")
      conn = BlackboexWeb.Endpoint.call(conn, [])

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> hd() =~ "text/plain"
      assert conn.resp_body =~ "beam_"
    end
  end
end
