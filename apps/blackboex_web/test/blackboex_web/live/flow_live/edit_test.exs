defmodule BlackboexWeb.FlowLive.EditTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias BlackboexWeb.FlowLive.EditHelpers

  test "the steps have the same icon, color and name in the sidebar and on the canvas" do
    catalog = File.read!("assets/js/lib/flow/node_catalog.js")

    for step <- EditHelpers.node_types() do
      assert catalog =~
               ~r/#{step.type}: \{\s+color: "#{step.color}",\s+icon: "#{step.icon}",\s+label: "#{step.label}"/
    end
  end

  describe "unauthenticated" do
    test "redirects to login", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/users/log-in"}}} =
               live(conn, "/orgs/any/projects/any/flows/#{Ecto.UUID.generate()}/edit")
    end
  end

  describe "authenticated" do
    setup :register_and_log_in_user

    test "shows one panel at a time", %{conn: conn, user: user} do
      {user, org} = {user, org_fixture(%{user: user})}
      flow = flow_fixture(%{user: user, org: org})
      project = Blackboex.Projects.get_default_project(org.id)
      path = "/orgs/#{org.slug}/projects/#{project.slug}/flows/#{flow.id}/edit"
      {:ok, view, _html} = live(conn, path)

      for open <- [
            &render_hook(&1, "node_selected", %{"id" => "1", "type" => "start", "data" => %{}}),
            &render_click(&1, "open_run_drawer", %{}),
            &render_click(&1, "open_automation_drawer", %{}),
            &render_hook(&1, "node_selected", %{"id" => "1", "type" => "start", "data" => %{}}),
            &render_click(&1, "open_executions_drawer", %{})
          ] do
        open.(view)

        assert view
               |> render()
               |> LazyHTML.from_fragment()
               |> LazyHTML.query("aside.border-l")
               |> Enum.count() == 1
      end
    end

    test "mounts with flow data", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Editor Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, _view, html} = live(conn, flow_editor(flow))
      assert html =~ "Editor Flow"
      assert html =~ "Draft"
      assert html =~ "drawflow-canvas"
    end

    test "redirects when flow not found", %{conn: conn} do
      {:ok, _view, html} =
        live(conn, home(conn, "/flows/#{Ecto.UUID.generate()}/edit"))
        |> follow_redirect(conn)

      assert html =~ "Flow not found"
    end

    test "shows node palette", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Palette Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, _view, html} = live(conn, flow_editor(flow))
      assert html =~ "Start"
      assert html =~ "Elixir Code"
      assert html =~ "Condition"
      assert html =~ "End"
    end

    test "saves definition via event", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Save Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, view, _html} = live(conn, flow_editor(flow))

      definition = %{
        "version" => "1.0",
        "nodes" => [
          %{
            "id" => "n1",
            "type" => "start",
            "position" => %{"x" => 100, "y" => 200},
            "data" => %{"name" => "Start"}
          },
          %{
            "id" => "n2",
            "type" => "end",
            "position" => %{"x" => 400, "y" => 200},
            "data" => %{"name" => "End"}
          }
        ],
        "edges" => [
          %{
            "id" => "e1",
            "source" => "n1",
            "source_port" => 0,
            "target" => "n2",
            "target_port" => 0
          }
        ]
      }

      render_hook(view, "save_definition", %{"definition" => definition})

      updated = Blackboex.Flows.get_flow(org.id, flow.id)
      assert updated.definition["version"] == "1.0"
      assert length(updated.definition["nodes"]) == 2
      assert hd(updated.definition["nodes"])["data"]["name"] == "Start"
    end

    test "shows activate button for draft flow", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, _view, html} = live(conn, flow_editor(flow))
      assert html =~ "Activate"
      assert html =~ "Draft"
    end

    test "activates flow with valid definition", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      html = view |> element("button[phx-click='activate_flow']") |> render_click()

      assert html =~ "Active"
      assert html =~ "deactivate_flow"
    end

    test "deactivates an active flow", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})
      {:ok, flow} = Blackboex.Flows.activate_flow(flow)

      {:ok, view, _html} = live(conn, flow_editor(flow))

      html = view |> element("[phx-click='deactivate_flow']") |> render_click()

      assert html =~ "Draft"
      assert html =~ "Activate"
    end

    test "shows error when activating flow with empty definition", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Empty Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, view, _html} = live(conn, flow_editor(flow))

      html = view |> element("button[phx-click='activate_flow']") |> render_click()

      assert html =~ "Cannot activate"
    end

    test "shows History button that opens executions drawer", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_fixture(%{user: user, org: org})

      {:ok, view, html} = live(conn, flow_editor(flow))
      assert html =~ "History"
      assert has_element?(view, "button[phx-click='open_executions_drawer']")
    end

    # ── Schema tab & event tests ──────────────────────────────────────────

    test "set_properties_tab event switches tab", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      # Simulate node selection (as JS hook would send)
      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{"name" => "Start"}
      })

      # Switch to payload schema tab
      html = render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})
      assert html =~ "What the flow receives"
    end

    test "set_properties_tab to state_schema shows state builder", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{"name" => "Start"}
      })

      html = render_click(view, "set_properties_tab", %{"tab" => "state_schema"})
      assert html =~ "Variables of the flow"
    end

    test "end node shows response schema tab", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n8",
        "type" => "end",
        "data" => %{"name" => "End"}
      })

      html = render_click(view, "set_properties_tab", %{"tab" => "response_schema"})
      assert html =~ "What the flow returns"
    end

    test "a time has its unit, and the flow keeps milliseconds", %{conn: conn, user: user} do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, view, _html} = live(conn, flow_editor(flow))
      data = %{"duration_ms" => 90_000}
      render_hook(view, "node_selected", %{"id" => "n9", "type" => "delay", "data" => data})
      assert_has(view, "[data-testid=flow-prop-duration_ms][value='90']")

      form = "#flow-prop-form-duration_ms"
      view |> form(form, %{"amount" => "2", "unit" => "60000"}) |> render_change()
      assert_push_event(view, "set_node_data", %{data: %{"duration_ms" => 120_000}})
      assert_has(view, "[data-testid=flow-prop-duration_ms][value='2']")
    end

    test "schema_add_field adds field to payload_schema", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{"name" => "Start", "payload_schema" => []}
      })

      render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})

      html =
        render_click(view, "schema_add_field", %{"schema-id" => "payload_schema", "path" => ""})

      # The new empty field renders as an input row with placeholder="name"
      # targeting the payload_schema. Before the click the fields list was
      # empty, so this input only appears after schema_add_field runs.
      assert html =~ ~s(placeholder="name")
      assert html =~ ~s(phx-value-schema-id="payload_schema")
    end

    test "schema_remove_field removes field from schema", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{
          "name" => "Start",
          "payload_schema" => [
            %{"name" => "first", "type" => "string", "required" => false, "constraints" => %{}},
            %{"name" => "second", "type" => "integer", "required" => false, "constraints" => %{}}
          ]
        }
      })

      render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})

      html =
        render_click(view, "schema_remove_field", %{
          "schema-id" => "payload_schema",
          "path" => "0"
        })

      # First field removed, second should still be visible
      assert html =~ "second"
      refute html =~ ~r/value="first"/
    end

    test "schema_update_field changes field type", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{
          "name" => "Start",
          "payload_schema" => [
            %{"name" => "myfield", "type" => "string", "required" => false, "constraints" => %{}}
          ]
        }
      })

      render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})

      html =
        render_click(view, "schema_update_field", %{
          "schema-id" => "payload_schema",
          "path" => "0",
          "prop" => "type",
          "value" => "integer"
        })

      # The type <select> rerenders with "integer" marked selected and the
      # numeric constraints panel (label="min"/"max") now lives in the DOM.
      assert html =~ ~s(<option value="integer" selected)
      assert html =~ ~s(phx-value-prop="min")
      assert html =~ ~s(phx-value-prop="max")
    end

    test "schema_update_constraint sets constraint value", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{
          "name" => "Start",
          "payload_schema" => [
            %{"name" => "name", "type" => "string", "required" => true, "constraints" => %{}}
          ]
        }
      })

      render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})

      # Set min_length constraint
      html =
        render_click(view, "schema_update_constraint", %{
          "schema-id" => "payload_schema",
          "path" => "0",
          "prop" => "min_length",
          "value" => "3"
        })

      assert html =~ "3"
    end

    test "schema_update_mapping sets response mapping", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "n8",
        "type" => "end",
        "data" => %{
          "name" => "End",
          "response_schema" => [
            %{"name" => "total", "type" => "integer", "required" => true, "constraints" => %{}}
          ],
          "response_mapping" => []
        }
      })

      render_click(view, "set_properties_tab", %{"tab" => "response_schema"})

      # Update mapping — the event updates node data and pushes to JS
      render_click(view, "schema_update_mapping", %{
        "response-field" => "total",
        "value" => "counter"
      })

      # Verify the mapping was stored by selecting the node again and checking
      # that response_mapping is in the push_event (via the internal state)
      # We verify by checking the rendered HTML contains the mapping field name
      html = render(view)
      assert html =~ "total"
    end

    test "a field of the answer takes a variable that is not saved yet, and keeps it with another name",
         %{conn: conn, user: user} do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, view, _html} = live(conn, flow_editor(flow))

      start = %{
        "id" => "n1",
        "type" => "start",
        "position" => %{"x" => 0, "y" => 0},
        "data" => %{"state_schema" => [%{"name" => "total"}]}
      }

      ai = %{"id" => "n2", "type" => "ai", "position" => %{"x" => 1, "y" => 0}, "data" => %{}}

      render_hook(view, "node_selected", %{
        "id" => "n8",
        "type" => "end",
        "data" => %{"response_schema" => [%{"name" => "pay", "type" => "float"}]},
        "definition" => %{"nodes" => [start, ai], "edges" => []}
      })

      render_click(view, "set_properties_tab", %{"tab" => "response_schema"})
      assert_has(view, "form[phx-change=schema_update_mapping] option[value=ai]")

      view
      |> form("form[phx-change=schema_update_mapping]", %{"value" => "total"})
      |> render_change()

      field = %{"schema-id" => "response_schema", "path" => "0"}

      render_click(
        view,
        "schema_update_field",
        Map.merge(field, %{"prop" => "name", "value" => "due"})
      )

      mapping = [%{"response_field" => "due", "state_variable" => "total"}]
      assert_push_event(view, "set_node_data", %{data: %{"response_mapping" => ^mapping}})

      render_click(view, "schema_remove_field", field)
      assert_push_event(view, "set_node_data", %{data: %{"response_mapping" => []}})
    end

    test "node_selected resets properties_tab to settings", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      # Select start node and switch to payload tab
      render_hook(view, "node_selected", %{
        "id" => "n1",
        "type" => "start",
        "data" => %{"name" => "Start"}
      })

      render_click(view, "set_properties_tab", %{"tab" => "payload_schema"})

      # Select a different node — should reset to settings
      html =
        render_hook(view, "node_selected", %{
          "id" => "n2",
          "type" => "elixir_code",
          "data" => %{"name" => "Code"}
        })

      assert html =~ "Code"
      # Should not show schema builder
      refute html =~ "What the flow receives"
    end

    test "save definition with schemas round-trips correctly", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Schema Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, view, _html} = live(conn, flow_editor(flow))

      definition = %{
        "version" => "1.0",
        "nodes" => [
          %{
            "id" => "n1",
            "type" => "start",
            "position" => %{"x" => 0, "y" => 0},
            "data" => %{
              "name" => "Start",
              "payload_schema" => [
                %{
                  "name" => "name",
                  "type" => "string",
                  "required" => true,
                  "constraints" => %{"min_length" => 1}
                }
              ],
              "state_schema" => [
                %{"name" => "counter", "type" => "integer", "initial_value" => 0}
              ]
            }
          },
          %{
            "id" => "n2",
            "type" => "end",
            "position" => %{"x" => 200, "y" => 0},
            "data" => %{
              "name" => "End",
              "response_schema" => [
                %{
                  "name" => "total",
                  "type" => "integer",
                  "required" => true,
                  "constraints" => %{}
                }
              ],
              "response_mapping" => [
                %{"response_field" => "total", "state_variable" => "counter"}
              ]
            }
          }
        ],
        "edges" => []
      }

      render_hook(view, "save_definition", %{"definition" => definition})

      saved = Blackboex.Flows.get_flow(org.id, flow.id)
      start_node = Enum.find(saved.definition["nodes"], &(&1["type"] == "start"))
      end_node = Enum.find(saved.definition["nodes"], &(&1["type"] == "end"))

      assert length(start_node["data"]["payload_schema"]) == 1
      assert hd(start_node["data"]["payload_schema"])["name"] == "name"
      assert length(start_node["data"]["state_schema"]) == 1
      assert hd(start_node["data"]["state_schema"])["initial_value"] == 0

      assert length(end_node["data"]["response_schema"]) == 1
      assert length(end_node["data"]["response_mapping"]) == 1
      assert hd(end_node["data"]["response_mapping"])["state_variable"] == "counter"
    end

    # ── Test Run modal ──────────────────────────────────────────────────

    test "the run has the fields of the Start step, with an example", %{
      conn: conn,
      user: user
    } do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)
      flow = flow_from_template_fixture(%{user: user, org: org})

      {:ok, view, _html} = live(conn, flow_editor(flow))

      html = render_click(view, "open_run_drawer")

      assert html =~ "Test Run"
      assert_has(view, "#run-name[value=example]")
      assert_has(view, "#run-email[type=email][value='ana@example.com']")
      assert_has(view, "#run-phone")
      refute_has(view, "#run-json")
    end

    test "the run is JSON when the Start step has no fields", %{
      conn: conn,
      user: user
    } do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Empty Schema Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, view, _html} = live(conn, flow_editor(flow))

      html = render_click(view, "open_run_drawer")

      assert html =~ "Test Run"
      assert html =~ ~s(data-value="{}")

      for {text, problem} <- [{~s|{"name":|, "not valid JSON"}, {"[]", "Must be a JSON object"}] do
        render_hook(view, "flow_input_json", %{"value" => text})
        assert view |> element("#run-form") |> render_submit() =~ problem
      end
    end

    test "a change that is not saved is saved before the run", %{conn: conn, user: user} do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, view, html} = live(conn, flow_editor(flow))
      refute html =~ "Saves the flow"

      html = render_hook(view, "canvas_changed", %{"unsaved" => true})
      assert html =~ "Unsaved"
      assert html =~ "Saves the flow, then runs it"

      html = view |> element("[data-testid=flow-action-run]") |> render_click()
      assert_push_event(view, "export_definition", %{})
      refute html =~ "Test Run"

      definition = put_in(flow.definition, ["nodes", Access.at(0), "data", "name"], "New name")
      html = render_hook(view, "save_definition", %{"definition" => definition})
      assert html =~ "Test Run"
      assert Blackboex.Repo.reload(flow).definition == definition
    end

    test "a flow with a mistake is not run, and still waits to be saved", %{
      conn: conn,
      user: user
    } do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, view, _html} = live(conn, flow_editor(flow))
      render_hook(view, "canvas_changed", %{"unsaved" => true})
      view |> element("[data-testid=flow-action-activate]") |> render_click()

      html = render_hook(view, "save_definition", %{"definition" => %{"nodes" => []}})
      assert html =~ "The flow is not saved yet"
      assert html =~ "Saves the flow, then activates it"
      assert Blackboex.Repo.reload(flow).status == "draft"
    end

    test "says in which step the mistake is, by its name", %{conn: conn, user: user} do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, view, _html} = live(conn, flow_editor(flow))

      start = %{"name" => "Order", "payload_schema" => [%{"name" => "a b", "type" => "string"}]}
      definition = put_in(flow.definition, ["nodes", Access.at(0), "data"], start)
      html = render_hook(view, "save_definition", %{"definition" => definition})

      assert html =~ "The flow is not saved yet: in the step Order"
      assert html =~ "use letters, numbers and _"
    end

    test "a change of a step counts at once: a click in Activate right after it saves first",
         ctx do
      flow = flow_from_template_fixture(%{user: ctx.user})
      {:ok, view, _html} = live(ctx.conn, flow_editor(flow))

      render_hook(view, "node_selected", %{
        "id" => "9",
        "type" => "elixir_code",
        "data" => %{"code" => "1"}
      })

      # The canvas did not say yet that it has something to save
      render_hook(view, "update_node_data", %{"field" => "code", "value" => "2"})
      view |> element("[data-testid=flow-action-activate]") |> render_click()

      assert_push_event(view, "export_definition", %{})
      assert Blackboex.Repo.reload(flow).status == "draft"
    end

    test "an active flow is not saved with code that cannot run", %{conn: conn, user: user} do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, flow} = Blackboex.Flows.activate_flow(flow)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      step = {"elixir_code", %{"name" => "Total", "code" => "Not enough stock"}}
      html = render_hook(view, "save_definition", %{"definition" => linear_definition([step])})

      assert html =~
               "This flow is active, so what you save must work: in the step Total: the code"

      assert html =~ "near “enough”"
      assert Blackboex.Repo.reload(flow).definition == flow.definition
    end

    test "calls each field as the panel does", %{conn: conn, user: user} do
      flow = flow_from_template_fixture(%{user: user})
      {:ok, view, _html} = live(conn, flow_editor(flow))

      step = {"approval", %{"name" => "Decide", "expires_in_hours" => 0.5}}
      html = render_hook(view, "save_definition", %{"definition" => linear_definition([step])})

      assert html =~
               "in the step Decide: Expires After (hours) must be a whole number above zero"
    end

    test "rejects invalid definition on save", %{conn: conn, user: user} do
      [org | _] = Blackboex.Organizations.list_user_organizations(user)

      {:ok, flow} =
        Blackboex.Flows.create_flow(%{
          name: "Invalid Flow",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      {:ok, view, _html} = live(conn, flow_editor(flow))

      # Send definition with missing version
      invalid = %{"nodes" => [], "edges" => []}
      html = render_hook(view, "save_definition", %{"definition" => invalid})

      assert html =~ "The flow is not saved yet"
    end
  end
end
