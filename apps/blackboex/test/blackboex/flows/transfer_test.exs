defmodule Blackboex.Flows.TransferTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Apis
  alias Blackboex.Flows
  alias Blackboex.Knowledge
  alias Blackboex.Tables

  setup do
    {user, org} = user_and_org_fixture()
    from = project_fixture(%{user: user, org: org, name: "Staging"})
    to = project_fixture(%{user: user, org: org, name: "Production"})
    %{user: user, org: org, from: from, to: to}
  end

  defp flow(context, name, steps) do
    %{user: context.user, org: context.org, project: context.from, name: name}
    |> flow_fixture()
    |> set_definition!(linear_definition(steps))
  end

  # Orders uses a table, documents, an API, a sub-flow that calls it back, and an error flow
  defp orders(context) do
    table =
      table_fixture(%{
        project: context.from,
        name: "Customers",
        columns: [%{name: "email", unique: true}]
      })

    row = row_fixture(table, %{"email" => "ana@example.com"})
    manual = collection_fixture(%{project: context.from, name: "Manual", language: "french"})
    {:ok, _document} = Knowledge.add_text(manual, "Refunds", "Thirty days.")

    api =
      api_fixture(%{user: context.user, org: context.org, project: context.from, name: "Price"})

    default_files_fixture(api)

    child = flow(context, "Invoice", [])
    alert = flow(context, "Alert", [])

    main =
      flow(context, "Orders", [
        {"table", %{"name" => "Find", "table_id" => table.id, "operation" => "find"}},
        {"knowledge", %{"name" => "Search", "collection_id" => manual.id, "query" => "x"}},
        {"sub_flow", %{"name" => "Send invoice", "flow_id" => child.id}},
        {"ai", %{"instructions" => "Help", "tools" => [%{"type" => "api", "id" => api.id}]}}
      ])

    set_definition!(child, linear_definition([{"sub_flow", %{"flow_id" => main.id}}]))
    {:ok, main} = Flows.set_error_flow(main, alert.id)
    %{main: main, child: child, table: table, row: row, api: api}
  end

  defp send!(flow, project, user) do
    {:ok, sent} =
      flow |> Flows.pack() |> Flows.plan_transfer(project) |> Flows.transfer(user.id, "Staging")

    sent
  end

  defp actions(plan), do: Map.new(plan.items, &{&1.entry.name, &1.action})

  describe "a flow that goes to another project" do
    test "takes all that it uses, and points to the copies", context do
      %{main: main} = orders(context)
      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)

      assert actions(plan) == %{
               "Orders" => :create,
               "Invoice" => :create,
               "Alert" => :create,
               "Price" => :create,
               "Customers" => :create,
               "Manual" => :create
             }

      assert plan.missing == %{env: [], ai: true, steps: []}
      assert {:ok, sent} = Flows.transfer(plan, context.user.id, "Staging")

      assert sent.project_id == context.to.id
      assert sent.slug == main.slug
      assert sent.status == "draft"
      refute sent.webhook_secret == main.webhook_secret

      table = Tables.get_by_slug(context.to.id, "customers")
      assert {:ok, 0} = Tables.count_rows(table)
      manual = Knowledge.get_by_slug(context.to.id, "manual")
      assert manual.language == "french"
      assert Knowledge.counts(context.to.id) == %{}

      child = Enum.find(Flows.list_for_project(context.to.id), &(&1.name == "Invoice"))
      api = Enum.find(Apis.list_for_project(context.to.id), &(&1.name == "Price"))
      assert {"table", table.id} in Flows.references(sent)
      assert {"knowledge", manual.id} in Flows.references(sent)
      assert {"flow", child.id} in Flows.references(sent)
      assert {"api", api.id} in Flows.references(sent)
      assert Flows.references(child) == [{"flow", sent.id}]
      assert Flows.error_flow(sent).name == "Alert"
      assert api.status == "compiled"
      assert [_ | _] = Apis.list_source_files(api.id)
      assert [%{origin: "created", summary: "From Staging"}] = Flows.list_versions(sent)
    end

    test "is updated there later, with only what changed", context do
      %{main: main, child: child, table: table, row: row} = orders(context)
      sent = send!(main, context.to, context.user)
      {:ok, sent} = Flows.update_flow(sent, %{name: "Orders of clients"})

      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)
      assert plan.items |> Enum.map(& &1.action) |> Enum.uniq() == [:same]

      set_definition!(child, linear_definition([{"delay", %{"duration_ms" => 5}}]))

      {:ok, _row} = Tables.delete_row(table, row.id)

      {:ok, _table} =
        Tables.update(table, %{columns: [%{name: "email"}, %{name: "plan", required: true}]})

      there = Tables.get_by_slug(context.to.id, "customers")
      row_fixture(there, %{"email" => "bia@example.com"})

      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)

      assert %{"Orders" => :same, "Invoice" => :update, "Customers" => :update, "Price" => :same} =
               actions(plan)

      assert %{changes: %{steps: [%{change: :changed}]}} =
               Enum.find(plan.items, &(&1.entry.name == "Invoice"))

      assert {:ok, again} = Flows.transfer(plan, context.user.id, "Staging")
      assert again.id == sent.id
      assert again.name == "Orders of clients"

      copy = Enum.find(Flows.list_for_project(context.to.id), &(&1.name == "Invoice"))
      assert [%{origin: "copied", summary: "From Staging"}, _first] = Flows.list_versions(copy)

      # The rows of there stay, and have no value for the new column
      there = Tables.get(context.to.id, there.id)

      assert Enum.map(there.columns, &{&1.name, &1.required}) == [
               {"email", false},
               {"plan", false}
             ]

      assert {:ok, 1} = Tables.count_rows(there)
    end

    test "changes the code of an API that is there", context do
      %{main: main, api: api} = orders(context)
      send!(main, context.to, context.user)
      file = Apis.get_file(api.id, "/src/handler.ex")
      {:ok, _file} = Apis.update_file_content(file, file.content <> "\n# new")

      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)
      item = Enum.find(plan.items, &(&1.kind == "api"))
      assert item.action == :update
      assert [%{name: "/src/handler.ex"}] = item.changes

      assert {:ok, _flow} = Flows.transfer(plan, context.user.id, "Staging")
      assert Apis.get_file(item.record.id, "/src/handler.ex").content =~ "# new"
    end

    test "does nothing when a table of there has another type", context do
      %{main: main} = orders(context)

      table_fixture(%{
        project: context.to,
        name: "Customers",
        columns: [%{name: "email", type: "number"}]
      })

      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)
      item = Enum.find(plan.items, &(&1.kind == "table"))
      assert item.action == :conflict
      assert item.changes == [%{column: "email", type: "number", needs: "text"}]

      assert {:error, message} = Flows.transfer(plan, context.user.id, "Staging")
      assert is_binary(message)
      assert Flows.list_for_project(context.to.id) == []
    end

    test "does nothing when the project changed after the plan", context do
      %{main: main} = orders(context)
      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)
      table_fixture(%{project: context.to, name: "Customers", columns: [%{name: "email"}]})

      assert Flows.transfer(plan, context.user.id, "Staging") == {:error, :changed}
      assert Flows.list_for_project(context.to.id) == []
    end

    test "says which code does not compile, and brings nothing", context do
      %{main: main, api: api} = orders(context)
      {:ok, _file} = Apis.update_file_content(Apis.get_file(api.id, "/src/handler.ex"), "def (")
      plan = main |> Flows.pack() |> Flows.plan_transfer(context.to)

      assert {:error, message} = Flows.transfer(plan, context.user.id, "Staging")
      assert message =~ "Price"
      assert Tables.list(context.to.id) == []
    end
  end

  describe "secrets" do
    test "never leave the project", context do
      project_env_var_fixture(%{
        organization_id: context.org.id,
        project_id: context.from.id,
        name: "CRM_KEY",
        value: "crm-secret-value"
      })

      flow =
        flow(context, "Calls", [
          {"http_request",
           %{
             "name" => "Call CRM",
             "method" => "GET",
             "url" => "https://crm.example/list?api_key=in-the-url&page=2",
             "auth_type" => "bearer",
             "auth_config" => %{"token" => "typed-token"},
             "headers" => %{
               "Authorization" => "Bearer typed-header",
               "X-Token" => "{{env.READY}}",
               "Accept" => "text/plain"
             }
           }},
          {"elixir_code", %{"code" => ~s|{"crm-secret-value", state}|}}
        ])

      file = flow |> Flows.pack() |> Flows.encode_package()

      for secret <- ~w(crm-secret-value typed-token typed-header in-the-url),
          do: refute(file =~ secret)

      refute file =~ flow.webhook_secret
      assert {:ok, package} = Flows.decode_package(file)
      [_start, call, code, _end] = hd(package.flows).definition["nodes"]
      assert call["data"]["auth_config"] == %{"token" => "{{env.CALL_CRM_TOKEN}}"}

      assert call["data"]["url"] ==
               "https://crm.example/list?api_key={{env.CALL_CRM_API_KEY}}&page=2"

      assert call["data"]["headers"] == %{
               "Authorization" => "Bearer {{env.CALL_CRM_AUTHORIZATION}}",
               "X-Token" => "{{env.READY}}",
               "Accept" => "text/plain"
             }

      assert code["data"]["code"] == ~s|{"{{env.CRM_KEY}}", state}|

      assert Flows.plan_transfer(package, context.to).missing.env ==
               ~w(CALL_CRM_API_KEY CALL_CRM_AUTHORIZATION CALL_CRM_TOKEN CRM_KEY READY)
    end

    test "leave the code of an API too, and it still compiles", context do
      %{main: main, api: api} = orders(context)
      file = Apis.get_file(api.id, "/src/handler.ex")

      {:ok, _file} =
        Apis.update_file_content(file, file.content <> ~s|\ndef key, do: "sk-12345678"|)

      project_env_var_fixture(%{
        organization_id: context.org.id,
        project_id: context.from.id,
        name: "KEY",
        value: "sk-12345678"
      })

      package = Flows.pack(main)
      refute Flows.encode_package(package) =~ "sk-12345678"
      plan = Flows.plan_transfer(package, context.to)
      assert plan.missing.env == ["KEY"]
      assert {:ok, _flow} = Flows.transfer(plan, context.user.id, "Staging")
    end
  end

  describe "a file" do
    test "gives the same package, and works in another organization", context do
      %{main: main} = orders(context)
      {:ok, package} = main |> Flows.pack() |> Flows.encode_package() |> Flows.decode_package()

      {other, org} = user_and_org_fixture()
      project = project_fixture(%{user: other, org: org})

      assert {:ok, flow} =
               Flows.transfer(Flows.plan_transfer(package, project), other.id, "a file")

      assert flow.organization_id == org.id

      assert main
             |> Flows.pack()
             |> Flows.plan_transfer(project)
             |> actions()
             |> Map.values()
             |> Enum.uniq() ==
               [:same]
    end

    test "that is something else is refused with a reason" do
      for content <- ["", "not json", "[]", "{}", ~s|{"format": "other"}|, <<0, 1, 255>>] do
        assert {:error, "This is not a file that Blackboex exported."} =
                 Flows.decode_package(content)
      end

      file = fn data ->
        Jason.encode!(Map.merge(%{"format" => "blackboex.flow", "version" => 1}, data))
      end

      assert {:error, message} = Flows.decode_package(file.(%{"version" => 2}))
      assert message =~ "another version"

      wrong = %{"version" => "1.0", "nodes" => [%{"id" => "n1"}], "edges" => []}
      flow = %{"slug" => "a", "name" => "Orders", "definition" => wrong}
      assert {:error, message} = Flows.decode_package(file.(%{"flows" => [flow]}))
      assert message =~ ~s|"Orders" cannot be used|

      table = %{"slug" => "t", "name" => "T", "columns" => [%{"name" => "Not Good"}]}
      assert {:error, message} = Flows.decode_package(file.(%{"tables" => [table]}))
      assert message =~ "lowercase"

      code = %{"path" => "/../../etc", "content" => "", "file_type" => "source"}
      api = %{"slug" => "x", "name" => "X", "files" => [code]}
      assert {:error, message} = Flows.decode_package(file.(%{"apis" => [api]}))
      assert message =~ "must start with /"

      good = %{flow | "definition" => %{}}
      assert {:error, message} = Flows.decode_package(file.(%{"flows" => [good, good]}))
      assert message =~ "same slug"
      assert {:error, _message} = Flows.decode_package(file.(%{"flows" => "x"}))
      assert {:error, message} = Flows.decode_package(file.(%{"flows" => [good]}))
      assert message =~ "main"
    end

    test "that points to nothing leaves the step empty, and says so", context do
      flow =
        flow(context, "Lost", [{"table", %{"name" => "Find", "table_id" => Ecto.UUID.generate()}}])

      plan = flow |> Flows.pack() |> Flows.plan_transfer(context.to)
      assert plan.missing.steps == [%{flow: "Lost", step: "Find"}]
      assert {:ok, sent} = Flows.transfer(plan, context.user.id, "a file")
      assert Flows.references(sent) == []
    end
  end

  describe "a template that needs something" do
    test "brings it once, and two flows share it", context do
      create = fn name ->
        flow_from_template_fixture(%{
          user: context.user,
          org: context.org,
          project: context.to,
          template_id: name
        })
      end

      one = create.("webhook_idempotent")
      two = create.("webhook_idempotent")
      assert [table] = Tables.list(context.to.id)
      assert Flows.references(one) == [{"table", table.id}]
      assert Flows.references(two) == Flows.references(one)

      parent = create.("sub_flow_orchestrator")
      [payment, _inventory] = Flows.references(parent)
      create.("sub_flow_orchestrator")
      names = for flow <- Flows.list_for_project(context.to.id), do: flow.name
      assert Enum.count(names, &(&1 == "Payment Validator")) == 1
      assert {"flow", id} = payment
      assert Flows.get_project_flow(context.to.id, id).name == "Payment Validator"
    end
  end

  describe "duplicate_flow/3" do
    test "makes a draft that uses the same things and keeps its limits", context do
      %{main: main} = orders(context)
      {:ok, main} = Flows.set_ai_limit(main, "5")
      assert {:ok, copy} = Flows.duplicate_flow(main, "Orders 2", context.user.id)

      assert %{name: "Orders 2", status: "draft"} = copy
      assert copy.definition == main.definition
      assert copy.error_flow_id == main.error_flow_id
      assert copy.ai_limit_micros == main.ai_limit_micros
      refute copy.slug == main.slug
      refute copy.webhook_secret == main.webhook_secret
      assert [%{summary: "Copy of Orders"}] = Flows.list_versions(copy)
    end
  end

  describe "to move" do
    test "is refused for what would break", context do
      %{main: main, child: child, api: api} = orders(context)
      assert Flows.move_flow(main, context.to.id) == {:error, :connected}
      assert Flows.move_flow(Flows.error_flow(main), context.to.id) == {:error, :connected}
      assert Apis.move_api(api, context.to.id) == {:error, :connected}

      {:ok, _flow} = Flows.delete_flow(main)
      assert {:ok, _api} = Apis.move_api(api, context.to.id)
      child = set_definition!(child, linear_definition())
      assert {:ok, _flow} = Flows.move_flow(child, context.to.id)
    end

    test "a flow of another project is not an error flow", context do
      flow = flow(context, "A", [])
      other = flow_fixture(%{user: context.user, org: context.org, project: context.to})
      assert Flows.set_error_flow(flow, other.id) == {:error, :not_found}
    end
  end
end
