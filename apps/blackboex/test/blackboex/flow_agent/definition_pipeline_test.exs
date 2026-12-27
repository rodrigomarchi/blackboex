defmodule Blackboex.FlowAgent.DefinitionPipelineTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.FlowAgent.DefinitionPipeline
  alias Blackboex.LLM.Usage
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle

  setup :set_mox_from_context
  setup :create_user_and_org

  @minimal_flow %{
    "version" => "1.0",
    "nodes" => [
      %{
        "id" => "n1",
        "type" => "start",
        "position" => %{"x" => 50, "y" => 250},
        "data" => %{}
      },
      %{
        "id" => "n2",
        "type" => "end",
        "position" => %{"x" => 250, "y" => 250},
        "data" => %{}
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

  defp fenced(flow), do: "~~~json\n#{Jason.encode!(flow)}\n~~~\n\nSummary: ready."

  defp stub_llm_generate(content, usage \\ %{input_tokens: 10, output_tokens: 20, cost_cents: 4}) do
    stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
      {:ok, stream_response(content, usage)}
    end)

    stub(Blackboex.LLM.ClientMock, :generate_text, fn _prompt, _opts ->
      {:ok, %{content: content, usage: usage}}
    end)
  end

  defp stream_response(content, usage) do
    {:ok, metadata_handle} =
      MetadataHandle.start_link(fn ->
        %{usage: usage}
      end)

    %StreamResponse{
      stream: [StreamChunk.text(content)],
      metadata_handle: metadata_handle,
      cancel: fn -> :ok end,
      model: nil,
      context: nil
    }
  end

  describe "run/4 happy path — edit mode" do
    test "returns {:ok, %{kind: :edit, definition, summary}} when LLM yields valid JSON", ctx do
      stub_llm_generate(fenced(@minimal_flow))

      token_cb = fn _ -> :ok end

      assert {:ok, result} =
               DefinitionPipeline.run(
                 :generate,
                 "create a hello world flow",
                 nil,
                 operation_opts(ctx,
                   token_callback: token_cb,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )

      assert result.kind == :edit
      assert result.definition == @minimal_flow
      assert result.summary == "ready."
      assert result.input_tokens == 10
      assert result.output_tokens == 20
      assert result.cost_cents == 4

      usage = Repo.get_by!(Usage, operation: "flow_agent", project_id: ctx.project.id)
      assert usage.cost_cents == 4
    end
  end

  describe "run/4 happy path — explain mode" do
    test "returns {:ok, %{kind: :explain, answer}} when LLM answers a question", ctx do
      stub_llm_generate("Answer: This flow receives an event and validates it.")

      assert {:ok, result} =
               DefinitionPipeline.run(
                 :edit,
                 "explain how this flow works",
                 %{"version" => "1.0", "nodes" => [], "edges" => []},
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )

      assert result.kind == :explain
      assert result.answer == "This flow receives an event and validates it."
    end

    test "accepts prose without Answer: prefix as a fallback", ctx do
      stub_llm_generate("The flow validates the received event and returns the status.")

      assert {:ok, %{kind: :explain, answer: answer}} =
               DefinitionPipeline.run(
                 :edit,
                 "explain the flow",
                 %{"version" => "1.0", "nodes" => [], "edges" => []},
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )

      assert answer =~ "validates the received event"
    end
  end

  describe "run/4 error paths" do
    test "LLM returns empty content → {:error, :no_content}", ctx do
      stub_llm_generate("   \n   ")

      assert {:error, :no_content} =
               DefinitionPipeline.run(
                 :generate,
                 "hi",
                 nil,
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )
    end

    test "LLM returns invalid JSON → {:error, {:invalid_json, _}}", ctx do
      stub_llm_generate("~~~json\n{not valid\n~~~")

      assert {:error, {:invalid_json, _}} =
               DefinitionPipeline.run(
                 :generate,
                 "hi",
                 nil,
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )
    end

    test "LLM returns JSON that fails BlackboexFlow.validate → {:error, {:invalid_flow, _}}",
         ctx do
      bad = %{"version" => "9.99", "nodes" => [], "edges" => []}
      stub_llm_generate(fenced(bad))

      assert {:error, {:invalid_flow, _reason}} =
               DefinitionPipeline.run(
                 :generate,
                 "oi",
                 nil,
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )
    end

    test "LLM failure propagates as {:error, reason}", ctx do
      stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        {:error, :timeout}
      end)

      stub(Blackboex.LLM.ClientMock, :generate_text, fn _prompt, _opts ->
        {:error, :timeout}
      end)

      assert {:error, _reason} =
               DefinitionPipeline.run(
                 :generate,
                 "oi",
                 nil,
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )
    end
  end

  describe "run/4 auto-layout integration" do
    test "applies AutoLayout when LLM omits positions, then validates", ctx do
      missing_positions = %{
        "version" => "1.0",
        "nodes" => [
          %{"id" => "n1", "type" => "start", "data" => %{}},
          %{"id" => "n2", "type" => "end", "data" => %{}}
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

      stub_llm_generate(fenced(missing_positions))

      assert {:ok, result} =
               DefinitionPipeline.run(
                 :generate,
                 "oi",
                 nil,
                 operation_opts(ctx,
                   client: Blackboex.LLM.ClientMock,
                   provider: :mock,
                   model: "mock:model"
                 )
               )

      for node <- result.definition["nodes"] do
        assert %{"x" => _, "y" => _} = node["position"]
      end
    end
  end

  defp operation_opts(ctx, extra) do
    Keyword.merge(
      [
        project_id: ctx.project.id,
        organization_id: ctx.org.id,
        user_id: ctx.user.id
      ],
      extra
    )
  end
end
