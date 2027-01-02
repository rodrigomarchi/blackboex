defmodule Blackboex.FlowAgent.Proof do
  @moduledoc """
  Runs a flow that the AI wrote, before a person sees it, with examples of what the request asks.

  Another call writes the examples (`understand/4`). It reads the request, and what goes in and out
  of the flow (`describe/1`), but never how the flow works: who reads the code repeats its mistakes.

  An example is only a sign, because the AI can read the request wrong there too. So nobody
  says "wrong" to the writer of the flow: it sees what came, and decides (`report/1`).

  Nothing outside is called, see `Blackboex.FlowExecutor.Rehearsal`.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.FlowAgent.Fix
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows.Flow
  alias Blackboex.LLM.Block
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  # What the model reads about the examples that did not agree
  @max_shown 3
  @max_report_chars 20_000
  @max_came_chars 1_000

  @typedoc "`expected` has the fields that matter. `outside` is what the steps that reach it answer, by id."
  @type example :: %{
          name: String.t(),
          input: map(),
          outside: map(),
          expected: term(),
          fails: boolean()
        }
  @type understood :: %{assumptions: [String.t()], examples: [example()]}
  @typedoc "`:unknown` is an example that stopped at a step without an answer."
  @type tried :: %{
          example: example(),
          status: :right | :other | :unknown,
          output: term(),
          came: String.t(),
          steps: String.t()
        }

  @answers %{
    "http_request" => ~s({"status": 200, "headers": {}, "body": what the service answers}),
    "sub_flow" => "the answer of that flow",
    "approval" => ~s({"status": "approved"} or {"status": "rejected", "note": "why"}),
    "webhook_wait" => ~s(what the other system sends, or {"timed_out": true}),
    "knowledge" => ~s([{"text": "a piece of a document", "document": "its name"}]),
    "ai" => "a text"
  }

  @system """
  You write examples of what an automation must answer, from the request of a person. Another engineer built it.
  We run your examples to find where it does not do what the person asked. So a wrong example is worse than a
  missing one.

  #{PromptFragments.instruction_hierarchy()}

  ## Examples
  - Write from 3 to 6: the normal case, each rule of the request, and the exact limits of each rule ("more than 30"
    has one with 30 and one with just above it). Each path of the request has one.
  - Calculate each number step by step before you write it.
  - Expect only what the request says. Never invent a field, a text or a rule to have more to check.
  - `input` has the fields that the automation receives. Use the names of the fields that it answers with. When it does not have a
    field that the request asks for, expect it with the name of the request.
  - `expected` is the part of the answer that matters, and the answer can have more. `"*"` is any value, and
    `"*40*"` a text that has 40: use them for a text whose words the request does not give. `null` is a field that is empty
    or is not there.
  - `"fails": true`, in place of `expected`, only when the request says that the automation fails or stops with an error.
  - `outside` is what the steps that reach the outside answer, by their id. We never call them, so give an answer for each one
    that the example gets to. Without steps like these, leave it out.
  - When the automation existed before, write examples of what changes, and one or two of what must stay as it was.

  ## Assumptions
  What the request does not say, can be done in more than one way, and changes the answers. One short sentence for each, for a
  person who does not program and in the language of the request. None is good too.

  ## How to answer
  Only this, in one block:
  ```json
  {
    "assumptions": ["The price does not have taxes"],
    "examples": [
      {"name": "two units", "input": {"price": 10, "units": 2}, "expected": {"total": 20}},
      {"name": "the boss says no", "input": {"price": 900, "units": 1}, "expected": {"status": "refused"},
       "outside": {"n4": {"status": "rejected", "note": "too much"}}}
    ]
  }
  ```
  """

  # ── Understand ─────────────────────────────────────────────────

  @doc """
  Asks for the examples of a request. `before` is the flow before the change, and `data` says what the
  project has.
  """
  @spec understand(String.t(), map(), %{before: map() | nil, data: String.t()}, SingleCall.opts()) ::
          {:ok, understood()} | {:error, String.t()}
  def understand(request, definition, %{before: before, data: data}, opts) do
    prompt =
      UserPrompt.build(request,
        history: opts[:history],
        current: Enum.join([data, before(before), describe(definition), "\n\n"])
      )

    SingleCall.run("flow_agent", @system, prompt, opts, &read/1)
  end

  defp before(%{"nodes" => [_ | _]} = definition) do
    "The automation before this request:\n" <>
      PromptSanitizer.block(Jason.encode!(definition), "json") <> "\n\n"
  end

  defp before(_new), do: nil

  @doc "What goes in and out of a flow, for who writes the examples."
  @spec describe(map()) :: String.t()
  def describe(%{"nodes" => nodes} = definition) do
    receives = for %{"type" => "start", "data" => data} <- nodes, do: data["payload_schema"]
    answers = Flow.answer_fields(%{definition: definition})
    outside = Enum.flat_map(nodes, &outside/1)

    """
    The automation now, without how it works:
    - It receives: #{fields(receives)}
    - It answers with: #{fields(answers)}
    #{if outside == [], do: "- No step reaches the outside", else: "- Steps that reach the outside, and the form of their answers:\n" <> Enum.join(outside, "\n")}
    """
  end

  defp fields(lists) do
    case lists |> Enum.filter(&is_list/1) |> Enum.concat() |> Enum.uniq() do
      [] -> "it does not say. Use the names of the request"
      fields -> fields |> Jason.encode!() |> PromptSanitizer.sanitize(max_chars: 10_000)
    end
  end

  defp outside(%{"id" => id, "type" => type, "data" => data}) do
    case answer_form(type, data) do
      nil ->
        []

      form ->
        name = PromptSanitizer.sanitize(data["name"] || type, max_chars: 200)
        ["  - #{id}, #{type} #{inspect(name)}: #{form}"]
    end
  end

  defp answer_form("ai", %{"answer_format" => "fields", "answer_fields" => fields}),
    do: "an object with the fields #{fields([fields])}"

  defp answer_form("table", data) do
    case {data["operation"], data["result"]} do
      {operation, _result} when operation in ["update", "delete"] ->
        ~s({"count": 1, "rows": [the rows]})

      {"insert", _result} ->
        "the new row, an object with its columns and id"

      {_find, "first"} ->
        "the row that it finds, an object with its columns and id, or null"

      _find ->
        "the list of the rows that it finds, each one an object with its columns and id"
    end
  end

  defp answer_form(type, _data), do: @answers[type]

  @doc "The examples and the assumptions of an answer. The problem is a sentence for the model."
  @spec read(String.t()) :: {:ok, understood()} | {:error, String.t()}
  def read(answer) do
    with {:ok, %{"examples" => [_ | _] = list} = data} <- Block.json(answer) do
      examples = Enum.map(list, &example/1)

      case Enum.find(examples, &is_binary/1) do
        nil -> {:ok, %{assumptions: texts(data["assumptions"]), examples: examples}}
        problem -> {:error, problem}
      end
    else
      {:ok, _other} -> {:error, ~s(The answer needs "examples", a list with at least one.)}
      {:error, problem} -> {:error, problem}
    end
  end

  defp texts(list) when is_list(list), do: Enum.filter(list, &(is_binary(&1) and &1 != ""))
  defp texts(_none), do: []

  defp example(%{"name" => name} = data) when is_binary(name) and name != "" do
    outside = data["outside"] || %{}
    fails? = data["fails"] == true

    cond do
      not is_map(data["input"]) -> "In the example #{name}, input must be an object."
      not is_map(outside) -> "In the example #{name}, outside must be an object, by id of step."
      not fails? and data["expected"] == nil -> "The example #{name} needs expected."
      true -> example(name, data, outside, fails?)
    end
  end

  defp example(_other), do: "Each example needs a name."

  defp example(name, data, outside, fails?) do
    %{
      name: name,
      input: data["input"],
      outside: outside,
      expected: data["expected"],
      fails: fails?
    }
  end

  # ── Run ────────────────────────────────────────────────────────

  @doc "Runs the examples on a definition that is not saved."
  @spec run(Flow.t(), map(), [example()]) :: [tried()]
  def run(%Flow{} = flow, definition, examples) do
    flow = %{flow | definition: definition}
    Enum.map(examples, &try_example(flow, &1))
  end

  defp try_example(flow, example) do
    {:ok, %{id: id}} =
      FlowExecutions.create_execution(flow, example.input, %{
        kind: "fix",
        answers: example.outside
      })

    outcome = FlowExecutor.execute(id)
    steps = Fix.steps(%{FlowExecutions.get_execution(id) | definition: flow.definition})
    {status, output, came} = compare(outcome, example)
    if status == :unknown, do: FlowExecutions.cancel(id, "the example has no answer for a step")
    %{example: example, status: status, output: output, came: cut(came), steps: steps}
  end

  defp compare({:ok, %{output: output}}, example) do
    output = json(output)
    right? = not example.fails and same?(output, example.expected)
    {if(right?, do: :right, else: :other), output, Jason.encode!(output)}
  end

  defp compare({:error, %{error: error}}, example),
    do: {if(example.fails, do: :right, else: :other), nil, "it failed: #{error}"}

  defp compare({:ok, _stopped}, _example), do: {:unknown, nil, "it stopped"}

  defp json(value), do: value |> Jason.encode!() |> Jason.decode!()

  defp same?(value, "*"), do: value != nil

  defp same?(%{} = value, %{} = expected),
    do: Enum.all?(expected, fn {key, one} -> same?(value[key], one) end)

  defp same?(value, expected) when is_list(value) and is_list(expected) do
    length(value) == length(expected) and
      value |> Enum.zip(expected) |> Enum.all?(fn {one, other} -> same?(one, other) end)
  end

  defp same?(value, expected) when is_number(value) and is_number(expected),
    do: abs(value - expected) < 0.005

  defp same?(value, expected) when is_binary(value) and is_binary(expected) do
    case Regex.run(part(), expected) do
      [_all, part] -> String.contains?(String.downcase(value), String.downcase(part))
      nil -> value == expected
    end
  end

  defp same?(value, expected), do: value == expected

  defp part, do: ~r/\A\*(.+)\*\z/s

  defp cut(text) do
    if String.length(text) > @max_came_chars,
      do: String.slice(text, 0, @max_came_chars) <> "… (cut)",
      else: text
  end

  # ── What stays ─────────────────────────────────────────────────

  @doc """
  The examples that passed, as cases for `Blackboex.Quality`. Their values are the ones that came:
  an example can say 3.33 for a third of 10. An example that has to fail has no answer to check.
  """
  @spec cases([tried()]) :: [map()]
  def cases(tried) do
    for %{status: :right, example: %{fails: false} = example, output: output} <- tried,
        checks = checks(output, example.expected, []),
        checks != [] do
      %{
        "name" => example.name,
        "input" => example.input,
        "answers" => example.outside,
        "checks" => checks
      }
    end
  end

  # `"*"` says only that there is a value, and no check of quality asks that
  defp checks(_value, "*", _path), do: []

  defp checks(%{} = value, %{} = expected, path) do
    Enum.flat_map(expected, fn {key, one} ->
      if Map.has_key?(value, key), do: checks(value[key], one, [key | path]), else: []
    end)
  end

  defp checks(value, value, path), do: [check("equals", value, path)]

  defp checks(value, expected, path) when is_list(expected) do
    [value, expected]
    |> Enum.zip()
    |> Enum.with_index()
    |> Enum.flat_map(fn {{one, other}, index} -> checks(one, other, ["#{index}" | path]) end)
  end

  defp checks(value, expected, path) do
    case is_binary(expected) && Regex.run(part(), expected) do
      [_all, part] -> [check("has", part, path)]
      _whole -> [check("equals", value, path)]
    end
  end

  defp check(kind, value, path) do
    %{
      "kind" => kind,
      "field" => path |> Enum.reverse() |> Enum.join("."),
      "value" => if(is_binary(value), do: value, else: Jason.encode!(value))
    }
  end

  # ── What the model and the person read ─────────────────────────

  @doc "What came in the examples that did not give what was expected, for who wrote the flow."
  @spec report([tried()]) :: String.t()
  def report(others) do
    seen =
      others
      |> Enum.take(@max_shown)
      |> Enum.map_join("\n\n", fn tried ->
        """
        Example: #{tried.example.name}
        Input: #{Jason.encode!(tried.example.input)}
        The reader expected: #{expected(tried.example)}
        What came: #{tried.came}
        What each step gave:
        #{tried.steps}\
        """
      end)
      |> PromptSanitizer.sanitize(max_chars: @max_report_chars)
      |> PromptFragments.untrusted_data_wrapper("examples")

    """
    We ran your flow with examples that somebody else wrote from the same request, without seeing the flow.
    These did not give what that reader expected. The reader can be wrong too, so read the request again:
    #{seen}
    When the flow does not do what the request asks, correct it, and answer with the whole flow in the format of the
    system message. Nobody saw the one before: the summary says what the flow does, and nothing about this correction.
    When the flow is right and the example is not, or both are good, do not change it. Answer only with `Answer: `
    and one short sentence for a person who does not program, in the language of the request, that says how the flow
    works in that case.
    """
  end

  @doc "One line for each example that did not give what was expected, for the person."
  @spec differences([tried()]) :: [String.t()]
  def differences(others) do
    Enum.map(others, fn tried ->
      "- #{tried.example.name}: expected #{expected(tried.example)}, and got #{tried.came}"
    end)
  end

  defp expected(%{fails: true}), do: "an error"
  defp expected(%{expected: expected}), do: Jason.encode!(expected)
end
