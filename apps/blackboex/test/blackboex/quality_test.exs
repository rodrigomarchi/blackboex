defmodule Blackboex.QualityTest do
  # The client of objects is the same for all the processes
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  import Mox

  @moduletag :integration

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.LLM.ClientMock
  alias Blackboex.Quality
  alias Blackboex.Workers.QualityWorker

  setup [:create_user_and_org, :create_flow]

  defp check(kind, value, field \\ nil), do: %{kind: kind, value: value, field: field}

  defp run(flow, version) do
    {:ok, run} = Quality.start_run(flow, version, flow.user_id)

    for job <- [worker: QualityWorker] |> all_enqueued() |> Enum.sort_by(& &1.id),
        do: assert(:ok = perform_job(QualityWorker, job.args))

    Quality.load_results(run)
  end

  defp try_checks(flow, code, checks) do
    flow = set_definition!(flow, linear_definition([{"elixir_code", %{"code" => code}}]))
    quality_case_fixture(%{flow: flow, checks: checks})
    [version | _older] = Flows.list_versions(flow)
    %{results: [result]} = run = run(flow, version.number)
    {run, result}
  end

  test "checks an answer by rules", %{flow: flow} do
    checks = [
      check("has", "PAID"),
      check("has_not", "refund"),
      check("equals", "12.5", "order.total"),
      check("equals", "paid", "status"),
      check("at_least", "10", "order.total"),
      check("at_most", "10", "order.total"),
      check("equals", "b", "tags.1"),
      check("has", "x", "missing.field"),
      check("ran", "n2"),
      check("not_ran", "n9")
    ]

    code = ~s|%{"status" => "Paid ", "order" => %{"total" => 12.5}, "tags" => ["a", "b"]}|
    {run, result} = try_checks(flow, code, checks)

    assert [true, true, true, false, true, false, true, false, true, true] =
             Enum.map(result.checks, & &1.passed)

    assert Enum.at(result.checks, 7).reason == "The answer has no missing.field"
    assert %{status: :failed, output: %{"status" => "Paid "}, error: nil} = result
    assert %{status: :completed, total: 1, passed: 0, finished_at: %DateTime{}} = run
  end

  test "an AI judges what a rule cannot, in one question", %{flow: flow} do
    stub_objects(fn _model, messages, schema, _options ->
      [_system, %{content: [%{text: text}]}] = messages
      # Claude refuses a schema with an open object inside
      assert schema["additionalProperties"] == false
      assert schema["properties"]["verdicts"]["items"]["additionalProperties"] == false
      assert text =~ "1. It is polite"
      assert text =~ "2. In the field name: It is a person"

      {:ok,
       %{
         object: %{
           "verdicts" => [
             %{"passed" => true, "reason" => "It says please"},
             %{"passed" => false, "reason" => "It is a company"}
           ]
         },
         usage: %{}
       }}
    end)

    checks = [
      check("ai", "It is polite"),
      check("has", "acme"),
      check("ai", "It is a person", "name")
    ]

    {_run, result} = try_checks(flow, ~s|%{"name" => "Acme"}|, checks)

    assert [{true, "It says please"}, {true, _}, {false, "It is a company"}] =
             Enum.map(result.checks, &{&1.passed, &1.reason})
  end

  test "an error of the AI that judges is not a bad answer", %{flow: flow} do
    stub_objects(fn _model, _messages, _schema, _options -> {:error, :timeout} end)

    {_run, result} = try_checks(flow, ~s|"hi"|, [check("ai", "It is polite")])
    assert %{status: :error, output: "hi", error: "The AI provider took too long" <> _} = result
  end

  for verdicts <- [nil, ["yes"], [%{"reason" => "It is"}], [%{"passed" => "yes"}]] do
    test "#{inspect(verdicts)} of the AI is an error, and not a bad answer", %{flow: flow} do
      verdicts = unquote(Macro.escape(verdicts))

      stub_objects(fn _model, _messages, _schema, _options ->
        {:ok, %{object: %{"verdicts" => verdicts}, usage: %{}}}
      end)

      {_run, result} = try_checks(flow, ~s|"hi"|, [check("ai", "It is polite")])
      assert %{status: :error, error: "The AI did not check everything" <> _} = result
    end
  end

  test "calls nothing outside, and uses the answers of the case", %{flow: flow} do
    Req.Test.stub(Blackboex.FlowHttpStub, fn _conn -> raise "a test called the outside" end)

    steps = [
      {"http_request", %{"url" => "http://api.test/price", "method" => "GET"}},
      {"approval", %{"title" => "Pay?"}},
      {"elixir_code",
       %{"code" => ~s|[state["http_response"]["body"]["price"], state["approval"]["status"]]|}}
    ]

    flow = set_definition!(flow, linear_definition(steps))

    assert [%{key: "n2", type: "http_request"}, %{key: "n3", type: "approval"}] =
             FlowExecutor.outside(flow)

    good = %{
      flow: flow,
      name: "Good",
      checks: [check("has", "approved"), check("has", "5")],
      answers: %{"n2" => %{"body" => %{"price" => 5}}, "n3" => %{"status" => "approved"}}
    }

    quality_case_fixture(good)
    quality_case_fixture(%{good | name: "Incomplete", answers: %{}})

    [version | _older] = Flows.list_versions(flow)
    assert %{passed: 1, total: 2, results: [first, second]} = run(flow, version.number)
    assert first.status == :passed
    assert %{status: :error, error: error} = second
    assert error =~ "the test has no answer for this step"
    assert Flows.get_flow(flow.organization_id, flow.id).id
    assert FlowExecutions.list_executions_for_flow(flow.id) == []
  end

  test "the AI of the flow works, and its tools give the answers of the case", ctx do
    tool_flow = active_flow_fixture(%{user: ctx.user, org: ctx.org, name: "Refund"})

    tool_flow =
      set_definition!(
        tool_flow,
        linear_definition([{"elixir_code", %{"code" => ~s|raise "it ran"|}}])
      )

    tools = [%{"type" => "flow", "id" => tool_flow.id, "approval" => true}]
    ai = {"ai", %{"instructions" => "Help", "tools" => tools}}
    flow = set_definition!(ctx.flow, linear_definition([ai]))
    assert [%{key: "n2:" <> name = key, name: "Refund"}] = FlowExecutor.outside(flow)

    call = fn _messages, _options -> {:ok, tool_calls_fixture([{name, %{}}])} end
    say = fn _messages, _options -> {:ok, %{content: "Refunded", usage: %{}}} end

    ClientMock
    |> expect(:stream_text, call)
    |> expect(:stream_text, say)
    |> expect(:stream_text, call)

    checks = [check("ran", key), check("has", "refunded")]
    quality_case_fixture(%{flow: flow, checks: checks, answers: %{key => %{"ok" => true}}})
    quality_case_fixture(%{flow: flow, checks: checks})

    [version | _older] = Flows.list_versions(flow)
    assert %{results: [first, second]} = run(flow, version.number)
    assert first.status == :passed
    assert %{status: :error, error: "the test has no answer for the tool" <> _} = second
  end

  test "a case of a chat gives the AI the instructions of a chat", %{flow: flow} do
    flow = set_definition!(flow, linear_definition([{"ai", %{"instructions" => "Help"}}]))

    expect(ClientMock, :stream_text, 2, fn _messages, options ->
      chat? = options[:system] =~ "a person in a chat"
      {:ok, %{content: "chat: #{chat?}", usage: %{}}}
    end)

    for {id, chat?} <- [{Ecto.UUID.generate(), true}, {"other", false}] do
      input = %{"message" => "Hi", "conversation_id" => id}
      quality_case_fixture(%{flow: flow, input: input, checks: [check("has", "chat: #{chat?}")]})
    end

    [version | _older] = Flows.list_versions(flow)
    assert %{passed: 2, total: 2} = run(flow, version.number)
  end

  test "a case comes from an execution, with what the outside answered", %{flow: flow} do
    Req.Test.stub(Blackboex.FlowHttpStub, &Req.Test.json(&1, %{"price" => 7}))
    http = {"http_request", %{"url" => "http://api.test/price", "method" => "GET"}}
    flow = set_definition!(flow, linear_definition([http, {"delay", %{"duration_ms" => 1}}]))
    request = %{"headers" => %{"x-shop" => "1"}}

    {:ok, %{execution_id: id}} =
      FlowExecutor.execute_sync(flow, %{"sku" => "a"}, %{shared_state: %{"request" => request}})

    test_case = id |> FlowExecutions.get_execution() |> Quality.case_from(flow)
    assert %{input: %{"sku" => "a"}, request: ^request, answers: answers} = test_case
    assert %{"n2" => %{"status" => 200, "body" => %{"price" => 7}}} = answers
    assert map_size(answers) == 1
  end

  test "compares a version with the run before", %{flow: flow} do
    define = &set_definition!(flow, linear_definition([{"elixir_code", %{"code" => &1}}]))
    flow = define.(~s|input["old"]|)

    better =
      quality_case_fixture(%{
        flow: flow,
        input: %{"old" => "bad", "new" => "good"},
        checks: [check("has", "good")]
      })

    worse =
      quality_case_fixture(%{
        flow: flow,
        input: %{"old" => "good", "new" => "bad"},
        checks: [check("has", "good")]
      })

    same =
      quality_case_fixture(%{
        flow: flow,
        input: %{"old" => "good", "new" => "good"},
        checks: [check("has", "good")]
      })

    [version | _older] = Flows.list_versions(flow)
    first = run(flow, version.number)
    assert Quality.run_before(first) == nil

    flow = define.(~s|input["new"]|)
    added = quality_case_fixture(%{flow: flow, name: "Added"})
    second = run(flow, version.number + 1)
    before = Quality.run_before(second)
    assert before.id == first.id

    assert Quality.changes(second, before) == %{
             better.id => :better,
             worse.id => :worse,
             same.id => :same,
             added.id => :new
           }

    assert [%{version: newest}, %{version: oldest}] = Quality.list_runs(flow)
    assert newest == oldest + 1
  end

  test "one run at a time, with cases, on a version that exists", %{flow: flow} do
    flow = set_definition!(flow, linear_definition([{"elixir_code", %{"code" => "1"}}]))
    [version | _older] = Flows.list_versions(flow)
    assert {:error, :no_cases} = Quality.start_run(flow, version.number, nil)
    quality_case_fixture(%{flow: flow})
    assert {:error, :not_found} = Quality.start_run(flow, 99, nil)
    :ok = Quality.subscribe(flow.id)
    assert {:ok, run} = Quality.start_run(flow, version.number, nil)
    assert {:error, :running} = Quality.start_run(flow, version.number, nil)

    [%{args: args}] = all_enqueued(worker: QualityWorker)
    assert :ok = perform_job(QualityWorker, args)
    assert_received :quality_changed
    # A job that runs twice changes nothing
    assert :ok = perform_job(QualityWorker, args)
    assert %{status: :completed} = Quality.load_results(run)
    assert {:ok, _run} = Quality.start_run(flow, version.number, nil)
  end

  test "a case says what a good answer has, and is of its flow", %{flow: flow} = ctx do
    assert {:error, changeset} = Quality.create_case(flow, %{name: "x", input: %{}}, nil)
    assert %{checks: ["say what a good answer has"]} = errors_on(changeset)

    attrs = %{name: "x", checks: [check("at_least", "many")]}
    assert {:error, changeset} = Quality.create_case(flow, attrs, nil)
    assert %{checks: [%{value: ["must be a number"]}]} = errors_on(changeset)

    test_case = quality_case_fixture(%{flow: flow})
    other = flow_fixture(%{user: ctx.user, org: ctx.org})
    assert Quality.get_case(flow, test_case.id).id == test_case.id
    assert Quality.get_case(other, test_case.id) == nil
    assert Quality.get_case(flow, "x") == nil

    assert {:ok, %{name: "y"}} = Quality.update_case(test_case, %{name: "y"})
    assert :ok = Quality.delete_case(test_case)
    assert Quality.list_cases(flow) == []
  end

  test "keeps the examples of a change that somebody accepted, once", %{flow: flow} do
    example = %{
      "name" => String.duplicate("n", 300),
      "input" => %{"n" => 1},
      "answers" => %{},
      "checks" => [%{"kind" => "equals", "field" => "total", "value" => "2"}]
    }

    assert Quality.keep_examples(flow, [example, %{"name" => "no checks"}], nil) == 1
    assert [%{input: %{"n" => 1}, checks: [%{value: "2"}]}] = Quality.list_cases(flow)

    # The same again is not a new test, and another answer is
    assert Quality.keep_examples(flow, [example], nil) == 0
    other = put_in(example, ["checks", Access.at(0), "value"], "3")
    assert Quality.keep_examples(flow, [other], nil) == 1

    many = for n <- 2..60, do: %{example | "input" => %{"n" => n}}
    assert Quality.keep_examples(flow, many, nil) == Quality.max_cases() - 2
  end

  test "keeps the files of a case", %{flow: flow} do
    file = file_fixture(%{project_id: flow.project_id})
    age_file(file, 3)

    test_case =
      quality_case_fixture(%{flow: flow, input: %{"photo" => Blackboex.Files.reference(file)}})

    :ok = Blackboex.Files.clean()
    assert [%{id: id}] = Blackboex.Files.uses(file).cases
    assert id == test_case.id

    :ok = Quality.delete_case(test_case)
    :ok = Blackboex.Files.clean()
    assert Blackboex.Files.get(flow.project_id, file.id) == nil
  end
end
