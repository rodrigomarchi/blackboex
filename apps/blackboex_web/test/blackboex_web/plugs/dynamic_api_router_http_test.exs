defmodule BlackboexWeb.Plugs.DynamicApiRouterHttpTest do
  @moduledoc """
  Calls a published API through a real Bandit server. `Plug.Test` accepts a
  response from any process; Bandit accepts it only from the request process,
  so this path cannot be covered with `ConnTest` alone.
  """

  use BlackboexWeb.ConnCase, async: false

  @moduletag :integration

  alias Blackboex.Apis
  alias Blackboex.Apis.Registry
  alias Blackboex.CodeGen.Compiler

  setup [:register_and_log_in_user, :create_org]

  setup do
    Registry.clear()
    server = start_supervised!({Bandit, plug: BlackboexWeb.Endpoint, port: 0, ip: :loopback})
    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    %{base_url: "http://127.0.0.1:#{port}"}
  end

  defp publish_api(user, org, source) do
    api = api_fixture(%{user: user, org: org})
    {:ok, module} = Compiler.compile(api, source)
    {:ok, api} = Apis.update_api(api, %{status: "published", requires_auth: false})
    Registry.register(api.id, module, org_slug: org.slug, slug: api.slug, requires_auth: false)
    on_exit(fn -> Compiler.unload(module) end)
    api
  end

  test "returns the handler response", %{user: user, org: org, base_url: base_url} do
    api =
      publish_api(user, org, """
      def handle(params), do: %{result: params["a"] + params["b"]}
      """)

    response = Req.post!("#{base_url}/api/#{org.slug}/#{api.slug}", json: %{a: 1, b: 2})

    assert response.status == 200
    assert response.body == %{"result" => 3}
    assert ["application/json" <> _] = Req.Response.get_header(response, "content-type")
    assert [_] = Req.Response.get_header(response, "x-request-id")
    assert ["100"] = Req.Response.get_header(response, "x-ratelimit-limit")
  end

  test "returns 500 with the detail when the handler raises", ctx do
    api =
      publish_api(ctx.user, ctx.org, """
      def handle(_params), do: raise("boom")
      """)

    response =
      Req.post!("#{ctx.base_url}/api/#{ctx.org.slug}/#{api.slug}", json: %{}, retry: false)

    assert response.status == 500
    assert %{"detail" => "boom"} = response.body
  end
end
