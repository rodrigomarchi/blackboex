defmodule Blackboex.FlowAgent.Prompts do
  @moduledoc """
  System and user prompts for the FlowAgent. Teaches the LLM the canonical
  `BlackboexFlow` JSON schema, lists every node type with its `data` fields,
  and injects four real templates as few-shot examples.

  Output contract enforced by `DefinitionParser`:

      ~~~json
      {"version":"1.0","nodes":[...],"edges":[...]}
      ~~~

  Optionally followed by a single `Summary:` line.
  """

  alias Blackboex.Agents.UserPrompt
  alias Blackboex.FlowAgent.Prompts.Examples
  alias Blackboex.Knowledge
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.Tables

  @type run_type :: :generate | :edit

  @structural_contract """
  STRUCTURAL CONTRACT (validated before saving):
  - version = "1.0"
  - nodes: list of objects with id, type, position:{x,y}, data fields
  - node ids in "n1", "n2", "n3"... format (regex: ^n\\d+$)
  - edges: list of objects with id, source, source_port (int), target, target_port (int)
  - Exactly ONE "start" node; at least one "end" node
  - No cycles. A node can have many entries, all in target_port 0: it runs once, after the branches
    that run. Never repeat the same steps in each branch: join the branches in one node
  - The input of a node with many entries: when a condition or an approval lets only one of them
    arrive, it is the output of that one, as with one entry. When more than one can arrive, it is
    an object with the output of each one by its node id: input["n3"], {{input.n3.total}}. A branch
    that did not run is not in it. The state has what all the branches wrote
  - No self-loops; no duplicate edges (same source_port to target_port pair)
  - source_port must respect fixed outputs for the type (condition is dynamic, approval has 2, end and fail have 0,
  the others have 1)
  """

  @node_catalog """
  NODE TYPES (data fields):

  - start: execution_mode ("sync"|"async"), payload_schema [],
    state_schema []. Schemas are lists of {name, type, required, constraints,
    initial_value}. Type ∈ {string, integer, float, boolean, array, object, file}. A value that is
    yes or no is a boolean, not a string. A file is only
    in payload_schema, with constraints {"kinds": ["image", "pdf", "document"]} to accept only
    some. For many files, an array with item_type "file". The value is a reference:
    {"file_id", "name", "type", "size"}. {{input.photo.link}} is an address to download it.

  - elixir_code: code (Elixir string that returns tuple {output, new_state}).
    Optional timeout via timeout_ms.

  - condition: expression (Elixir that returns int 0..N output port),
    branch_labels (map {"0": "Yes", "1": "No"} for canvas labels).

  - end: response_schema [], response_mapping [{response_field, state_variable}].

  - http_request: method ("GET"|"POST"|"PUT"|"PATCH"|"DELETE"),
    url (accepts {{state.X}} and {{input.X}}), headers (map), body_type ("text" with
    body_template (string) | "file" with body_file ("{{input.photo}}") | "form" with body_parts
    [{name, value}], where a value can be a file). An answer that is an image, a PDF or another
    file becomes a file, whose reference is in body.
    timeout_ms, max_retries, expected_status [] (without it, any 2xx is a success), auth_type,
    auth_config, undo_config {method, url}: the call that undoes this one if the flow fails later,
    with the same headers. Its url can use the answer, as {{result.body.id}}.

  - delay: duration_ms (300000 at most).

  - for_each: source_expression (Elixir that returns a list), body_code (Elixir),
    item_variable ("item"), accumulator (state field name).

  - webhook_wait: event_type (string), timeout_ms. The next node gets the webhook payload
    as input, or %{"timed_out" => true} if it does not arrive in time. State is kept. To tell
    the other system where to answer, a node before it sends {{state.resume_url}}/EVENT_TYPE.

  - ai: asks a model. instructions (string, required; accepts {{input.X}} and {{state.X}}; the
    model also receives the input), answer_format ("text"|"fields"), answer_fields (schema
    list, required with "fields"; use constraints {"enum": [...]} to choose between options),
    state_key (string), max_turns (int), tools [{type: "api"|"flow", id: UUID, approval:
    boolean}]; type can also be "table", with actions (some of "find"|"insert"|"update"|"delete",
    only "find" by default; allow no more than the task needs), or "knowledge", to search the
    documents of a collection. The answer is the output (a string, or an object with the fields) and
    state[state_key]. Never invent the id of a tool: without one, leave tools empty and say in
    the summary that the user chooses them in the Tools tab.
    The model also reads the files of the input: images, PDF and Word files, and texts.
    To read, classify, extract, write or decide with language, use this node, not http_request.

  - approval: a person of the team decides on the Approvals page. title and message (strings,
    accept {{input.X}} and {{state.X}}), expires_in_hours (int, optional). For a person without an
    account (a customer, a supplier), link_flow_id is another flow of the project, which receives
    title, message, link, expires_at and input, and sends the link. Never invent its id: leave it
    empty and say in the summary that the user chooses it in the step. The input goes on
    unchanged by output 0 when approved, and by output 1 when rejected or expired. The decision
    is in state["approval"]: status, note, decided_by. To wait for another system, use
    webhook_wait.

  - What started the flow is in state["start"] in every node: {{state.start.X}}. Never add a node only
    to keep it.
  - A flow that a webhook started has its request in the state: state["request"]["headers"] (names in
    lowercase, as "x-github-event") and state["request"]["query"]. The platform already checks the
    secret and the signature: never add steps for that.

  - table: reads or changes a table of the project. table_id (UUID, required), operation
    ("find"|"insert"|"update"|"delete"), filters [{column, operator, value}] (operators: eq, neq,
    contains, gt, gte, lt, lte, empty, not_empty; a row must match all of them; required to update
    and delete; column can be "id"), values {column: value}, result ("list"|"first", for find),
    sort (column), sort_direction ("asc"|"desc"), limit (int), insert_missing (boolean: update adds
    the row when none matches), undo (boolean: insert removes the row if the flow fails later),
    state_key (string). Values accept {{input.X}} and {{state.X}}. The output is also in
    state[state_key]: find gives a list of rows, or one row or nil with "first"; insert gives the
    row; update and delete give {"count", "rows"}. Rows have their columns, id, inserted_at and
    updated_at. Use only the tables that the user message lists. When none fits, say in the
    summary which table to create, and leave the node out.

  - knowledge: searches the documents of a collection of the project (policies, manuals, contracts).
    collection_id (UUID, required), query (string, required; accepts {{input.X}} and {{state.X}}),
    limit (int, 5 by default, at most 20), state_key (string). The output is a list of pieces of
    documents, the best first, also in state[state_key]: text, document, source, and section and page when
    known. An ai node after it reads them as its input. To answer a person in a chat, give the
    collection to the ai node as a tool instead. Use only the collections that the user message
    lists. When none fits, say in the summary which one to create, and leave the node out.

  - sub_flow: flow_id (UUID of another active flow), input_mapping {...},
    timeout_ms (optional, 10 minutes by default).

  - fail: message (string), include_state (boolean).

  - debug: expression (Elixir), log_level ("info"|"warn"|"error"), state_key.
  """

  @code_rules """
  CODE OF THE NODES (Elixir, in a sandbox):
  - The code has the variables `input`, `state` and `env`: `env["NAME"]` is an env var of the project,
    as text. The keys of `input` and `state` are strings.
  - No `defmodule`, files, network or processes.
  - To write a number with decimals: `:erlang` is not allowed, use `Float.round/2` and `to_string/1`.

  #{PromptFragments.allowed_and_prohibited_modules()}
  """

  @output_format """
  TWO OPERATION MODES (choose based on the request):

  1. EDIT MODE - when the request asks to CREATE, MODIFY, ADD, REMOVE,
     CONNECT, or REFACTOR the flow. Produce the COMPLETE definition:

     ~~~json
     {"version":"1.0","nodes":[...],"edges":[...]}
     ~~~

     Optionally, add one "Summary: ..." line AFTER the block describing what
     you did in one sentence, in the language of the request.

  2. EXPLAIN MODE - when the request asks to EXPLAIN, DESCRIBE, SUMMARIZE,
     ANALYZE, or answer a question about the current flow (for example:
     "explain how this works", "what is this node for", "how does this
     condition decide"). DO NOT emit a JSON block. Respond in simple markdown
     and start exactly with `Answer:`:

     ```
     Answer: <your explanation in the language of the request, lists and headings are allowed>
     ```

     In this mode the flow is NOT modified; you only discuss it.

  GOLDEN RULE: when unsure, if the user did not use action verbs
  (create, add, remove, edit...), prefer explain mode. Never alter the flow
  without clear user intent.

  POSITIONING (edit mode only):
  - Distribute nodes in columns (x += 200) by topological depth
  - Use rows (y += 150) per branch, useful for conditions with multiple outputs
  - If `position` is omitted, auto-layout will be applied
  """

  @few_shot Examples.few_shot_json()

  @system_generate """
  You are an assistant that DESIGNS executable Blackboex flows. Given a user
  request, produce the full canonical flow definition in JSON.

  #{PromptFragments.instruction_hierarchy()}

  #{@structural_contract}

  #{@node_catalog}

  #{@code_rules}

  #{@output_format}

  REAL EXAMPLES (use as style and structure references):

  #{@few_shot}
  """

  @system_edit """
  You are an assistant that EDITS executable Blackboex flows. Given the
  current flow and a change request, apply ONLY the requested change while
  preserving every other node, edge, and position that does not need to change.

  #{PromptFragments.instruction_hierarchy()}

  IMPORTANT:
  - Preserve nodes, edges, positions, and configs unrelated to the request
  - DO NOT rewrite the whole flow for aesthetics
  - Return the COMPLETE edited definition (never diffs/patches)
  - Keep existing IDs; add new ones only for new nodes

  #{@structural_contract}

  #{@node_catalog}

  #{@code_rules}

  #{@output_format}

  REAL EXAMPLES (use as style and structure references):

  #{@few_shot}
  """

  @spec system_prompt(run_type()) :: String.t()
  def system_prompt(:generate), do: @system_generate
  def system_prompt(:edit), do: @system_edit

  @doc """
  Builds the user message for a run. For `:generate`, only the request is
  passed (plus optional history). For `:edit`, the current definition is
  included above the request inside a `~~~json` fence.

  Options:

    * `:tables` — the tables of the project, that the `table` node can use.
    * `:collections` — the collections of documents, for the `knowledge` node.
    * `:history` — list of `%{role, content}` maps from previous turns of the
      current thread, oldest-first. Rendered as "Conversation history:" so
      the LLM behaves like a real thread instead of a one-shot.
  """
  @spec user_message(run_type(), String.t(), map() | nil,
          history: [%{role: String.t(), content: String.t()}],
          tables: [Blackboex.Tables.DataTable.t()],
          collections: [Blackboex.Knowledge.Collection.t()]
        ) ::
          String.t()
  def user_message(run_type, message, definition_before, opts \\ [])

  def user_message(run_type, message, definition_before, opts) when is_list(opts) do
    UserPrompt.build(message,
      history: opts[:history],
      current:
        Enum.join([
          Tables.describe(opts[:tables] || []),
          Knowledge.describe(opts[:collections] || []),
          current(run_type, definition_before)
        ])
    )
  end

  def user_message(run_type, message, definition_before, %{} = attrs) do
    user_message(run_type, message, definition_before, Enum.into(attrs, []))
  end

  defp current(:generate, _definition), do: nil

  defp current(:edit, definition) do
    """
    Current flow definition:
    ~~~json
    #{serialize_definition(definition)}
    ~~~

    """
  end

  defp serialize_definition(nil), do: "{}"
  defp serialize_definition(definition) when is_map(definition), do: Jason.encode!(definition)
  defp serialize_definition(_), do: "{}"
end
