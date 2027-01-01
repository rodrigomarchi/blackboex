defmodule Blackboex.PageAgent.ContentPipelineTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit

  alias Blackboex.LLM.Usage
  alias Blackboex.PageAgent.ContentPipeline

  setup :create_user_and_org

  defp start_recording_client do
    case Process.whereis(__MODULE__.RecordingClient) do
      nil -> __MODULE__.RecordingClient.start()
      pid -> {:ok, pid}
    end
  end

  defmodule StubClient do
    @canned """
    Here it is:
    ~~~markdown
    # Title

    Test paragraph.
    ~~~
    Summary: wrote intro.
    """

    def stream_text(_prompt, _opts) do
      {:ok, %{content: @canned, usage: %{input_tokens: 42, output_tokens: 17, total_cost: 0.09}}}
    end
  end

  defmodule RecordingClient do
    def start, do: Agent.start_link(fn -> %{} end, name: __MODULE__)
    def last_prompt, do: Agent.get(__MODULE__, & &1)

    def stream_text(prompt, opts) do
      Agent.update(__MODULE__, fn _ -> %{prompt: prompt, opts: opts} end)
      {:ok, Stream.map(["~~~markdown\nx\n~~~"], & &1)}
    end
  end

  defmodule EmptyBlockClient do
    def stream_text(_p, _o), do: {:ok, ["only prose, no block"]}
  end

  describe "run/4" do
    test ":generate returns content + summary, and records the usage", ctx do
      assert {:ok, result} =
               ContentPipeline.run(
                 :generate,
                 "write intro",
                 nil,
                 operation_opts(ctx, client: __MODULE__.StubClient)
               )

      assert result.content =~ "# Title"
      assert result.summary == "wrote intro."

      usage = Repo.get_by!(Usage, operation: "page_agent", project_id: ctx.project.id)
      assert usage.cost_micros == 90_000
    end

    test ":edit forwards content_before to the prompt", ctx do
      start_recording_client()

      assert {:ok, _} =
               ContentPipeline.run(
                 :edit,
                 "change",
                 "old content",
                 operation_opts(ctx, client: __MODULE__.RecordingClient)
               )

      %{prompt: prompt} = RecordingClient.last_prompt()
      assert prompt =~ "old content"
      assert prompt =~ "change"
    end

    test "returns error when response has no content block", ctx do
      assert {:error, msg} =
               ContentPipeline.run(
                 :generate,
                 "x",
                 nil,
                 operation_opts(ctx, client: __MODULE__.EmptyBlockClient)
               )

      assert msg =~ "block"
    end

    test "returns error when client fails", ctx do
      assert {:error, msg} =
               ContentPipeline.run(
                 :generate,
                 "x",
                 nil,
                 operation_opts(ctx, client: Blackboex.FailingLLMClient)
               )

      assert msg == "The AI provider took too long to answer"
      refute msg =~ ":timeout"
    end

    test "a page that is too long is refused, and never cut", ctx do
      assert {:error, "This is too long for the AI" <> _} =
               ContentPipeline.run(
                 :edit,
                 "x",
                 String.duplicate("a", 200_001),
                 operation_opts(ctx, client: __MODULE__.StubClient)
               )
    end
  end

  describe "run/4 with streaming" do
    test "invokes token_callback for each streamed token", ctx do
      parent = self()
      callback = fn token -> send(parent, {:tok, token}) end

      assert {:ok, _} =
               ContentPipeline.run(
                 :generate,
                 "x",
                 nil,
                 operation_opts(ctx, client: __MODULE__.StubClient, token_callback: callback)
               )

      assert_received {:tok, _}
    end

    test "returns success with streamed content assembled", ctx do
      callback = fn _ -> :ok end

      assert {:ok, result} =
               ContentPipeline.run(
                 :generate,
                 "x",
                 nil,
                 operation_opts(ctx, client: __MODULE__.StubClient, token_callback: callback)
               )

      assert result.content =~ "Title"
    end
  end

  describe "history" do
    test "forwards history option to the prompt", ctx do
      start_recording_client()
      history = [%{role: "user", content: "old question"}]

      assert {:ok, _} =
               ContentPipeline.run(
                 :generate,
                 "new",
                 nil,
                 operation_opts(ctx, client: __MODULE__.RecordingClient, history: history)
               )

      %{prompt: prompt} = RecordingClient.last_prompt()
      assert prompt =~ "old question"
      assert prompt =~ "new"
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
