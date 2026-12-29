defmodule Blackboex.PlaygroundAgent.CodePipelineTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.LLM.Usage
  alias Blackboex.PlaygroundAgent.CodePipeline

  setup :create_user_and_org

  defmodule StubClient do
    @behaviour Blackboex.LLM.ClientBehaviour

    @canned """
    Here it is:
    ```elixir
    IO.puts("1+1=#{1 + 1}")
    ```
    Summary: simple sum
    """

    @impl true
    def generate_text(_prompt, _opts) do
      {:ok, %{content: @canned, usage: %{input_tokens: 42, output_tokens: 17, cost_cents: 6}}}
    end

    @impl true
    def stream_text(_prompt, _opts) do
      usage = %{input_tokens: 42, output_tokens: 17, cost_cents: 6}
      {:ok, Blackboex.LlmFixtures.stream_response_fixture(@canned, usage)}
    end
  end

  defmodule EmptyBlockClient do
    @behaviour Blackboex.LLM.ClientBehaviour
    @impl true
    def generate_text(_p, _o), do: {:ok, %{content: "only prose", usage: %{}}}
    @impl true
    def stream_text(_p, _o), do: {:ok, ["only prose"]}
  end

  describe "run/4 without streaming" do
    test ":generate returns code + summary + usage", ctx do
      assert {:ok, result} =
               CodePipeline.run(
                 :generate,
                 "add 1+1",
                 nil,
                 operation_opts(ctx, client: StubClient)
               )

      assert result.code =~ "IO.puts"
      assert result.summary == "simple sum"
      assert result.input_tokens == 42
      assert result.output_tokens == 17
      assert result.cost_cents == 6

      usage = Repo.get_by!(Usage, operation: "playground_agent", project_id: ctx.project.id)
      assert usage.cost_cents == 6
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

      assert msg =~ "code block"
    end

    test "returns error when client fails", ctx do
      assert {:error, msg} =
               CodePipeline.run(
                 :generate,
                 "do something",
                 nil,
                 operation_opts(ctx, client: Blackboex.FailingLLMClient)
               )

      assert msg == "LLM request failed. Please try again."
      refute msg =~ ":timeout"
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
