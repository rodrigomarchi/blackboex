defmodule BlackboexWeb.ProjectLive.LlmIntegrationsTest do
  use BlackboexWeb.ConnCase, async: false

  import Ecto.Query, only: [where: 2]
  import Mox

  @moduletag :liveview

  alias Blackboex.LLM
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Usage
  alias Blackboex.Repo
  alias ReqLLM.Error.API.Request

  @key "sk-never-show-me-0123456789"

  setup [:register_and_log_in_user, :create_org, :create_project]
  setup :set_mox_from_context

  setup %{org: org, project: project} do
    %{path: ~p"/orgs/#{org.slug}/projects/#{project.slug}/settings/integrations"}
  end

  defp choose(view, provider) do
    view
    |> element("#integration_provider")
    |> render_change(%{"integration" => %{"provider" => provider}})
  end

  defp save(view, params) do
    view |> form("#llm-integration-form", %{"integration" => params}) |> render_submit()
  end

  defp row(integration), do: "#integration-#{integration.id}"

  defp click(view, integration, button),
    do: view |> element("#{row(integration)} button", button) |> render_click()

  defp remove(view, integration) do
    click(view, integration, "Remove")
    view |> element("#confirm-dialog-accept") |> render_click()
  end

  defp only(project) do
    [%{id: id}] = LLM.list_integrations(project.id)
    LLM.get_integration(project.id, id)
  end

  test "adds an integration and never shows its key",
       %{conn: conn, path: path, project: project} do
    {:ok, view, _html} = live(conn, path)
    assert_has(view, ~s([data-role="llm-empty"]))

    choose(view, "deepseek")
    html = save(view, %{"model" => "deepseek-flash", "credentials" => %{"api_key" => @key}})

    assert html =~ "Integration saved"
    refute html =~ @key
    refute inspect(:sys.get_state(view.pid), limit: :infinity) =~ @key
    refute_has(view, ~s([data-role="llm-empty"]))

    integration = only(project)
    assert_has(view, row(integration), "Active")
    assert {integration.name, integration.model} == {"DeepSeek", "deepseek-flash"}
    assert integration.credentials["api_key"] == @key
  end

  test "shows every credential and every option of each provider", %{conn: conn, path: path} do
    {:ok, view, _html} = live(conn, path)
    refute_has(view, "#credential-api_key")

    for provider <- LLM.list_providers() do
      page = view |> choose(provider.id) |> LazyHTML.from_fragment()

      ids =
        Enum.map(provider.fields, &"credential-#{&1.name}") ++
          Enum.map(provider.options, &"option-#{&1.name}")

      shown = page |> LazyHTML.query("#llm-integration-form [name]") |> LazyHTML.attribute("id")
      assert ids -- shown == [], "#{provider.id} misses a field"
    end
  end

  test "saves the options as they were typed", %{conn: conn, path: path, project: project} do
    {:ok, view, _html} = live(conn, path)
    choose(view, "anthropic")

    save(view, %{
      "name" => "Careful",
      "model" => "claude-sonnet-5-6",
      "credentials" => %{"api_key" => @key, "headers" => "X-Team: a"},
      "options" => %{
        "max_tokens" => "2000",
        "reasoning_effort" => "low",
        "web_search" => ~s({"max_uses": 2}),
        "input_price" => "1.5"
      }
    })

    integration = only(project)
    assert integration.name == "Careful"

    assert integration.options == %{
             "max_tokens" => "2000",
             "reasoning_effort" => "low",
             "web_search" => ~s({"max_uses": 2}),
             "input_price" => "1.5"
           }

    assert_has(view, row(integration), "4 options set")
    click(view, integration, "Edit")
    assert_has(view, ~s(#option-max_tokens[value="2000"]))
    assert_has(view, ~s(#option-reasoning_effort option[selected][value="low"]))
    assert_has(view, "#options-#{integration.id}-generation[open]", "2 options set")
    refute_has(view, "#options-#{integration.id}-connection[open]")
  end

  test "explains what is wrong and keeps what was typed",
       %{conn: conn, path: path, project: project} do
    {:ok, view, _html} = live(conn, path)
    choose(view, "azure")

    html =
      save(view, %{
        "name" => "Mine",
        "model" => "gpt",
        "base_url" => "not a url",
        "credentials" => %{"api_key" => @key, "deployment" => "my-deployment"},
        "options" => %{"temperature" => "hot"}
      })

    refute html =~ @key
    assert_has(view, ~s([data-role="form-errors"]), "http or https")
    assert_has(view, ~s([data-role="form-errors"]), "Temperature: must be a number")
    assert_has(view, ~s(#credential-deployment[value="my-deployment"]))
    assert_has(view, ~s(input[name="integration[name]"][value="Mine"]))
    assert_has(view, ~s(#option-temperature[value="hot"]))
    refute LLM.configured?(project.id)
  end

  test "accepts two integrations of the same provider",
       %{conn: conn, path: path, project: project} do
    {:ok, view, _html} = live(conn, path)

    for model <- ["gpt-4o", "gpt-5"] do
      choose(view, "openai")
      save(view, %{"model" => model, "credentials" => %{"api_key" => @key}})
    end

    assert ["OpenAI", "OpenAI 2"] = project.id |> LLM.list_integrations() |> Enum.map(& &1.name)
  end

  describe "with integrations" do
    setup %{project: project} do
      anthropic =
        llm_integration_fixture(%{
          project: project,
          credentials: %{"api_key" => @key, "headers" => "X-Secret: header-secret"}
        })

      openai = llm_integration_fixture(%{project: project, provider: "openai", model: "gpt-4o"})
      %{anthropic: anthropic, openai: openai}
    end

    test "edits the model and keeps the key",
         %{conn: conn, path: path, project: project, anthropic: anthropic} do
      {:ok, view, html} = live(conn, path)
      refute html =~ @key

      html = click(view, anthropic, "Edit")
      refute html =~ @key
      refute html =~ "header-secret"
      refute_has(view, "#llm-integration-form select[name='integration[provider]']")
      save(view, %{"model" => "claude-opus-5-6", "credentials" => %{"api_key" => ""}})

      integration = LLM.get_integration(project.id, anthropic.id)
      assert integration.model == "claude-opus-5-6"
      assert integration.credentials["api_key"] == @key
      assert integration.credentials["headers"] == "X-Secret: header-secret"
    end

    test "removes one saved secret",
         %{conn: conn, path: path, project: project, anthropic: anthropic} do
      {:ok, view, _html} = live(conn, path)
      click(view, anthropic, "Edit")
      save(view, %{"clear" => %{"headers" => "true"}})

      integration = LLM.get_integration(project.id, anthropic.id)
      assert integration.credentials["api_key"] == @key
      refute integration.credentials["headers"]
    end

    test "changes the active integration",
         %{conn: conn, path: path, project: project, anthropic: anthropic, openai: openai} do
      {:ok, view, _html} = live(conn, path)
      click(view, openai, "Use")

      assert_has(view, row(openai), "Active")
      refute_has(view, row(anthropic), "Active")
      assert LLM.get_integration(project.id, openai.id).active
    end

    test "removes an integration, also when it is already gone",
         %{conn: conn, path: path, project: project, openai: openai, anthropic: anthropic} do
      {:ok, view, _html} = live(conn, path)
      remove(view, openai)

      refute_has(view, row(openai))
      refute LLM.get_integration(project.id, openai.id)

      :ok = LLM.delete_integration(anthropic)
      assert remove(view, anthropic) =~ "Integration not found"
    end

    test "tests the connection of the chosen integration and records its usage",
         %{conn: conn, path: path, project: project, user: user, openai: openai} do
      can_do_everything()

      {:ok, view, _html} = live(conn, path)
      click(view, openai, "Test")
      render_async(view)

      assert_has(view, row(openai), "Connection OK")

      usages = Repo.all(where(Usage, project_id: ^project.id, operation: "llm_integration_test"))
      assert length(usages) == 3
      assert Enum.all?(usages, &({&1.provider, &1.user_id} == {"openai", user.id}))
    end

    test "says which ability of the model does not work", %{
      conn: conn,
      path: path,
      openai: openai
    } do
      can_do_everything()
      stub_objects(fn _model, _messages, _schema, _opts -> {:error, :timeout} end)

      {:ok, view, _html} = live(conn, path)
      click(view, openai, "Test")
      render_async(view)

      refute_has(view, row(openai), "Connection OK")
      assert_has(view, row(openai), "took too long")
    end

    defp can_do_everything do
      usage = %{input_tokens: 1, output_tokens: 1, cost_micros: 1}

      ClientMock
      |> stub(:stream_text, fn _prompt, opts ->
        assert opts[:model] == "openai:gpt-4o"

        {:ok,
         if(opts[:tools],
           do: tool_calls_fixture([{"say", %{}}]),
           else: %{content: "ok", usage: usage}
         )}
      end)

      stub_objects(fn _model, _messages, _schema, _opts ->
        {:ok, %{object: %{"word" => "ok"}, usage: usage}}
      end)
    end

    test "shows what the provider answered", %{conn: conn, path: path, openai: openai} do
      error = Request.exception(status: 404, reason: "model not found")

      ClientMock
      |> expect(:stream_text, fn _prompt, _opts -> {:error, :invalid_api_key} end)
      |> expect(:stream_text, fn _prompt, _opts -> {:error, error} end)

      {:ok, view, _html} = live(conn, path)

      for message <- ["refused the key", "model not found"] do
        click(view, openai, "Test")
        render_async(view)
        assert_has(view, row(openai), message)
      end
    end

    test "ignores an integration of another project", %{conn: conn, path: path} do
      other = llm_integration_fixture()
      {:ok, view, _html} = live(conn, path)

      for event <- ~w(edit activate delete test_connection) do
        assert render_click(view, event, %{"id" => other.id}) =~ "Integration not found"
      end

      assert LLM.get_integration(other.project_id, other.id)
    end
  end

  test "is closed to other users", %{path: path} do
    conn = build_conn() |> log_in_user(user_fixture()) |> get(path)
    assert conn.status in [403, 404]
  end
end
