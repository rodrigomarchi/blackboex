defmodule BlackboexWeb.AgentsRehearsalTest do
  @moduledoc """
  Each agent, and the AI step of a flow, with a provider that fails as the real ones do: from the
  message of a person to what the person sees.
  """
  # The client of the models is the same for all the processes
  use BlackboexWeb.ConnCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  import Blackboex.FakeProvider
  import Ecto.Query, only: [where: 2]

  alias Blackboex.AgentConversations
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowExecutor
  alias Blackboex.LLM.Usage
  alias Blackboex.Repo

  @moduletag :liveview
  @moduletag :capture_log

  @editors [:page, :playground, :flow, :api]

  # What the provider does, the options of the integration, and what the person reads
  @failures [
    {"a stream that drops", {:cut, "~~~markdown\n```elixir\n~~~json\nhalf"}, %{},
     "ended before the answer did"},
    {"an answer that is too long", {:length, "~~~markdown\nhalf"}, %{},
     "longer than the limit of tokens"},
    {"a slow provider", {:slow, 600, {:text, "late"}}, %{"receive_timeout" => "150"},
     "took too long to answer"},
    {"a stream that says nothing", {:silent, "half", 600}, %{"receive_timeout" => "150"},
     "took too long to answer"},
    {"a request that is refused", {:status, 400}, %{}, "refused the request: HTTP 400"},
    {"a wrong key", {:status, 401}, %{}, "refused the key of the integration"},
    {"too many requests", {:status, 429}, %{}, "too many requests"},
    {"a provider that is down", {:status, 503}, %{}, "provider is not available"}
  ]

  setup [:register_and_log_in_user, :create_org, :create_project]

  defp subject(:page, ctx), do: page_fixture(Map.put(owner(ctx), :content, "# Old"))
  defp subject(:playground, ctx), do: playground_fixture(Map.put(owner(ctx), :code, "1 + 1"))
  defp subject(:flow, ctx), do: flow_fixture(owner(ctx))

  defp subject(:api, ctx) do
    api = api_fixture(owner(ctx))
    default_files_fixture(api, %{})
    api
  end

  defp owner(ctx), do: Map.take(ctx, [:user, :org, :project])

  defp screen(:page, page), do: project_url(page, "/pages/#{page.slug}/edit")

  defp screen(:playground, playground),
    do: project_url(playground, "/playgrounds/#{playground.slug}/edit")

  defp screen(:flow, flow), do: flow_editor(flow)
  defp screen(:api, api), do: api_editor(api, "chat")

  defp open_chat(:flow, view), do: view |> element("button", "Agent") |> render_click()
  defp open_chat(editor, _view) when editor in [:page, :api], do: :ok

  defp open_chat(:playground, view) do
    view
    |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
    |> render_click()
  end

  # Opens the editor, asks, and waits for the end of the run. Returns the screen and the run
  defp ask(editor, ctx, subject, message \\ "Change it") do
    {:ok, view, _html} = live(ctx.conn, screen(editor, subject))
    open_chat(editor, view)
    field = if editor == :api, do: :chat_input, else: :message
    view |> form("form[phx-submit=send_chat]", %{field => message}) |> render_submit()
    assert %{success: 1} = Oban.drain_queue(queue: :agents)
    {view, wait_for_end(editor, subject)}
  end

  defp wait_for_end(editor, subject) do
    conversation = AgentConversations.get_active_conversation(%{type: editor, id: subject.id})

    Enum.find_value(1..250, fn _try ->
      run = conversation.id |> AgentConversations.list_runs() |> List.last()
      if run.completed_at, do: run, else: Process.sleep(20) && nil
    end) || flunk("the run did not end")
  end

  # The run is saved a moment before the screen hears it
  defp wait_for_text(view, text) do
    Enum.find_value(1..100, fn _try ->
      html = render(view)
      if html =~ text, do: html, else: Process.sleep(20) && nil
    end) || flunk("the screen does not say: #{text}")
  end

  for {name, answer, options, message} <- @failures, editor <- @editors do
    @tag editor: editor, answer: answer, options: options, message: message
    test "#{editor}: #{name}", %{editor: editor, message: message} = ctx do
      fake_provider(ctx.project, [ctx.answer], ctx.options)
      subject = subject(editor, ctx)
      {view, run} = ask(editor, ctx, subject)

      assert run.status == :failed
      html = wait_for_text(view, message)
      refute html =~ "the secret detail of the provider"

      # After the page opens again, the reason is still there
      {:ok, view, _html} = live(ctx.conn, screen(editor, subject))
      open_chat(editor, view)
      assert_has(view, "[data-role=chat-notice]", message)

      assert [%Usage{error: error} | _] = Repo.all(where(Usage, project_id: ^ctx.project.id))
      assert error != nil
      assert ArtifactProposals.get_proposal_by_run(ctx.org.id, run.id) == nil
    end
  end

  describe "content that is long and has fences" do
    @long "# Title\n\n```elixir\n1 + 1\n```\n\n" <>
            String.duplicate("A line of the page.\n", 4_000) <> "\n~~~\ncode\n~~~\n\nThe end."

    test "goes to the model and comes back whole", ctx do
      page = page_fixture(Map.put(owner(ctx), :content, @long))
      new = String.replace(@long, "# Title", "# New title")
      fake_provider(ctx.project, [{:text, "~~~~markdown\n#{new}\n~~~~\nSummary: New title."}])

      {view, run} = ask(:page, ctx, page)
      assert run.status == :completed
      wait_for_text(view, "New title.")
      assert [body] = requests()
      assert List.last(body["messages"])["content"] =~ @long

      proposal = ArtifactProposals.get_proposal_by_run(ctx.org.id, run.id)
      assert proposal.payload["content"] == new
    end
  end

  test "the code of an API that compiles is not lost when the provider stops", ctx do
    examples = ~s({"examples": [{"name": "three", "input": {}, "expected": {"answer": 3}}]})
    code = "<<<< /src/handler.ex\n```elixir\ndef handle(_params), do: %{answer: 2}\n```"
    fake_provider(ctx.project, [{:text, examples}, {:text, code}, {:status, 401}])

    {view, run} = ask(:api, ctx, subject(:api, ctx))
    assert run.status == :partial
    assert run.cost_micros == 4000

    html = wait_for_text(view, "needs your review")
    assert html =~ "refused the key of the integration"

    proposal = ArtifactProposals.get_proposal_by_run(ctx.org.id, run.id)

    assert [%{"path" => "/src/handler.ex", "content" => content}, %{"path" => "/test/" <> _}] =
             proposal.payload["files"]

    assert content =~ "answer: 2"
  end

  describe "the AI step of a flow" do
    for {name, answer, options, message} <- @failures, name != "a stream that says nothing" do
      @tag answer: answer, options: options, message: message
      test name, ctx do
        fake_provider(ctx.project, [ctx.answer], ctx.options)
        step = {"ai", %{"instructions" => "Answer the customer"}}
        flow = flow_fixture(Map.put(owner(ctx), :definition, linear_definition([step])))

        assert {:error, %{error: error}} = FlowExecutor.execute_sync(flow, %{})
        # Without streaming a connection that drops brings nothing, as a provider that is down
        if elem(ctx.answer, 0) != :cut, do: assert(error =~ ctx.message)
        refute error =~ "the secret detail of the provider"
        refute error =~ "%"
      end
    end
  end
end
