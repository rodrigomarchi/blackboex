defmodule Blackboex.Docs.DocGeneratorTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit
  @moduletag :capture_log

  import Mox

  alias Blackboex.Docs.DocGenerator
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Usage

  setup [:create_user_and_org, :api]

  @docs "# Calculator API\n\n```json\n{\"number\": 42}\n```\n\nThe end."

  defp answers(answer) do
    expect(ClientMock, :stream_text, fn prompt, _opts ->
      send(self(), {:prompt, prompt})

      with text when is_binary(text) <- answer,
           do:
             {:ok,
              %{content: text, usage: %{input_tokens: 1, output_tokens: 2, total_cost: 0.08}}}
    end)
  end

  test "writes the docs from the code, and records what they cost", ctx do
    answers(@docs)
    assert {:ok, @docs} = DocGenerator.generate(ctx.api, source_code: "def handle(p), do: p")
    assert_received {:prompt, prompt}
    assert prompt =~ "def handle(p), do: p"
    assert prompt =~ "Calculator"

    usage = Repo.get_by!(Usage, operation: "doc_generator", project_id: ctx.api.project_id)
    assert usage.cost_micros == 80_000
  end

  test "the address of the provider goes to the call, and not to the docs", ctx do
    expect(ClientMock, :stream_text, fn prompt, opts ->
      assert opts[:base_url] == "http://my-model.local"
      refute prompt =~ "my-model"
      {:ok, %{content: @docs, usage: %{input_tokens: 1, output_tokens: 1}}}
    end)

    assert {:ok, @docs} = DocGenerator.generate(ctx.api, base_url: "http://my-model.local")
  end

  test "the opening says what the API is for" do
    docs = "# Freight\n\nCalculates the price.\nAlso the days.\n\n## What it receives\n"
    assert DocGenerator.opening(docs) == "Calculates the price. Also the days."

    for none <- [nil, "No title", "# Only a title", "# Title\n\n## Rules"],
        do: refute(DocGenerator.opening(none))
  end

  test "works without the code", ctx do
    answers(@docs)
    assert {:ok, @docs} = DocGenerator.generate(ctx.api)
  end

  test "takes the docs out of a block, with the blocks that they have", ctx do
    for fence <- ["```", "~~~~"] do
      answers("#{fence}markdown\n#{@docs}\n#{fence}")
      assert {:ok, @docs} = DocGenerator.generate(ctx.api)
    end
  end

  test "says why there are no docs", ctx do
    answers({:error, :timeout})

    assert {:error, "The AI provider took too long to answer"} = DocGenerator.generate(ctx.api)
  end

  test "sends the text while the model writes it", ctx do
    expect(ClientMock, :stream_text, fn _prompt, _opts ->
      {:ok, stream_response_fixture(@docs, %{input_tokens: 1, output_tokens: 1})}
    end)

    callback = &send(self(), {:token, &1})
    assert {:ok, @docs} = DocGenerator.generate(ctx.api, token_callback: callback)
    assert_received {:token, _text}
  end

  defp api(ctx), do: %{api: test_api(ctx)}

  defp test_api(ctx, attrs \\ %{}) do
    api_fixture(
      Map.merge(
        %{
          user: ctx.user,
          org: ctx.org,
          name: "Calculator",
          description: "A calculator API",
          template_type: "computation",
          method: "POST",
          status: "published",
          visibility: "public",
          requires_auth: true,
          param_schema: %{"number" => "integer"},
          example_request: %{"number" => 42},
          example_response: %{"result" => 84}
        },
        Map.new(attrs)
      )
    )
  end
end
