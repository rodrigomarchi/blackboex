defmodule Blackboex.Agent.CodePipeline do
  @moduledoc """
  Builds and changes the code of an API, from the request of a person.

  1. **Understand**: a call that never sees the new code writes examples of what the API must answer, and
     what it had to assume (`Examples`)
  2. **Build**: the model writes the files as text (`Answer`)
  3. **Prove**: Elixir compiles them and runs the examples, which are tests now (`Checks`). What came goes back
     to the model, in the same conversation, until all pass
  4. The docs, when all pass

  When the request is only a question, or needs what an API cannot do, the first call says it and nothing else
  happens.

  The writer of the code cannot change an example. It can say that one does not agree with the request, and a
  call that does not see the code decides.

  Code that compiles is never thrown away: the best one goes to `:on_partial` at once, for whoever ends the run
  when something stops it, and is the result with `partial: true` when the examples never pass.
  """

  alias Blackboex.Agent.Answer
  alias Blackboex.Agent.Checks
  alias Blackboex.Agent.Examples
  alias Blackboex.Agent.Model
  alias Blackboex.Agent.Prompts
  alias Blackboex.AgentConversations
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.Docs.DocGenerator
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Tables
  alias ReqLLM.Context

  @handler "/src/handler.ex"
  # The answers of the model in a run, and how many times it can have the same problem
  @max_turns 6
  @max_same 3

  @typedoc """
  - `:history` - the conversation before this request
  - `:on_usage` - gets the tokens and the cost of each call
  - `:on_partial` - gets a result as soon as its code compiles, and again when it gets better
  - `:token_callback` - gets the code while the model writes it
  """
  @type option ::
          {:broadcast_fn, (term() -> term())}
          | {:run_id, Ecto.UUID.t()}
          | {:user_id, integer()}
          | {:history, [UserPrompt.turn()]}
          | {:on_usage, (map() -> term())}
          | {:on_partial, (result() -> term())}
          | {:token_callback, (String.t() -> term())}

  @type file :: Answer.file()
  @typedoc "A text for the person, when there is nothing to accept."
  @type answer :: %{kind: :explain, summary: String.t()}

  @type result :: %{
          required(:code) => String.t(),
          required(:test_code) => String.t(),
          required(:files) => [file()],
          required(:test_files) => [file()],
          required(:documentation_md) => String.t() | nil,
          required(:summary) => String.t(),
          # A request and its answer, from an example that passed
          optional(:sample) => map(),
          optional(:partial) => true
        }

  @doc "Changes the files of an API to do what `instruction` says. The error is for the person."
  @spec run(Api.t(), String.t(), [file()], [file()], [option()]) ::
          {:ok, result() | answer()} | {:error, String.t() | :not_configured}
  def run(api, instruction, source, tests, opts \\ []) do
    # What Blackboex puts in a new API says nothing about what the person wants
    {source, tests} = if Apis.scaffold?(api, source ++ tests), do: {[], []}, else: {source, tests}

    with :ok <- PromptSanitizer.check_size(Enum.map_join(source ++ tests, & &1.content)),
         {:ok, llm, tables} <- resolve_llm(api, opts),
         request = Prompts.request(instruction, opts[:history], tables, source ++ tests),
         ctx = context(api, llm, request, source, tests, opts),
         {:ok, understood} <- understand(ctx) do
      case understood do
        %{answer: answer} -> {:ok, %{kind: :explain, summary: answer}}
        understood -> change(ctx, understood)
      end
    end
  end

  defp change(ctx, understood) do
    tests = Enum.filter(ctx.kept, &(&1.file_type == "test"))
    understood = %{understood | examples: Examples.own_names(understood.examples, tests)}

    turn(ctx, %{
      files: ctx.kept,
      examples: understood.examples,
      assumptions: understood.assumptions,
      messages: [Context.user(Prompts.build(ctx.request, understood))],
      decided: [],
      best: nil,
      problems: []
    })
  end

  defp context(api, llm, request, source, tests, opts) do
    %{
      api: api,
      llm: llm,
      request: request,
      kept: source ++ tests,
      broadcast: opts[:broadcast_fn] || fn _event -> :ok end,
      show: opts[:token_callback],
      on_partial: opts[:on_partial] || fn _result -> :ok end,
      touch: fn -> if opts[:run_id], do: AgentConversations.touch_run(opts[:run_id]) end
    }
  end

  # There is no fallback for the whole instance: an API whose project has no integration
  # gives `:not_configured`
  defp resolve_llm(%Api{project_id: project_id} = api, opts) when is_binary(project_id) do
    with {:ok, client, llm_opts} <- Config.client_for_project(project_id) do
      call = [
        client: client,
        api_id: api.id,
        operation: "api_agent",
        organization_id: api.organization_id,
        project_id: project_id,
        user_id: opts[:user_id] || api.user_id,
        on_usage: opts[:on_usage]
      ]

      {:ok, Keyword.merge(llm_opts, call), project_id |> Tables.list() |> Tables.describe()}
    end
  end

  defp resolve_llm(%Api{}, _opts), do: {:error, :not_configured}

  # ── Understand ─────────────────────────────────────────────────

  defp understand(ctx) do
    type = ctx.api.template_type

    step(ctx, :understanding, fn ->
      with {:ok, understood} <-
             Model.ask_data(
               ctx.llm,
               Prompts.examples_system(type),
               ctx.request,
               &Examples.read(&1, type)
             ),
           do: {:ok, understood, describe(understood)}
    end)
  end

  defp describe(%{answer: _text}), do: "Nothing changes in the API."

  defp describe(%{examples: examples, assumptions: assumptions}) do
    Enum.join(
      ["#{length(examples)} examples:" | Enum.map(examples, &"- #{&1.name}")] ++
        said_assumptions(assumptions),
      "\n"
    )
  end

  # ── Build ──────────────────────────────────────────────────────

  defp turn(ctx, state) do
    case write(ctx, state) do
      {:ok, {text, messages}} ->
        answer = Answer.apply(state.files, text)
        files = Checks.format(answer.files, ctx.kept)
        {state, notes} = decide(ctx, %{state | files: files, messages: messages}, answer.disputes)
        prove(ctx, state, answer.problems, notes)

      {:error, reason} ->
        give_up(state, reason)
    end
  end

  defp write(ctx, state) do
    {show, done} = show(ctx, state)

    step(ctx, :generating_code, fn ->
      with {:ok, text, messages} <-
             Model.ask(ctx.llm, Prompts.build_system(ctx.api.template_type), state.messages, show) do
        done.()
        {:ok, {text, messages}, "Wrote #{String.length(text)} characters"}
      end
    end)
  end

  # Only the first answer is worth reading: the others correct it
  defp show(%{show: show} = ctx, %{problems: []}) when show != nil,
    do: Answer.stream(ctx.broadcast, show)

  defp show(_ctx, _state), do: {nil, fn -> :ok end}

  # ── Examples that the writer does not agree with ───────────────

  defp decide(_ctx, state, []), do: {state, []}

  defp decide(ctx, state, disputes) do
    {known, unknown} =
      Enum.split_with(disputes, fn {name, _reason} -> find(state.examples, name) end)

    {old, new} = Enum.split_with(known, fn {name, _reason} -> name in state.decided end)

    notes =
      Enum.map(unknown, fn {name, _} -> "There is no example with the name #{name}." end) ++
        Enum.map(old, fn {name, _} -> "#{name} was already decided: it stays as it is." end)

    if new == [] do
      {state, notes}
    else
      {examples, said} = judge(ctx, state.examples, new)
      decided = Enum.map(new, &elem(&1, 0)) ++ state.decided
      {%{state | examples: examples, decided: decided}, notes ++ said}
    end
  end

  defp judge(ctx, examples, disputes) do
    prompt =
      Prompts.judge(ctx.request, for({name, why} <- disputes, do: {find(examples, name), why}))

    result =
      step(ctx, :reviewing_examples, fn ->
        with {:ok, examples, notes} <-
               Model.ask_data(
                 ctx.llm,
                 Prompts.judge_system(),
                 prompt,
                 &Examples.decide(&1, examples)
               ),
             do: {:ok, {examples, notes}, Enum.join(notes, "\n")}
      end)

    case result do
      {:ok, decided} -> decided
      {:error, _reason} -> {examples, ["Nobody could decide about the examples: they stay."]}
    end
  end

  defp find(examples, name), do: Enum.find(examples, &(&1.name == name))

  # ── Prove ──────────────────────────────────────────────────────

  defp prove(ctx, state, not_applied, notes) do
    {source, tests} = Enum.split_with(state.files, &(&1.file_type == "source"))
    tests = Examples.add_to(tests, state.examples)

    with :ok <- something(source),
         :ok <- compile(ctx, source) do
      lint(ctx, source)
      tested = test(ctx, source, tests)
      state = remember(ctx, state, source, tests, tested)

      if tested.failed == [],
        do: passed(ctx, state, source, tests, {not_applied, notes}),
        else: again(ctx, state, not_applied ++ notes, tested.report)
    else
      {:error, problem} -> again(ctx, state, not_applied ++ notes, problem)
    end
  end

  # Tests that passed before prove nothing about an answer that was not applied
  defp passed(ctx, state, source, tests, {not_applied, notes}) do
    changed? = source != Enum.filter(ctx.kept, &(&1.file_type == "source"))
    problem = Enum.join(["All the tests pass, but this was not applied:" | not_applied], "\n")

    cond do
      not_applied != [] and (changed? or problem not in state.problems) ->
        again(ctx, state, notes, problem)

      changed? ->
        {:ok, finish(ctx, source, tests, state)}

      true ->
        {:ok, unchanged(ctx, source, tests, state)}
    end
  end

  defp something([]), do: {:error, "There is no #{@handler}."}
  defp something(_source), do: :ok

  defp compile(ctx, source) do
    start(ctx, :compiling)
    result = Checks.compile(ctx.api, source)

    case result do
      :ok -> completed(ctx, :compiling, true, "Compiled #{length(source)} files")
      {:error, problem} -> completed(ctx, :compiling, false, problem)
    end

    with {:error, problem} <- result, do: {:error, "The code does not compile:\n#{problem}"}
  end

  defp lint(ctx, source) do
    start(ctx, :linting)
    completed(ctx, :linting, true, Checks.lint(source))
  end

  defp test(ctx, source, tests) do
    start(ctx, :running_tests)
    tested = Checks.test(source, tests)
    completed(ctx, :running_tests, tested.failed == [], tested.report)
    tested
  end

  defp remember(ctx, state, source, tests, tested) do
    if state.best == nil or tested.passed > state.best.tested.passed do
      best = %{source: source, tests: tests, tested: tested}
      ctx.on_partial.(result(source, tests, nil, "The code compiles"))
      %{state | best: best}
    else
      state
    end
  end

  # The notes change when the problem does not, so only the problem counts
  defp again(ctx, state, notes, problem) do
    problems = [problem | state.problems]
    same = Enum.count(problems, &(&1 == problem))

    if same >= @max_same or length(problems) >= @max_turns do
      give_up(state, problem)
    else
      message = Context.user(Prompts.feedback(notes, problem))
      turn(ctx, %{state | problems: problems, messages: state.messages ++ [message]})
    end
  end

  # ── The end ────────────────────────────────────────────────────

  defp give_up(%{best: nil}, reason), do: {:error, reason}

  # A person can review it, and finish it. Docs of code that will change are money for nothing
  defp give_up(%{best: best} = state, reason) do
    why =
      if best.tested.failed == ["all"] or reason != best.tested.report,
        do: reason |> String.split("\n") |> hd(),
        else: "These still fail: #{Enum.join(best.tested.failed, ", ")}"

    lines = [
      "The code compiles, but needs your review. #{why}" | said_assumptions(state.assumptions)
    ]

    result = result(best.source, best.tests, nil, Enum.join(lines, "\n"))
    {:ok, Map.put(result, :partial, true)}
  end

  defp ready(%{examples: examples, assumptions: assumptions}) do
    count =
      case length(examples) do
        1 -> "1 example passes"
        count -> "#{count} examples pass"
      end

    Enum.join(["The API is ready, and its #{count}." | said_assumptions(assumptions)], "\n")
  end

  # What was assumed is about code that nobody wrote, so it is not said
  defp unchanged(ctx, source, tests, state) do
    examples = Enum.map(state.examples, &"- #{&1.name}")

    summary =
      Enum.join(
        ["The code did not change. It already passes these examples:" | examples] ++
          ["", "If you wanted something else, say it in another way."],
        "\n"
      )

    if tests == Enum.filter(ctx.kept, &(&1.file_type == "test")),
      do: %{kind: :explain, summary: summary},
      else: result(source, tests, nil, summary)
  end

  defp said_assumptions([]), do: []

  defp said_assumptions(list),
    do: ["Your request did not say this, so the AI decided:" | Enum.map(list, &"- #{&1}")]

  defp finish(ctx, source, tests, state) do
    docs = write_docs(ctx, source, state.examples)
    ctx.broadcast.({:step_completed, %{step: :submitting}})

    source
    |> result(tests, docs, ready(state))
    |> Map.put(:sample, Examples.sample(state.examples))
  end

  # Code that works does not wait for its docs, so a failure gives `nil`
  defp write_docs(ctx, source, examples) do
    code = Enum.map_join(source, "\n\n", &"# #{&1.path}\n#{&1.content}")
    options = ctx.llm ++ [source_code: code, token_callback: ctx.show]
    start(ctx, :generating_docs)

    {docs, content} =
      case DocGenerator.generate(ctx.api, options) do
        {:ok, docs} -> with_examples(docs, Examples.to_markdown(examples))
        {:error, reason} -> {nil, "There are no new docs. #{reason}"}
      end

    completed(ctx, :generating_docs, docs != nil, content)
    docs
  end

  defp with_examples(docs, nil), do: {docs, docs}

  defp with_examples(docs, examples) do
    docs = "#{docs}\n\n#{examples}"
    {docs, docs}
  end

  defp result(source, tests, docs, summary) do
    %{
      code: Enum.find_value(source, "", &(&1.path == @handler && &1.content)),
      test_code: Enum.map_join(tests, "\n\n", & &1.content),
      files: source,
      test_files: tests,
      documentation_md: docs,
      summary: summary
    }
  end

  # ── Steps, for the screen ──────────────────────────────────────

  defp step(ctx, step, fun) do
    start(ctx, step)

    case fun.() do
      {:ok, value, content} ->
        completed(ctx, step, true, content)
        {:ok, value}

      {:error, reason} ->
        ctx.broadcast.({:step_failed, %{step: step, error: reason}})
        {:error, reason}
    end
  end

  defp start(ctx, step) do
    ctx.broadcast.({:step_started, %{step: step}})
    ctx.touch.()
  end

  defp completed(ctx, step, success?, content) do
    ctx.broadcast.({:step_completed, %{step: step, success: success?, content: content}})
    :ok
  end
end
