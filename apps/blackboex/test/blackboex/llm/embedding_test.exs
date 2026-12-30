defmodule Blackboex.LLM.EmbeddingTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  import Mox

  alias Blackboex.LLM
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Providers
  alias Blackboex.LLM.ReqLLMClient
  alias Blackboex.ReqLLMFixtures

  defp provider(id), do: id |> LLM.get_provider() |> elem(1)

  test "each provider says which of its models give the meaning of texts" do
    assert Enum.any?(
             LLM.list_embedding_models(provider("openai")),
             &match?({"text-embedding-3-small", _}, &1)
           )

    assert LLM.embeds?(provider("ollama"))
    refute LLM.embeds?(provider("anthropic"))
    assert Enum.count(LLM.list_providers(), &LLM.embeds?/1) > 5
  end

  # The real client, against a server of ours that answers as the provider does
  test "sends the texts with the key and the address of the integration" do
    for {id, model, address, credentials} <- [
          {"openai", "text-embedding-3-small", nil, %{"api_key" => "sk-mine"}},
          {"vllm", "my/embedder", "https://my-server.test/v1", %{"api_key" => "sk-mine"}},
          {"ollama", "nomic-embed-text", "http://my-server.test:11434/v1", %{}}
        ] do
      integration =
        llm_integration_fixture(%{
          provider: id,
          model: "some-model",
          base_url: address,
          credentials: credentials
        })

      answer = %{
        object: "list",
        data: [%{index: 0, embedding: [0.6, 0.8]}, %{index: 1, embedding: [1.0, 0.0]}],
        model: model,
        usage: %{prompt_tokens: 5, total_tokens: 5}
      }

      replay =
        ReqLLMFixtures.replay(fn _path ->
          %{status: 200, content_type: "application/json", chunks: [Jason.encode!(answer)]}
        end)

      {:ok, options} = Providers.embedding_options(integration, model)

      options =
        Keyword.drop(options, [:integration_id, :model]) ++ Keyword.delete(replay, :max_retries)

      {spec, options} = Keyword.pop!(options, :model_spec)

      assert {:ok, %{vectors: [[0.6, 0.8], [1.0, _]], usage: %{input_tokens: 5}}} =
               ReqLLMClient.embed(["one", "two"], [model: spec] ++ options)

      assert_received {:llm_request, request}
      assert %{"input" => ["one", "two"], "model" => ^model} = request.body
      assert request.url =~ "/embeddings"
      if address, do: assert(String.starts_with?(request.url, address))
      if credentials != %{}, do: assert(request.headers["authorization"] == "Bearer sk-mine")
    end
  end

  test "without the integration there is no call" do
    project = project_fixture()
    options = [project_id: project.id, organization_id: project.organization_id, user_id: 1]
    assert LLM.embed(["a"], options ++ [model: "x"]) == {:error, :not_configured}

    other = llm_integration_fixture()
    options = options ++ [model: "x", integration_id: other.id]
    assert LLM.embed(["a"], options) == {:error, :not_configured}
  end

  test "an error of the provider is a short one" do
    integration = llm_integration_fixture(%{provider: "openai", model: "gpt-5.2"})
    expect(ClientMock, :embed, fn ["a"], _options -> {:error, %{status: 401}} end)

    assert {:error, :invalid_api_key} =
             LLM.embed(["a"],
               integration_id: integration.id,
               model: "text-embedding-3-small",
               organization_id: integration.organization_id,
               project_id: integration.project_id,
               user_id: user_fixture().id
             )
  end
end
