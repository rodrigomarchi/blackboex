defmodule Blackboex.Apis.CodeTest do
  # Not async: the registry of compiled code is one for the whole system
  use Blackboex.DataCase, async: false

  @moduletag :integration

  alias Blackboex.Apis
  alias Blackboex.Apis.Keys
  alias Blackboex.Apis.Registry

  setup [:create_user_and_org]

  setup %{user: user, org: org} do
    {:ok, api} =
      Apis.create_api_with_files(%{
        name: "Code",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    on_exit(fn -> Registry.unregister(api.id) end)
    %{api: api}
  end

  defp handler(body), do: [%{path: "/src/handler.ex", content: "def handle(_), do: #{body}\n"}]

  defp answer(api) do
    {:ok, %{status: 200, body: body}} = Apis.call(api, "POST", [], %{})
    body
  end

  test "an empty API can be saved as it is, and its own test passes", %{api: api, user: user} do
    assert {:ok, %{api: saved, version: version}} = Apis.save_code(api, [], user_id: user.id)

    assert saved.status == "compiled"
    assert %{"overall" => "pass", "tests" => "pass"} = saved.validation_report
    assert [%{"status" => "passed"} | _] = saved.validation_report["test_results"]

    assert %{source: "manual_edit", compilation_status: "success", created_by_id: id} = version
    assert id == user.id
    assert answer(saved) == %{"result" => "ok"}
  end

  for type <- ~w(crud webhook) do
    test "an empty API of the type #{type} also passes every check", ctx do
      {:ok, api} =
        Apis.create_api_with_files(%{
          name: "Typed",
          template_type: unquote(type),
          organization_id: ctx.org.id,
          project_id: ctx.api.project_id,
          user_id: ctx.user.id
        })

      on_exit(fn -> Registry.unregister(api.id) end)
      assert {:ok, %{api: saved}} = Apis.save_code(api, [])
      assert %{"overall" => "pass", "tests" => "pass"} = saved.validation_report
    end
  end

  describe "the example of an API" do
    defp typed(request, response) do
      [
        %{
          path: "/src/handler.ex",
          content: """
          defmodule Request do
            use Blackboex.Schema
            embedded_schema do
              field(:#{request}, :float)
            end
          end

          defmodule Response do
            use Blackboex.Schema
            embedded_schema do
              field(:#{response}, :float)
            end
          end

          def handle(_), do: %{#{response}: 1.0}
          """
        }
      ]
    end

    @real %{example_request: %{"weight" => 2.0}, example_response: %{"price" => 9.5}}

    test "is the one that comes with the code, and stays while the fields are the same", ctx do
      assert {:ok, %{api: api}} =
               Apis.save_code(ctx.api, typed(:weight, :price), attrs: @real)

      assert Map.take(api, Map.keys(@real)) == @real

      assert {:ok, %{api: api}} = Apis.save_code(api, [])
      assert Map.take(api, Map.keys(@real)) == @real
    end

    test "is a new one when a field changes", ctx do
      {:ok, %{api: api}} = Apis.save_code(ctx.api, typed(:weight, :price), attrs: @real)

      assert {:ok, %{api: changed}} = Apis.save_code(api, typed(:weight, :total))
      assert Map.keys(changed.example_response) == ["total"]

      assert {:ok, %{api: changed}} = Apis.save_code(api, typed(:size, :price))
      assert Map.keys(changed.example_request) == ["size"]
    end
  end

  test "code that does not compile changes nothing and says why", %{api: api} do
    {:ok, %{api: api}} = Apis.save_code(api, handler("%{v: 1}"))

    assert {:error, {:compilation, [problem | _]}} = Apis.save_code(api, handler("missing()"))
    assert problem =~ "undefined function missing/0"
    assert problem =~ ~r"^/src/handler.ex:\d+: "
    refute problem =~ "DynamicApi"

    assert answer(api) == %{"v" => 1}
    assert length(Apis.list_versions(api.id)) == 1
    assert Apis.get_file(api.id, "/src/handler.ex").content =~ "v: 1"
  end

  test "a published API answers with the new code at once", %{api: api, org: org} do
    {:ok, %{api: api}} = Apis.save_code(api, handler("%{v: 1}"))
    {:ok, api} = Apis.publish(api, org)
    assert answer(api) == %{"v" => 1}

    {:ok, %{api: api, version: version}} = Apis.save_code(api, handler("%{v: 2}"))

    assert api.status == "published"
    assert Apis.published_version(api).id == version.id
    assert answer(api) == %{"v" => 2}
  end

  test "tests that fail are only reported", %{api: api} do
    test = %{
      path: "/test/handler_test.ex",
      content: """
      defmodule HandlerTest do
        use ExUnit.Case

        test "is two" do
          assert Handler.handle(%{}) == %{v: 2}
        end
      end
      """
    }

    {:ok, %{api: api}} = Apis.save_code(api, [test | handler("%{v: 1}")])
    assert %{"overall" => "fail", "tests" => "fail"} = api.validation_report
    assert [%{"name" => "is two", "status" => "failed"}] = api.validation_report["test_results"]
  end

  test "a file of tests with only comments has nothing to run", %{api: api} do
    comment = %{path: "/test/handler_test.ex", content: "# later\n"}
    {:ok, %{api: api}} = Apis.save_code(api, [comment])
    assert %{"overall" => "pass", "tests" => "skipped"} = api.validation_report
  end

  test "helpers compile together with the handler", %{api: api} do
    helper = %{
      path: "/src/helpers.ex",
      content: "defmodule Helpers do\n  def two, do: 2\nend\n"
    }

    {:ok, %{api: api}} = Apis.save_code(api, [helper | handler("%{v: Helpers.two()}")])
    assert answer(api) == %{"v" => 2}
  end

  describe "files that come and go" do
    @prices %{
      path: "/src/prices.ex",
      content: "defmodule Prices do\n  def two, do: 2\nend\n"
    }

    test "a file goes away together with the code that used it", %{api: api} do
      {:ok, %{api: api}} = Apis.save_code(api, [@prices | handler("%{v: Prices.two()}")])

      assert {:error, {:compilation, [_ | _]}} =
               Apis.save_code(api, [], delete: ["/src/prices.ex"])

      assert Apis.get_file(api.id, "/src/prices.ex")

      {:ok, %{api: api, version: version}} =
        Apis.save_code(api, handler("%{v: 1}"), delete: ["/src/prices.ex"])

      assert Apis.get_file(api.id, "/src/prices.ex") == nil
      refute Enum.any?(version.file_snapshots, &(&1["path"] == "/src/prices.ex"))
      assert answer(api) == %{"v" => 1}

      # And an old version brings it back
      {:ok, %{api: api}} = Apis.restore_version(api, 1)
      assert answer(api) == %{"v" => 2}
    end

    test "a module can have one letter, and what is not a module says the file", %{api: api} do
      one = %{path: "/src/a.ex", content: "defmodule A do\n  def two, do: 2\nend\n"}
      {:ok, %{api: api}} = Apis.save_code(api, [one | handler("%{v: A.two()}")])
      assert answer(api) == %{"v" => 2}

      assert {:error, {:compilation, [problem]}} =
               Apis.save_code(api, [%{one | content: "1 + 1\n"} | handler("%{v: 1}")])

      assert problem =~ "/src/a.ex: can only have modules"
    end

    test "the file that answers the calls cannot go away", %{api: api} do
      assert {:error, {:compilation, [problem]}} =
               Apis.save_code(api, [@prices], delete: ["/src/handler.ex"])

      assert problem =~ "/src/handler.ex"
      assert Apis.get_file(api.id, "/src/handler.ex")
    end

    test "a name that is not of a file is refused with the reason", %{api: api} do
      file = %{path: "/src/my prices.ex", content: ""}
      assert {:error, {:compilation, [problem]}} = Apis.save_code(api, [file])
      assert problem =~ "/src/my prices.ex: must start with /"
    end
  end

  describe "restore_version/3" do
    test "brings back the files, and deletes the newer ones", %{api: api, user: user} do
      {:ok, %{api: api}} = Apis.save_code(api, handler("%{v: 1}"))
      extra = %{path: "/src/extra.ex", content: "defmodule Extra do\nend\n"}
      {:ok, %{api: api}} = Apis.save_code(api, [extra | handler("%{v: 2}")])

      assert {:ok, %{api: api, version: version}} = Apis.restore_version(api, 1, user.id)

      assert %{version_number: 3, source: "rollback", compilation_status: "success"} = version
      assert version.created_by_id == user.id
      assert Apis.get_file(api.id, "/src/extra.ex") == nil
      assert answer(api) == %{"v" => 1}
      assert length(Apis.list_versions(api.id)) == 3
    end

    test "says when the version does not exist", %{api: api} do
      assert {:error, :version_not_found} = Apis.restore_version(api, 99)
    end
  end

  describe "publish_version/4" do
    test "publishes the last version without another copy of it", %{api: api, org: org} do
      {:ok, %{api: api}} = Apis.save_code(api, handler("%{v: 1}"))
      assert {:ok, %{status: "published"} = api} = Apis.publish_version(api, org, 1)
      assert ["publish", "manual_edit"] = api.id |> Apis.list_versions() |> Enum.map(& &1.source)
    end

    test "an old version answers the calls of an API that is already published", ctx do
      {:ok, %{api: api}} = Apis.save_code(ctx.api, handler("%{v: 1}"))
      {:ok, %{api: api}} = Apis.save_code(api, handler("%{v: 2}"))
      {:ok, api} = Apis.publish(api, ctx.org)
      assert answer(api) == %{"v" => 2}

      assert {:ok, api} = Apis.publish_version(api, ctx.org, 1, ctx.user.id)
      assert answer(api) == %{"v" => 1}
      assert %{source: "rollback", compilation_status: "success"} = Apis.published_version(api)
    end
  end

  test "publishing an API that nobody called yet makes it answer", %{api: api, org: org} do
    {:ok, %{api: api}} = Apis.save_code(api, [])
    Registry.unregister(api.id)

    {:ok, api} = Apis.publish(api, org)
    assert answer(api) == %{"result" => "ok"}
  end

  describe "create_first_key/1" do
    test "only when the API needs a key and has none", %{api: api} do
      assert api.requires_auth
      assert {:ok, "bb_live_" <> _ = key} = Keys.create_first_key(api)
      assert {:ok, _key} = Keys.verify_key_for_api(key, api.id)
      assert {:ok, nil} = Keys.create_first_key(api)
    end

    test "not when anyone can call it", %{api: api} do
      {:ok, api} = Apis.update_api(api, %{requires_auth: false})
      assert {:ok, nil} = Keys.create_first_key(api)
      assert Keys.keys_summary(api.id).active_count == 0
    end
  end
end
