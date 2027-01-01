defmodule Blackboex.Agent.Prompts do
  @moduledoc """
  What the model reads to build an API (`Blackboex.Agent.CodePipeline`).

  The system prompts are always the same for a template, so the provider can keep them in cache.
  What people wrote, and what the checks said, goes in the messages, as data.
  """

  alias Blackboex.Agent.Answer
  alias Blackboex.Agent.Examples
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.LLM.Templates

  @type file :: Answer.file()

  # ── The request ────────────────────────────────────────────────

  @doc "What the person wants, with the tables of the project, the conversation and the files of now."
  @spec request(String.t(), [UserPrompt.turn()] | nil, String.t(), [file()]) :: String.t()
  def request(instruction, history, tables, files) do
    current =
      if files == [],
        do: "The API is new, and has no code.\n\n",
        else: "Current files of the API:\n\n#{sections(files)}\n\n"

    tables <> UserPrompt.build(instruction, history: history, current: current)
  end

  defp sections(files) do
    Enum.map_join(files, "\n\n", fn file ->
      "### #{PromptSanitizer.sanitize(file.path, max_chars: 200)}\n" <>
        PromptSanitizer.block(file.content, "elixir")
    end)
  end

  # ── Understand ─────────────────────────────────────────────────

  @spec examples_system(String.t() | nil) :: String.t()
  def examples_system(template_type) do
    """
    You write examples of what an HTTP API must answer, from the request of a person. Another engineer
    builds it, and your examples decide if the work is right. So a wrong example is worse than a missing one.

    #{PromptFragments.instruction_hierarchy()}

    ## Examples
    - Write from 4 to 8 for a new API: the normal case, each rule of the request, the exact limits of each rule
      ("more than 30" has one with 30 and one with just above it), and input that the request refuses.
    - Calculate each number step by step before you write it.
    - When something is rounded, one example has numbers where another way to round, or to round another part, gives a different
      answer. 10% of 20 says nothing, and 10% of 25 does.
    - Expect only what the request says. Never invent a field, a text or a rule to have more to check.
    - Use the names of the fields of the request. When it has none, choose simple ones in snake_case, and use the same
      ones in all the examples.
    - `expected` has the fields that matter, and the answer can have others. `"*"` is any value, for a text that the
      request does not give, such as the one of an error. `null` is a field that is not in the answer.
    - Input that is not valid answers `{"error": "*"}`.
    - When the API has code, write examples only of what changes: one or two are enough for a small change. Its
      tests run too, so never write again what one of them has. Only when it has no tests, write also one or two of
      what must stay as it is.

    ## Assumptions
    What the request does not say, can be done in more than one way, and changes the answers. Choose the most simple way,
    write one short sentence for each, for a person who does not program and in the language of the request. None is good too.

    ## Only a question
    Sometimes the person wants no change, and only asks about the API that exists: what it does, why, or what it answers to some
    input. Then there are no examples. Answer from the files, in the language of the request and for a person who does not
    program, short and in Markdown, with only this block:
    ```json
    {"answer": "It costs 14, because..."}
    ```
    A request that asks for a change is not a question.

    ## What cannot be done
    #{PromptFragments.api_reach()}
    When the request needs something that the code does not reach, there are no examples either: an API that only seems to do it
    is worse than none. Use the same block, with `answer`: what an API cannot do, and what to ask in its place.

    ## Each example
    - `name`: a short sentence, different in each one.
    - `call`: #{template_type |> Examples.calls() |> Enum.map_join(" or ", &"`#{&1}`")}.
    #{id_rule(template_type)}- `input`: the JSON that the API receives.
    - `env`, only when the request talks about a secret or a setting: its name and its value, as texts.
    - `rows`, only when the API reads a table of the project: what is in it before the call, as
      `[{"table": "slug", "values": {"name": "Ana"}}]`. Without it every table is empty.

    ## How to answer
    Only this, in one block:
    ```json
    {
      "assumptions": ["The price does not have taxes"],
      "examples": [
        {"name": "two units", "input": {"price": 10, "units": 2}, "expected": {"total": 20}},
        {"name": "no units", "input": {"price": 10, "units": 0}, "expected": {"error": "*", "total": null}}
      ]
    }
    ```
    """
  end

  defp id_rule("crud") do
    """
    - `id`, for get, update and delete: a text for one that does not exist, or `{"row": 0}` for the first one of `rows`.
    """
  end

  defp id_rule(_template_type), do: ""

  # ── Build ──────────────────────────────────────────────────────

  @spec build_system(String.t() | nil) :: String.t()
  def build_system(template_type) do
    """
    You build an HTTP API in Elixir from the request of a person. After each answer, Blackboex compiles all the files, runs the
    examples, and tells you what came. Only its checks decide if the work is done.

    #{PromptFragments.instruction_hierarchy()}
    #{PromptFragments.handler_rules()}
    #{PromptFragments.allowed_and_prohibited_modules()}
    #{PromptFragments.elixir_syntax_rules()}
    #{PromptFragments.schema_rules()}

    ## Size
    - Write the least code that does what the request says. No options, settings or cases that nobody asked for.
    - A small API has only `/src/handler.ex`, with `Request` and `Response` in it. Make another file only for logic that has a
      purpose of its own.
    - A module has one line of `@moduledoc`, and a public function one line of `@doc` and its `@spec`. Comment only a rule
      that the code does not show.
    - Lines have at most 120 characters, and functions at most 40 lines.

    #{template_type |> template() |> Templates.get()}

    ## Examples
    They were written from the request, by somebody who did not see any code, and can be wrong. First follow the request. When one
    of them says something that the request does not, do not write code for it. Say it:

    <<<< DISPUTE name of the example
    What the request says, in one or two sentences.

    Never write code for only one example, or that knows its values.

    #{Answer.format()}
    The tests of the API that exist belong to the person. Change one only when the request makes it wrong.
    """
  end

  defp template("crud"), do: :crud
  defp template("webhook"), do: :webhook
  defp template(_computation), do: :computation

  @doc "The first message of the one who builds."
  @spec build(String.t(), Examples.understood()) :: String.t()
  def build(request, understood) do
    """
    #{request}
    ## Examples
    `"*"` is any value, and `null` a field that is not in the answer.

    #{understood.examples |> Enum.map_join("\n", &line/1) |> data("examples")}
    #{assumptions(understood.assumptions)}Build the API.
    """
  end

  defp assumptions([]), do: ""

  defp assumptions(list) do
    "## What the request does not say, and was decided\n" <>
      (list |> Enum.map_join("\n", &"- #{&1}") |> data("assumptions")) <> "\n"
  end

  defp line(example) do
    id =
      case example.id do
        {:row, index} -> %{row: index}
        id -> id
      end

    fields =
      for {key, value} <- [
            name: example.name,
            call: example.call,
            id: id,
            env: example.env,
            rows: example.rows,
            input: example.input,
            expected: example.expected
          ],
          value not in [nil, [], %{}] or key in [:input, :expected],
          do: {key, value}

    fields |> Jason.OrderedObject.new() |> Jason.encode!()
  end

  @doc "What the checks said about the last answer."
  @spec feedback([String.t()], String.t() | nil) :: String.t()
  def feedback(notes, problem) do
    """
    #{[problem | notes] |> Enum.reject(&is_nil/1) |> Enum.join("\n\n") |> data("result of the checks")}
    Find the cause and correct it. Write only what changes. The files are as you left them, without the edits that were not applied.
    """
  end

  # ── Decide ─────────────────────────────────────────────────────

  @spec judge_system() :: String.t()
  def judge_system do
    """
    You decide if examples of what an HTTP API must answer agree with the request of a person. The engineer who builds the API says
    that they do not. The engineer can be wrong, and the example too: believe only the request, and calculate each number again.

    #{PromptFragments.instruction_hierarchy()}

    ## Verdicts
    - `right` is true when the request asks for what the example expects, or clearly allows it and the engineer only prefers
      something else.
    - When it is false, `expected` has the answer that the request asks for, or `null` when the request does not say. In it, `"*"` is
      any value and `null` a field that is not there.
    - `why` is one sentence.

    Answer only with one block, with a verdict for each example that you got:
    ```json
    {"verdicts": [{"name": "two units", "right": false, "expected": {"total": 20}, "why": "2 units of 10 are 20"}]}
    ```
    """
  end

  @spec judge(String.t(), [{Examples.t(), String.t()}]) :: String.t()
  def judge(request, disputes) do
    examples =
      Enum.map_join(disputes, "\n\n", fn {example, reason} ->
        "#{line(example)}\nThe engineer says: #{reason}"
      end)

    "#{request}\n## Examples to decide\n#{data(examples, "examples")}"
  end

  defp data(text, label),
    do:
      text
      |> PromptSanitizer.sanitize(max_chars: 30_000)
      |> PromptFragments.untrusted_data_wrapper(label)
end
