defmodule Blackboex.LLM.ConfigTest do
  # async: false because some tests replace the client in the application env
  use Blackboex.DataCase, async: false

  @moduletag :unit

  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.ReqLLMClient

  setup do
    {_user, org} = user_and_org_fixture()
    %{project: Blackboex.Projects.get_default_project(org.id)}
  end

  defp use_real_client(_context) do
    Application.put_env(:blackboex, :llm_client, ReqLLMClient)
    on_exit(fn -> Application.put_env(:blackboex, :llm_client, ClientMock) end)
  end

  describe "without an integration" do
    setup :use_real_client

    test "no client is available", %{project: project} do
      assert {:error, :not_configured} = Config.client_for_project(project.id)
      assert {:error, :not_configured} = Config.resolve_client(project_id: project.id)
      assert {:error, :not_configured} = Config.resolve_client([])
    end
  end

  test "the mock client needs no integration", %{project: project} do
    assert {:ok, ClientMock, opts} = Config.client_for_project(project.id)
    assert opts[:model]
  end

  test "resolves the active integration of each project", %{project: project} do
    llm_integration_fixture(%{
      project: project,
      provider: "deepseek",
      model: "deepseek-flash",
      credentials: %{"api_key" => "key-a"}
    })

    other = llm_integration_fixture(%{credentials: %{"api_key" => "key-b"}})

    assert {:ok, ClientMock, opts} = Config.client_for_project(project.id)
    assert opts[:provider] == :deepseek
    assert opts[:model] == "deepseek:deepseek-flash"
    assert opts[:api_key] == "key-a"

    assert {:ok, ClientMock, opts} = Config.client_for_project(other.project_id)
    assert opts[:provider] == :anthropic
    assert opts[:api_key] == "key-b"
  end

  test "an explicit client keeps only its request options" do
    assert {:ok, ReqLLMClient, [api_key: "k", model: "openai:x"]} =
             Config.resolve_client(
               client: ReqLLMClient,
               api_key: "k",
               model: "openai:x",
               user_id: 1
             )
  end
end
