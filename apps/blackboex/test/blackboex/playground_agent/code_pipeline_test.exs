defmodule Blackboex.PlaygroundAgent.CodePipelineTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.LLM.Usage
  alias Blackboex.PlaygroundAgent.CodePipeline

  setup :create_user_and_org

  defmodule StubClient do
    @canned """
    Here it is:
    ```elixir
    IO.puts("1+1=#{1 + 1}")
    ```
    Summary: simple sum
    """

    def stream_text(_prompt, _opts) do
      {:ok, %{content: @canned, usage: %{input_tokens: 42, output_tokens: 17, total_cost: 0.06}}}
    end
  end

  defmodule EmptyBlockClient do
    def stream_text(_p, _o), do: {:ok, ["only prose"]}
  end

  defmodule AnswerClient do
    def stream_text(_p, _o), do: {:ok, ["Answer: It adds two numbers."]}
  end

  defmodule EditClient do
    def stream_text(_p, _o),
      do: {:ok, ["<<<<<<< SEARCH\ny = 2\n=======\ny = 3\n>>>>>>> REPLACE\nSummary: y is 3."]}
  end

  describe "code that exists" do
    test "a question gets an answer, and the code stays", ctx do
      assert {:ok, result} =
               CodePipeline.run(
                 :edit,
                 "what?",
                 "x = 1",
                 operation_opts(ctx, client: AnswerClient)
               )

      assert result == %{kind: :explain, summary: "It adds two numbers."}
    end

    test "an edit changes only its lines", ctx do
      assert {:ok, %{code: "x = 1\ny = 3\nx + y", summary: "y is 3."}} =
               CodePipeline.run(
                 :edit,
                 "y is 3",
                 "x = 1\ny = 2\nx + y",
                 operation_opts(ctx, client: EditClient)
               )
    end
  end

  describe "run/4" do
    test ":generate returns code + summary, and records the usage", ctx do
      assert {:ok, result} =
               CodePipeline.run(
                 :generate,
                 "add 1+1",
                 nil,
                 operation_opts(ctx, client: StubClient)
               )

      assert result.code =~ "IO.puts"
      assert result.summary == "simple sum"

      usage = Repo.get_by!(Usage, operation: "playground_agent", project_id: ctx.project.id)
      assert usage.cost_micros == 60_000
    end

    test ":edit includes code_before in user prompt", ctx do
      assert {:ok, _result} =
               CodePipeline.run(
                 :edit,
                 "add IO.inspect",
                 "x = 1",
                 operation_opts(ctx, client: StubClient)
               )
    end

    test "returns error when response has no code block", ctx do
      assert {:error, msg} =
               CodePipeline.run(
                 :generate,
                 "do something",
                 nil,
                 operation_opts(ctx, client: EmptyBlockClient)
               )

      assert msg =~ "no block"
    end

    test "returns error when client fails", ctx do
      assert {:error, msg} =
               CodePipeline.run(
                 :generate,
                 "do something",
                 nil,
                 operation_opts(ctx, client: Blackboex.FailingLLMClient)
               )

      assert msg == "The AI provider took too long to answer"
      refute msg =~ ":timeout"
    end
  end

  describe "code that stops when it runs" do
    defmodule BrokenClient do
      def stream_text(prompt, _opts) do
        asked = text(prompt)
        send(self(), {:asked, asked})

        code =
          if asked =~ "It stops when it runs",
            do: ~s|IO.puts("ok")|,
            else: "Map.fetch!(%{a: 1}, :b)"

        {:ok, %{content: "```elixir\n#{code}\n```\nSummary: done", usage: %{}}}
      end

      defp text(prompt) when is_binary(prompt), do: prompt

      defp text(messages),
        do: for(message <- messages, part <- message.content, into: "", do: part.text)
    end

    defmodule StubbornClient do
      def stream_text(_prompt, _opts),
        do: {:ok, ["```elixir\nMap.fetch!(%{a: 1}, :b)\n```\nSummary: done"]}
    end

    test "the model sees the error and corrects it", ctx do
      options = operation_opts(ctx, client: BrokenClient)
      assert {:ok, result} = CodePipeline.run(:generate, "b", nil, options)
      assert result == %{code: ~s|IO.puts("ok")|, summary: "done"}
      assert_received {:asked, _first}
      assert_received {:asked, _second}
      refute_received {:asked, _third}
    end

    test "the person reads that it still stops", ctx do
      options = operation_opts(ctx, client: StubbornClient)

      assert {:ok, %{code: code, summary: summary}} =
               CodePipeline.run(:generate, "b", nil, options)

      assert code =~ "Map.fetch!"
      assert summary =~ "done"
      assert summary =~ "It stops when it runs: key :b not found"
    end
  end

  describe "run/4 with streaming callback" do
    test "invokes token_callback for each streamed token", ctx do
      parent = self()
      callback = fn token -> send(parent, {:token, token}) end

      assert {:ok, _result} =
               CodePipeline.run(
                 :generate,
                 "add 1+1",
                 nil,
                 operation_opts(ctx, client: StubClient, token_callback: callback)
               )

      assert_received {:token, _}
    end
  end

  defp operation_opts(ctx, extra) do
    Keyword.merge(
      [
        project_id: ctx.project.id,
        organization_id: ctx.org.id,
        user_id: ctx.user.id,
        provider: :stub,
        model: "stub:model"
      ],
      extra
    )
  end
end
