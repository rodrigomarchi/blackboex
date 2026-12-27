defmodule Blackboex.LLM.IntegrationsTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.LLM
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.Integrations.Integration

  @key "sk-secret-0123456789"

  setup do
    {_user, org} = user_and_org_fixture()
    %{org: org, project: Blackboex.Projects.get_default_project(org.id)}
  end

  defp create(project, attrs) do
    LLM.create_integration(
      project,
      Map.merge(
        %{"provider" => "openai", "model" => "gpt-4o", "credentials" => %{"api_key" => @key}},
        attrs
      )
    )
  end

  defp errors(project, attrs) do
    {:error, changeset} = create(project, attrs)
    errors_on(changeset)
  end

  describe "create_integration/2" do
    test "only the first integration becomes active", %{project: project} do
      refute LLM.configured?(project.id)
      assert {:ok, %{active: true}} = create(project, %{})
      assert {:ok, %{active: false}} = create(project, %{"provider" => "deepseek"})
      assert LLM.configured?(project.id)
    end

    test "accepts many integrations with the same provider", %{project: project} do
      assert {:ok, %{name: "OpenAI"}} = create(project, %{})
      assert {:ok, %{name: "OpenAI 2"}} = create(project, %{"name" => ""})
      assert {:ok, %{name: "Cheap one"}} = create(project, %{"name" => " Cheap one "})
      assert %{name: ["has already been taken"]} = errors(project, %{"name" => "OpenAI"})

      other = Blackboex.Projects.get_default_project(org_fixture().id)
      assert {:ok, %{name: "OpenAI"}} = create(other, %{})
    end

    test "ignores the owner in the params", %{project: project} do
      other = Blackboex.Projects.get_default_project(org_fixture().id)
      {:ok, integration} = create(project, %{"project_id" => other.id, "active" => false})

      assert integration.project_id == project.id
      assert integration.active
    end

    test "encrypts the credentials and the options", %{project: project} do
      {:ok, integration} = create(project, %{"options" => %{"user" => "option-secret"}})

      %{rows: [[stored, options]]} =
        Repo.query!("SELECT credentials, options FROM llm_integrations WHERE id = $1", [
          Ecto.UUID.dump!(integration.id)
        ])

      refute stored =~ @key
      refute options =~ "option-secret"
      refute inspect(integration) =~ @key
      refute inspect(integration) =~ "option-secret"
    end

    test "validates what each provider needs", %{project: project} do
      assert %{provider: [_]} = errors(project, %{"provider" => "nope"})
      assert %{model: [_]} = errors(project, %{"model" => " "})

      assert %{credentials: ["API key can't be blank"]} =
               errors(project, %{"provider" => "groq", "credentials" => %{}})

      assert %{base_url: [_]} = errors(project, %{"provider" => "vllm"})
      assert %{base_url: [_]} = errors(project, %{"provider" => "azure"})
      assert %{base_url: [_]} = errors(project, %{"base_url" => "file:///etc/passwd"})

      assert %{credentials: [_]} =
               errors(project, %{"credentials" => %{"api_key" => "a\r\nX-Header: b"}})

      assert %{credentials: [_]} =
               errors(project, %{
                 "provider" => "amazon_bedrock",
                 "credentials" => %{"region" => "us-east-1", "access_key_id" => "id"}
               })
    end

    test "asks for one complete way to sign in", %{project: project} do
      assert %{credentials: ["Fill in API key, or Access token"]} =
               errors(project, %{"credentials" => %{}})

      assert {:ok, _} = create(project, %{"credentials" => %{"access_token" => "token"}})

      assert %{credentials: ["Fill in API key, or Access key ID and Secret access key"]} =
               errors(project, %{
                 "provider" => "amazon_bedrock",
                 "credentials" => %{"region" => "us-east-1", "access_key_id" => "id"}
               })
    end

    test "validates the extra headers and the options", %{project: project} do
      assert %{credentials: ["Extra HTTP headers must be written as Name: value"]} =
               errors(project, %{"credentials" => %{"api_key" => @key, "headers" => "nope"}})

      assert %{options: ["Temperature: must be a number"]} =
               errors(project, %{"options" => %{"temperature" => "hot"}})

      assert {:ok, %{options: %{"temperature" => "0.2"}}} =
               create(project, %{
                 "options" => %{"temperature" => "0.2", "top_p" => " ", "unknown" => "x"}
               })
    end

    test "refuses a file path as a Google service account", %{project: project} do
      assert %{credentials: ["Service account JSON is not valid"]} =
               errors(project, %{
                 "provider" => "google_vertex",
                 "credentials" => %{
                   "service_account_json" => "/etc/passwd",
                   "project_id" => "p"
                 }
               })
    end
  end

  describe "update_integration/2" do
    setup %{project: project} do
      {:ok, integration} =
        create(project, %{
          "provider" => "azure",
          "base_url" => "https://a.openai.azure.com/openai",
          "credentials" => %{"api_key" => @key, "deployment" => "d1", "headers" => "X-Team: a"},
          "options" => %{"temperature" => "0.2"}
        })

      %{integration: integration}
    end

    test "keeps an empty secret and clears an empty text", %{integration: integration} do
      {:ok, updated} =
        LLM.update_integration(integration, %{
          "model" => "gpt-5",
          "credentials" => %{"api_key" => "", "deployment" => "", "headers" => ""}
        })

      assert updated.model == "gpt-5"

      assert %{"api_key" => @key, "deployment" => nil, "headers" => "X-Team: a"} =
               updated.credentials

      assert updated.options == %{"temperature" => "0.2"}
    end

    test "removes a secret only when asked", %{integration: integration} do
      {:ok, updated} = LLM.update_integration(integration, %{"clear" => ["headers"]})
      assert %{"api_key" => @key, "headers" => nil} = updated.credentials

      assert {:error, _changeset} = LLM.update_integration(integration, %{"clear" => ["api_key"]})
    end

    test "never changes the provider or the owner", %{integration: integration} do
      {:ok, updated} =
        LLM.update_integration(integration, %{"provider" => "openai", "project_id" => "x"})

      assert {updated.provider, updated.project_id} == {"azure", integration.project_id}
    end

    test "closes the circuit of the integration", %{project: project, integration: integration} do
      for _ <- 1..5, do: CircuitBreaker.record_failure({project.id, integration.id})
      refute LLM.available?(project.id)

      {:ok, _} = LLM.update_integration(integration, %{})
      assert LLM.available?(project.id)
    end
  end

  test "get_integration/2 finds only the ones of the project", %{project: project} do
    {:ok, integration} = create(project, %{})
    other = Blackboex.Projects.get_default_project(org_fixture().id)

    assert LLM.get_integration(project.id, integration.id).id == integration.id
    refute LLM.get_integration(other.id, integration.id)
    refute LLM.get_integration(project.id, "openai")
  end

  test "list_integrations/1 leaves the secrets out", %{project: project} do
    {:ok, _} =
      create(project, %{
        "provider" => "amazon_bedrock",
        "credentials" => %{
          "api_key" => @key,
          "region" => "eu-west-1",
          "headers" => "X-Token: header-secret"
        },
        "options" => %{"max_tokens" => "10"}
      })

    assert [summary] = LLM.list_integrations(project.id)
    assert summary.masked_key == "sk-sec...6789"
    assert summary.settings == %{"region" => "eu-west-1"}
    assert summary.stored_secrets == ["api_key", "headers"]
    assert summary.options == %{"max_tokens" => "10"}
    refute inspect(summary) =~ @key
    refute inspect(summary) =~ "header-secret"
  end

  test "activate_integration/1 replaces the active one", %{project: project} do
    {:ok, _} = create(project, %{})
    {:ok, second} = create(project, %{"provider" => "groq"})
    {:ok, active} = LLM.activate_integration(second)

    assert [%{provider: "groq", active: true}, %{provider: "openai", active: false}] =
             LLM.list_integrations(project.id)

    # Again, with a record that is out of date and with one that already says active
    for record <- [second, active] do
      assert {:ok, _} = LLM.activate_integration(record)
      assert LLM.get_integration(project.id, second.id).active
    end
  end

  test "delete_integration/1 removes it, also twice", %{project: project} do
    {:ok, integration} = create(project, %{})
    assert :ok = LLM.delete_integration(integration)
    assert :ok = LLM.delete_integration(integration)
    refute Repo.get(Integration, integration.id)
  end
end
