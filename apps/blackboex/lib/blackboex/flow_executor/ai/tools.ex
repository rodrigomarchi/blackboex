defmodule Blackboex.FlowExecutor.Ai.Tools do
  @moduledoc """
  The APIs, flows, tables and collections of documents that an AI node can use.

  Each one becomes a tool for the model, with a name, a description and the shape of its
  arguments. The failure of a tool is an answer for the model, which decides what to do.

  A table is one tool with the `actions` that the node allows: only `find` when it says nothing.
  Only the ones that change it can need a person. A search in documents never does.
  """

  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.FlowExecutions.NodeStep
  alias Blackboex.FlowExecutor.ChildFlow
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Table
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.JsonSchema
  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Collection
  alias Blackboex.Tables
  alias Blackboex.Tables.DataTable

  # Some providers refuse names longer than 64 characters
  @name_length 58
  # Rows that a model reads in one call
  @max_rows 100
  # Pieces of documents that one search gives
  @max_pieces 6

  @type tool :: %{
          name: String.t(),
          target: Api.t() | Flow.t() | DataTable.t() | Collection.t(),
          target_type: String.t(),
          actions: [String.t()],
          needs_approval: boolean()
        }

  @doc "What a node can allow in a table."
  @spec table_actions() :: [String.t()]
  def table_actions, do: ~w(find insert update delete)

  @doc "Finds the tools of a node. They must be in the project of the flow."
  @spec load([map()], Node.context()) :: {:ok, [tool()]} | {:error, String.t()}
  def load(specs, context) do
    tools = existing(specs, context.project_id)

    if length(tools) == length(specs),
      do: {:ok, tools},
      else: {:error, "a tool of this node no longer exists in the project"}
  end

  @doc "The tools of a node that are in the project."
  @spec existing([map()], Ecto.UUID.t()) :: [tool()]
  def existing(specs, project_id),
    do: for(spec <- specs, target = find(spec, project_id), do: tool(spec, target))

  @doc """
  Whether a call changes or reaches something outside the flow. To read a table or the documents
  does not. Without arguments, whether the tool can do it.
  """
  @spec outside?(tool(), map() | nil) :: boolean()
  def outside?(%{target: %Collection{}}, _arguments), do: false
  def outside?(%{target: %DataTable{}, actions: actions}, nil), do: actions != ["find"]
  def outside?(%{target: %DataTable{}}, arguments), do: arguments["action"] != "find"
  def outside?(_api_or_flow, _arguments), do: true

  @spec definition(tool()) :: ReqLLM.Tool.t()
  def definition(%{name: name} = tool) do
    # Only the steps of the node run tools, so the callback is never called
    ReqLLM.Tool.new!(
      name: name,
      description: description(tool),
      parameter_schema: parameters(tool),
      callback: fn _arguments -> {:error, :not_used} end
    )
  end

  @doc "Runs the call of a step."
  @spec run(tool(), NodeStep.t(), Node.context()) ::
          {:ok, term()} | {:error, String.t()} | {:wait, map()}
  def run(%{target: %Flow{} = flow}, step, context) do
    key = "#{context.node_id}:#{step.position}"
    ChildFlow.run(flow, step.arguments, context, key, ChildFlow.timeout_ms())
  end

  def run(%{target: %Api{} = api}, step, _context) do
    with {:ok, {method, path, params}} <- request(api, step.arguments) do
      case Apis.call(api, method, path, params) do
        {:ok, %{status: status, body: body}} when status < 400 -> {:ok, body}
        {:ok, %{status: status, body: body}} -> {:error, "HTTP #{status}: #{Jason.encode!(body)}"}
        {:error, :compilation_failed} -> {:error, "the code of this API does not compile"}
        {:error, :shutting_down} -> {:error, "the server is stopping"}
      end
    end
  end

  def run(%{target: %DataTable{} = table, actions: actions}, step, context) do
    arguments = step.arguments

    options = [
      table_id: table.id,
      operation: arguments["action"],
      filters: arguments["filters"] || [],
      values: arguments["values"] || %{},
      sort: arguments["sort"],
      sort_direction: arguments["sort_direction"],
      limit: min(arguments["limit"] || 20, @max_rows),
      state_key: "table"
    ]

    # Each call adds its own row, and the same one when it is repeated
    context = %{context | node_execution_id: "#{context.node_execution_id}:#{step.position}"}

    with :ok <- check_action(arguments, actions),
         {:ok, %{output: output}} <- Table.run(%{input: %{}, state: %{}}, context, options),
         do: {:ok, output}
  end

  def run(%{target: %Collection{} = collection}, step, context) do
    case step.arguments["query"] do
      query when is_binary(query) and query != "" ->
        pieces = Knowledge.search(collection, query, @max_pieces, context)
        {:ok, Enum.map(pieces, &Knowledge.hit_map/1)}

      _no_text ->
        {:error, "query must be a text"}
    end
  end

  @doc "Whether a person must decide before this call."
  @spec needs_approval?(tool(), map()) :: boolean()
  def needs_approval?(%{target: %DataTable{}} = tool, arguments),
    do: tool.needs_approval and arguments["action"] in (tool.actions -- ["find"])

  def needs_approval?(%{target: %Collection{}}, _arguments), do: false
  def needs_approval?(tool, _arguments), do: tool.needs_approval

  @doc "What a person reads before this call happens."
  @spec question(tool(), map()) :: String.t()
  def question(%{target: %DataTable{name: name}}, arguments) do
    case arguments["action"] do
      "insert" -> "Add a row to #{name}"
      "update" -> "Change rows of #{name}"
      "delete" -> "Delete rows of #{name}"
    end
  end

  def question(%{target: %Flow{name: name}}, _arguments), do: "Run #{name}"
  def question(%{target: %{name: name}}, _arguments), do: "Call #{name}"

  # ── Private ──────────────────────────────────────────────────

  defp find(%{"type" => "api", "id" => id}, project_id),
    do: Apis.get_project_api(project_id, id)

  defp find(%{"type" => "flow", "id" => id}, project_id),
    do: Flows.get_project_flow(project_id, id)

  defp find(%{"type" => "table", "id" => id}, project_id), do: Tables.get(project_id, id)

  defp find(%{"type" => "knowledge", "id" => id}, project_id),
    do: Knowledge.get(project_id, id)

  defp tool(%{"type" => type} = spec, target) do
    slug = String.replace(target.slug, ~r/[^a-zA-Z0-9_]/, "_")

    %{
      # The end of a slug is what makes it unique
      name:
        "#{type}_#{String.slice(slug, max(String.length(slug) - @name_length, 0), @name_length)}",
      target: target,
      target_type: type,
      actions: spec["actions"] || ["find"],
      needs_approval: spec["approval"] == true
    }
  end

  defp description(%{target: %Api{} = api}) do
    example =
      if api.example_request not in [nil, %{}],
        do: "Example of arguments: #{Jason.encode!(api.example_request)}"

    join([api.name, api.description, example])
  end

  defp description(%{target: %Flow{} = flow}), do: join([flow.name, flow.description])

  defp description(%{target: %DataTable{} = table, actions: actions}) do
    join([
      "The table #{table.name} of the project. You can #{Enum.join(actions, ", ")} rows. " <>
        "Find gives the newest first, unless you sort. A filter compares letters, not meaning: " <>
        "a word in another language, or another word for the same thing, finds nothing.",
      table.description,
      if("update" in actions or "delete" in actions,
        do:
          "Update and delete need filters, and apply to every row that matches all of them. " <>
            "To point at one row, filter by id."
      )
    ])
  end

  defp description(%{target: %Collection{} = collection}) do
    join([
      "Searches the documents of #{collection.name}, and gives the pieces that answer a question.",
      collection.description,
      language(collection),
      "Search again with other words when the pieces do not answer it."
    ])
  end

  # By words, a question in another language finds nothing
  defp language(%{language: "simple"}), do: nil

  defp language(%{language: language}),
    do: "The documents are in #{String.capitalize(language)}: ask in this language."

  defp join(texts) do
    texts |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join("\n") |> String.slice(0, 4_000)
  end

  defp parameters(%{target: %Flow{} = flow}),
    do: flow |> Flow.payload_schema() |> JsonSchema.from_fields()

  defp parameters(%{target: %DataTable{columns: columns}, actions: actions}) do
    names = Enum.map(columns, & &1.name)

    %{
      "type" => "object",
      "properties" => %{
        "action" => %{"type" => "string", "enum" => actions},
        "values" => %{
          "type" => "object",
          "description" => "The values of the row, for insert and update",
          "properties" => Map.new(columns, &{&1.name, column(&1)})
        },
        "filters" => %{
          "type" => "array",
          "description" => "Which rows, for find, update and delete",
          "items" => %{
            "type" => "object",
            "properties" => %{
              "column" => %{"type" => "string", "enum" => ["id" | names]},
              "operator" => %{"type" => "string", "enum" => Tables.operators()},
              "value" => %{"type" => "string"}
            },
            "required" => ["column", "operator"]
          }
        },
        "sort" => %{"type" => "string", "enum" => names ++ ~w(inserted_at updated_at)},
        "sort_direction" => %{"type" => "string", "enum" => ~w(asc desc)},
        "limit" => %{"type" => "integer", "description" => "At most #{@max_rows}"}
      },
      "required" => ["action"]
    }
  end

  defp parameters(%{target: %Collection{}}) do
    %{
      "type" => "object",
      "properties" => %{
        "query" => %{
          "type" => "string",
          "description" =>
            "What to look for: a complete question, in the language of the documents"
        }
      },
      "required" => ["query"]
    }
  end

  defp parameters(%{target: %Api{template_type: "crud"} = api}) do
    %{
      "type" => "object",
      "properties" => %{
        "action" => %{"type" => "string", "enum" => ~w(list get create update delete)},
        "id" => %{"type" => "string", "description" => "The item, for get, update and delete"},
        "data" =>
          Map.put(
            JsonSchema.from_params(api.param_schema),
            "description",
            "The fields for create and update, or the filters for list"
          )
      },
      "required" => ["action"]
    }
  end

  defp parameters(%{target: %Api{} = api}), do: JsonSchema.from_params(api.param_schema)

  @formats %{
    "date" => "A date, such as 2026-12-31",
    "datetime" => "A date with time, such as 2026-12-31T18:00:00Z"
  }

  defp column(%{type: "number"}), do: %{"type" => "number"}
  defp column(%{type: "boolean"}), do: %{"type" => "boolean"}
  defp column(%{type: "file"}), do: JsonSchema.file()
  defp column(%{type: "json"}), do: %{"type" => "object"}
  defp column(%{type: "choice", options: options}), do: %{"type" => "string", "enum" => options}

  defp column(%{type: type}) when is_map_key(@formats, type),
    do: %{"type" => "string", "description" => @formats[type]}

  defp column(_text), do: %{"type" => "string"}

  # The model writes the arguments, so they can have any shape
  defp check_action(arguments, actions) do
    checks = [
      {"action", &(&1 in actions), "one of: #{Enum.join(actions, ", ")}"},
      {"filters", &objects?/1, "a list of objects with column, operator and value"},
      {"values", &is_map/1, "an object"},
      {"limit", &(is_integer(&1) and &1 > 0), "a positive number"}
    ]

    Enum.find_value(checks, :ok, fn {name, valid?, rule} ->
      if (name == "action" or arguments[name] != nil) and not valid?.(arguments[name]),
        do: {:error, "#{name} must be #{rule}"}
    end)
  end

  defp objects?(list), do: is_list(list) and Enum.all?(list, &is_map/1)

  defp request(%Api{template_type: "crud"}, arguments) do
    data = if is_map(arguments["data"]), do: arguments["data"], else: %{}

    case {arguments["action"], arguments["id"]} do
      {"list", _id} -> {:ok, {"GET", [], data}}
      {"create", _id} -> {:ok, {"POST", [], data}}
      {action, id} when id in [nil, ""] -> {:error, "the action #{inspect(action)} needs an id"}
      {"get", id} -> {:ok, {"GET", [to_string(id)], data}}
      {"update", id} -> {:ok, {"PUT", [to_string(id)], data}}
      {"delete", id} -> {:ok, {"DELETE", [to_string(id)], %{}}}
      {action, _id} -> {:error, "unknown action #{inspect(action)}"}
    end
  end

  defp request(_api, arguments), do: {:ok, {"POST", [], arguments}}
end
