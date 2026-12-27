defmodule Blackboex.LLM.ProviderOptionsTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.LLM.ProviderOptions
  alias Blackboex.LLM.Providers
  alias ReqLLM.Provider.Options

  defp option(provider, name),
    do: provider |> ProviderOptions.list() |> Enum.find(&(&1.name == name))

  describe "list/1" do
    test "offers every option of ReqLLM, except the excluded ones" do
      generation = Keyword.keys(Options.generation_schema().schema)

      for provider <- Providers.list() do
        own =
          case ReqLLM.Providers.get(provider.key) do
            {:ok, module} -> Keyword.keys(module.provider_schema().schema)
            {:error, _reason} -> []
          end

        offered = Enum.map(provider.options, & &1.name)
        assert (generation ++ own) -- (offered ++ ProviderOptions.excluded()) == []
        assert offered == Enum.uniq(offered), "#{provider.id} has repeated options"
      end
    end

    test "leaves out no option that ReqLLM does not have" do
      known =
        Enum.flat_map(ReqLLM.Providers.list(), fn key ->
          {:ok, module} = ReqLLM.Providers.get(key)
          Keyword.keys(module.provider_schema().schema)
        end) ++ Keyword.keys(Options.generation_schema().schema)

      fields = for provider <- Providers.list(), field <- provider.fields, do: field.name
      assert (ProviderOptions.excluded() -- known) -- fields == []
    end

    test "writes the labels as words, with the acronyms in capitals" do
      assert option(:google, :google_api_version).label == "Google API version"
      assert option(:anthropic, :max_tokens).label == "Max tokens"
    end

    test "describes the input of each type" do
      assert %{input: :number, group: :generation} = option(:openai, :max_tokens)
      assert %{input: :select, choices: ["true", "false"]} = option(:openai, :store)
      assert %{input: :textarea, group: :provider, hint: hint} = option(:google_vertex, :labels)
      assert hint =~ "(JSON)"
      assert %{group: :connection} = option(:openai, :receive_timeout)
      assert %{group: :model, input: :number} = option(:openai, :context_window)
    end
  end

  describe "cast/2" do
    test "turns text into the types of ReqLLM" do
      assert {:ok, options} =
               ProviderOptions.cast(:openai, %{
                 "temperature" => " 0.5 ",
                 "max_tokens" => "100",
                 "reasoning_effort" => "low",
                 "store" => "false",
                 "context_window" => "1000",
                 "input_price" => "1.5"
               })

      assert options.generation[:temperature] == 0.5
      assert options.generation[:max_tokens] == 100
      assert options.generation[:reasoning_effort] == :low
      assert options.provider == [store: false]
      assert Enum.sort(options.model) == [context_window: 1000, input_price: 1.5]
    end

    test "keeps the names that the user chose in a map of text" do
      # Both are atoms of this node, and Vertex AI takes only text
      labels = ~s({"team": "a", "environment": "b"})

      assert {:ok, %{provider: [labels: %{"team" => "a", "environment" => "b"}]}} =
               ProviderOptions.cast(:google_vertex, %{"labels" => labels})
    end

    test "uses the keys of ReqLLM in its own maps" do
      assert {:ok, %{provider: [web_search: %{max_uses: 2}]}} =
               ProviderOptions.cast(:anthropic, %{"web_search" => ~s({"max_uses": 2})})
    end

    test "ignores empty and unknown values" do
      assert {:ok, %{generation: [], provider: [], model: []}} =
               ProviderOptions.cast(:openai, %{"temperature" => " ", "oauth_file" => "/etc/x"})
    end

    test "explains every wrong value" do
      assert {:error, messages} =
               ProviderOptions.cast(:google_vertex, %{
                 "temperature" => "hot",
                 "max_tokens" => "-1",
                 "labels" => "{",
                 "reasoning_effort" => "huge"
               })

      assert length(messages) == 4
      assert "Temperature: must be a number" in messages
      assert "Labels: is not valid JSON" in messages
    end
  end
end
