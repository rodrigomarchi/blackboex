defmodule Blackboex.FlowAgent.DefinitionPipelineTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.FlowAgent.DefinitionPipeline
  alias Blackboex.LLM.Usage

  setup :set_mox_from_context
  setup :create_user_and_org

  defp fenced(flow), do: "~~~json\n#{Jason.encode!(flow)}\n~~~\n\nSummary: ready."

  defp stub_llm_generate(
         content,
         usage \\ %{input_tokens: 10, output_tokens: 20, total_cost: 0.04}
       ) do
    stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
      {:ok, stream_response_fixture(content, usage)}
    end)
  end

  describe "run/4 happy path — edit mode" do
    test "returns {:ok, %{kind: :edit, definition, summary}} when LLM yields valid JSON", ctx do
      stub_llm_generate(fenced(linear_definition()))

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
      assert result.definition == linear_definition()
      assert result.summary == "ready."
      usage = Repo.get_by!(Usage, operation: "flow_agent", project_id: ctx.project.id)
      assert usage.cost_micros == 40_000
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
    test "an answer that is never good says why", ctx do
      bad = %{"version" => "9.99", "nodes" => [], "edges" => []}

      for {answer, problem} <- [
            {"   \n   ", "The answer is empty"},
            {"~~~json\n{not valid\n~~~", "The JSON of the flow is not valid"},
            {fenced(bad), "unsupported version: 9.99"}
          ] do
        stub_llm_generate(answer)
        assert {:error, reason} = generate(ctx)
        assert reason =~ problem
      end
    end

    test "the model corrects a flow that cannot run", ctx do
      code = &linear_definition([{"elixir_code", %{"code" => &1}}])

      for answer <- ["File.read(1)", "{1, state}"] do
        expect(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
          {:ok, %{content: fenced(code.(answer)), usage: %{}}}
        end)
      end

      assert {:ok, result} = generate(ctx)
      assert result.definition == code.("{1, state}")
      refute result.summary =~ "cannot run"
    end

    test "a flow that still cannot run comes with the reason", ctx do
      stub_llm_generate(fenced(linear_definition([{"elixir_code", %{"code" => "File.read(1)"}}])))
      assert {:ok, %{kind: :edit, summary: summary}} = generate(ctx)
      assert summary =~ "It cannot run yet: n2.code"
    end

    defp generate(ctx) do
      options =
        operation_opts(ctx,
          client: Blackboex.LLM.ClientMock,
          provider: :mock,
          model: "mock:model"
        )

      DefinitionPipeline.run(:generate, "hi", nil, options)
    end

    test "LLM failure propagates as {:error, reason}", ctx do
      stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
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

  describe "run/4 with the flow, to run examples of the request" do
    setup :create_flow

    defp doubles(code), do: linear_definition([{"elixir_code", %{"code" => code}}])

    defp examples(expected) do
      Jason.encode!(%{
        assumptions: ["No taxes"],
        examples: [%{name: "two", input: %{"n" => 2}, expected: expected}]
      })
    end

    defp answers(answers) do
      for answer <- answers do
        expect(Blackboex.LLM.ClientMock, :stream_text, fn prompt, _opts ->
          send(self(), {:asked, text(prompt)})
          {:ok, %{content: answer, usage: %{}}}
        end)
      end
    end

    defp text(prompt) when is_binary(prompt), do: prompt

    defp text(messages),
      do: for(message <- messages, part <- message.content, into: "", do: part.text)

    defp build(ctx) do
      options =
        operation_opts(ctx,
          client: Blackboex.LLM.ClientMock,
          provider: :mock,
          model: "mock:model",
          flow: ctx.flow
        )

      DefinitionPipeline.run(:generate, "double it", nil, options)
    end

    @right ~S|{%{"total" => input["n"] * 2}, state}|
    @wrong ~S|{%{"total" => input["n"] * 3}, state}|

    test "a flow that passes says so, with what the request did not say", ctx do
      answers([fenced(doubles(@right)), examples(%{"total" => 4})])

      assert {:ok, result} = build(ctx)
      assert result.summary =~ "ready."
      assert result.summary =~ "1 example"
      assert result.summary =~ "- No taxes"
      refute result[:partial]
      assert [%{"name" => "two", "input" => %{"n" => 2}, "checks" => [_total]}] = result.examples

      # Who writes the examples never sees how the flow works
      assert_received {:asked, _build}
      assert_received {:asked, prompt}
      assert prompt =~ "double it"
      refute prompt =~ "* 2"
    end

    test "the model sees what came, and corrects the flow", ctx do
      answers([
        fenced(doubles(@wrong)),
        examples(%{"total" => 4}),
        fenced(doubles(@right))
      ])

      assert {:ok, result} = build(ctx)
      assert result.definition == doubles(@right)
      assert result.summary =~ "1 example"

      assert_received {:asked, _build}
      assert_received {:asked, _examples}
      assert_received {:asked, prompt}
      assert prompt =~ "total"
      assert prompt =~ "6"
    end

    test "the model can keep the flow, and the person reads why", ctx do
      answers([
        fenced(doubles(@wrong)),
        examples(%{"total" => 4}),
        "Answer: The flow triples, as you asked."
      ])

      assert {:ok, result} = build(ctx)
      assert result.definition == doubles(@wrong)
      assert result.summary =~ "The flow triples, as you asked."
      refute result.summary =~ "No taxes"
    end

    test "stops when a correction does not help, and the person sees the difference", ctx do
      answers([
        fenced(doubles(@wrong)),
        examples(%{"total" => 4}),
        fenced(doubles(~S|{%{"total" => 0}, state}|))
      ])

      assert {:ok, result} = build(ctx)
      assert result.definition == doubles(@wrong)
      assert result.partial
      assert result.examples == []
      assert result.summary =~ "two"
      assert result.summary =~ ~s({"total":6})
    end

    test "without examples the flow is still a proposal, and says that nobody checked it", ctx do
      answers([fenced(doubles(@right)), "no", "no", "no"])
      assert {:ok, result} = build(ctx)
      assert result.definition == doubles(@right)
      assert result.summary =~ "did not run"
    end

    test "a question and a flow that cannot run cost no more calls", ctx do
      answers(["Answer: It doubles."])
      assert {:ok, %{kind: :explain}} = build(ctx)

      answers(List.duplicate(fenced(doubles("File.read(1)")), 3))
      assert {:ok, %{summary: summary}} = build(ctx)
      assert summary =~ "It cannot run yet"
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
