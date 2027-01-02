defmodule Blackboex.LLM.FailuresTest do
  # The client and the circuit breaker are the same for all the processes
  use Blackboex.DataCase, async: false

  import Blackboex.FakeProvider

  alias Blackboex.LLM
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.LLM.Usage

  @moduletag :integration
  @moduletag :capture_log

  @schema [title: [type: :string, required: true]]
  @kinds [:stream, :object]

  setup :create_user_and_org

  defp options(ctx),
    do: [operation: "test", project_id: ctx.project.id, organization_id: ctx.org.id]

  defp ask(kind, ctx, options \\ []) do
    test = self()
    options = options(ctx) ++ options

    case kind do
      :object ->
        LLM.generate_object([ReqLLM.Context.user("hi")], @schema, options)

      :stream ->
        LLM.stream_text("hi", [token_callback: &send(test, {:token, &1})] ++ options)
    end
  end

  defp usages(ctx), do: Repo.all(from u in Usage, where: u.project_id == ^ctx.project.id)

  defp circuit(ctx, integration) do
    # The records of the circuit are casts
    :sys.get_state(CircuitBreaker)
    CircuitBreaker.get_state({ctx.project.id, integration.id})
  end

  describe "the meaning of texts:" do
    defp embed(ctx, integration, texts) do
      LLM.embed(texts, [integration_id: integration.id, model: "words"] ++ options(ctx))
    end

    test "an answer", ctx do
      integration = fake_provider(ctx.project, [{:vectors, [[0.6, 0.8], [1.0, 0.0]]}])

      assert {:ok, %{vectors: [[0.6, 0.8], [1.0, _]]}} = embed(ctx, integration, ["one", "two"])
      assert [%{"input" => ["one", "two"], "model" => "words"}] = requests()
      assert [%{error: nil, input_tokens: 1000}] = usages(ctx)
    end

    test "only we try again", ctx do
      integration = fake_provider(ctx.project, [{:status, 503}, {:vectors, [[1.0]]}])
      assert {:ok, %{vectors: [[1.0]]}} = embed(ctx, integration, ["one"])
      assert length(requests()) == 2
    end

    test "a wrong key is never tried again", ctx do
      integration = fake_provider(ctx.project, [{:status, 401}])
      assert {:error, :invalid_api_key} = embed(ctx, integration, ["one"])
      assert length(requests()) == 1
    end
  end

  for kind <- @kinds do
    describe "#{kind}:" do
      @describetag kind: kind

      test "an answer", %{kind: kind} = ctx do
        answer = if kind == :object, do: {:object, %{title: "ok"}}, else: {:text, "ok"}
        fake_provider(ctx.project, [answer])

        assert {:ok, %{cost_micros: 2000} = result} = ask(kind, ctx)
        if kind == :object, do: assert(result.object == %{"title" => "ok"})
        if kind != :object, do: assert(result.content == "ok")
        assert [%{error: nil, cost_micros: 2000, input_tokens: 1000}] = usages(ctx)
      end

      test "a wrong key is never tried again", %{kind: kind} = ctx do
        integration = fake_provider(ctx.project, [{:status, 401}])
        for _ <- 1..6, do: assert({:error, :invalid_api_key} = ask(kind, ctx))
        assert length(requests()) == 6
        assert circuit(ctx, integration) == :closed
        assert Enum.all?(usages(ctx), &(&1.error == "invalid_api_key"))
      end

      test "a refused request does not stop the integration", %{kind: kind} = ctx do
        integration = fake_provider(ctx.project, [{:status, 400}])
        for _ <- 1..6, do: assert({:error, {:provider_refused, 400, _detail}} = ask(kind, ctx))
        assert length(requests()) == 6
        assert circuit(ctx, integration) == :closed
      end

      test "a provider that is busy is asked again", %{kind: kind} = ctx do
        answer = if kind == :object, do: {:object, %{title: "ok"}}, else: {:text, "ok"}
        fake_provider(ctx.project, [{:status, 429}, {:status, 503}, {:status, 529}, answer])
        assert {:ok, _result} = ask(kind, ctx)
        assert length(requests()) == 4
      end

      test "the integration says how many times", %{kind: kind} = ctx do
        fake_provider(ctx.project, [{:status, 429}], %{"max_retries" => "2"})
        assert {:error, :rate_limited} = ask(kind, ctx)
        assert length(requests()) == 3
        fake_provider(ctx.project, [{:status, 500}], %{"max_retries" => "0"})
        assert {:error, :provider_unavailable} = ask(kind, ctx)
        assert length(requests()) == 1
      end

      test "a provider that asks for a long time is not waited", %{kind: kind} = ctx do
        fake_provider(ctx.project, [{:status, 429, [{"retry-after", "3600"}]}])
        assert {:error, :rate_limited} = ask(kind, ctx)
        assert length(requests()) == 1
      end

      test "a slow answer is not asked again", %{kind: kind} = ctx do
        options = %{"receive_timeout" => "150"}
        fake_provider(ctx.project, [{:slow, 1_000, {:text, "late"}}], options)
        assert {:error, :timeout} = ask(kind, ctx)
        Process.sleep(200)
        assert length(requests()) == 1
        assert [%{error: "timeout", cost_micros: 0}] = usages(ctx)
      end

      test "failures of the provider stop the integration", %{kind: kind} = ctx do
        integration = fake_provider(ctx.project, [{:status, 503}], %{"max_retries" => "0"})
        for _ <- 1..5, do: ask(kind, ctx)
        assert circuit(ctx, integration) == :open
        assert {:error, :llm_circuit_open} = ask(kind, ctx)
        assert length(requests()) == 5
      end

      test "an answer without its end is an error, with its cost", %{kind: kind} = ctx do
        fake_provider(ctx.project, [{:length, ~s({"title": "half an ans)}])
        assert {:error, :answer_too_long} = ask(kind, ctx)
        assert length(requests()) == 1
        assert [%{error: "answer_too_long", cost_micros: 2000}] = usages(ctx)
      end
    end
  end

  test "a stream that drops is not a whole answer, and does not start again", ctx do
    fake_provider(ctx.project, [{:cut, "half an ans"}])
    assert {:error, :answer_incomplete} = ask(:stream, ctx)
    assert_received {:token, "half an ans"}
    assert length(requests()) == 1
    assert [%{error: "answer_incomplete"}] = usages(ctx)
  end

  # Nobody sees the text of a step of a flow before it ends, and the provider charges it again
  test "a connection that drops in the middle is never tried again", ctx do
    fake_provider(ctx.project, [{:drop, "half an ans"}])
    assert {:error, :answer_incomplete} = LLM.stream_text("hi", options(ctx))
    assert length(requests()) == 1
    assert [%{error: "answer_incomplete"}] = usages(ctx)
  end

  test "a stream that says nothing ends once", ctx do
    fake_provider(ctx.project, [{:silent, "half", 1_000}], %{"receive_timeout" => "150"})
    assert {:error, :timeout} = ask(:stream, ctx)
    Process.sleep(200)
    assert length(requests()) == 1
  end

  test "nobody waits less than three minutes without asking for it", ctx do
    test = self()

    client = fn _model, _messages, _schema, options ->
      send(test, {:options, options})
      {:ok, %{object: %{}, usage: %{}}}
    end

    fake_provider(ctx.project, [{:text, "ok"}])
    ask(:object, ctx, object_client: client)
    assert_received {:options, options}
    assert options[:receive_timeout] >= 180_000
    assert options[:max_retries] == 0
  end

  test "a call that a crash stops stays recorded", ctx do
    fake_provider(ctx.project, [{:slow, 2_000, {:text, "late"}}])
    {pid, ref} = spawn_monitor(fn -> ask(:stream, ctx) end)
    assert_receive {:provider_request, _body}, 1_000
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, _, _, _}
    assert [%{error: "interrupted", operation: "test"}] = usages(ctx)
  end

  test "the caller hears the usage of each call, also of one that fails", ctx do
    test = self()
    fake_provider(ctx.project, [{:length, "half"}, {:text, "ok"}])
    options = [on_usage: &send(test, {:usage, &1})]
    ask(:stream, ctx, options)
    ask(:stream, ctx, options)
    for _ <- 1..2, do: assert_received({:usage, %{cost_micros: 2000, output_tokens: 500}})
  end

  test "knows when the AI did not answer, and what asked it is not wrong" do
    limit = SpendingLimitError.exception(scope: :project, limit: 500_000)

    for reason <- [
          limit,
          {:provider_refused, 400, "secret"},
          :timeout,
          :invalid_api_key,
          :no_credit,
          :llm_circuit_open
        ],
        do: assert(LLM.no_answer?(LLM.error_message(reason)))

    for error <- [LLM.error_message(:request_too_long), "no function clause", nil],
        do: refute(LLM.no_answer?(error))
  end

  test "the message of a failure is for people" do
    for reason <- [
          :invalid_api_key,
          :missing_api_key,
          :not_configured,
          :rate_limited,
          :timeout,
          :provider_unavailable,
          :answer_too_long,
          :answer_incomplete,
          :answer_filtered,
          :request_too_long,
          :llm_circuit_open,
          {:provider_refused, 404, "secret"},
          {:weird, %{password: "secret"}}
        ] do
      message = LLM.error_message(reason)
      assert message =~ ~r/^[A-Z].*[a-z0-9]$/
      refute message =~ "secret"
    end
  end
end
