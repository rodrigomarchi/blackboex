defmodule Blackboex.FlowExecutor.Ai.Tools do
  @moduledoc """
  The APIs and flows that an AI node can use.

  Each one becomes a tool for the model, with a name, a description and the shape of its
  arguments. The failure of a tool is an answer for the model, which decides what to do.
  """

  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.FlowExecutions.NodeStep
  alias Blackboex.FlowExecutor.ChildFlow
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.JsonSchema

  # Some providers refuse names longer than 64 characters
  @name_length 58
  @flow_timeout_ms 120_000

  @type tool :: %{
          name: String.t(),
          target: Api.t() | Flow.t(),
          target_type: String.t(),
          needs_approval: boolean()
        }

  @doc "Finds the tools of a node. They must be in the project of the flow."
  @spec load([map()], Node.context()) :: {:ok, [tool()]} | {:error, String.t()}
  def load(specs, context) do
    tools = for spec <- specs, target = find(spec, context), do: tool(spec, target)

    if length(tools) == length(specs),
      do: {:ok, tools},
      else: {:error, "a tool of this node no longer exists in the project"}
  end

  @spec definition(tool()) :: ReqLLM.Tool.t()
  def definition(%{name: name, target: target}) do
    # Only the steps of the node run tools, so the callback is never called
    ReqLLM.Tool.new!(
      name: name,
      description: description(target),
      parameter_schema: parameters(target),
      callback: fn _arguments -> {:error, :not_used} end
    )
  end

  @doc "Runs the call of a step."
  @spec run(tool(), NodeStep.t(), Node.context()) ::
          {:ok, term()} | {:error, String.t()} | {:wait, map()}
  def run(%{target: %Flow{} = flow}, step, context) do
    key = "#{context.node_id}:#{step.position}"
    ChildFlow.run(flow, step.arguments, context, key, @flow_timeout_ms)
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

  # ── Private ──────────────────────────────────────────────────

  defp find(%{"type" => "api", "id" => id}, context),
    do: in_project(Apis.get_api(context.organization_id, id), context)

  defp find(%{"type" => "flow", "id" => id}, context),
    do: in_project(Flows.get_flow(context.organization_id, id), context)

  defp in_project(%{project_id: id} = target, %{project_id: id}), do: target
  defp in_project(_missing_or_other, _context), do: nil

  defp tool(%{"type" => type} = spec, target) do
    slug = String.replace(target.slug, ~r/[^a-zA-Z0-9_]/, "_")

    %{
      # The end of a slug is what makes it unique
      name:
        "#{type}_#{String.slice(slug, max(String.length(slug) - @name_length, 0), @name_length)}",
      target: target,
      target_type: type,
      needs_approval: spec["approval"] == true
    }
  end

  defp description(%Api{} = api) do
    example =
      if api.example_request not in [nil, %{}],
        do: "Example of arguments: #{Jason.encode!(api.example_request)}"

    join([api.name, api.description, example])
  end

  defp description(%Flow{} = flow), do: join([flow.name, flow.description])

  defp join(texts) do
    texts |> Enum.reject(&(&1 in [nil, ""])) |> Enum.join("\n") |> String.slice(0, 4_000)
  end

  defp parameters(%Flow{definition: definition}) do
    start = Enum.find(definition["nodes"] || [], &(&1["type"] == "start"))
    JsonSchema.from_fields(start["data"]["payload_schema"])
  end

  defp parameters(%Api{template_type: "crud"} = api) do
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

  defp parameters(%Api{} = api), do: JsonSchema.from_params(api.param_schema)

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
