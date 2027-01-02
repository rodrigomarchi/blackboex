defmodule BlackboexWeb.FlowLive.QualityHelpers do
  @moduledoc "What the pages of the quality of a flow share."

  alias Blackboex.Accounts.Scope
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias BlackboexWeb.FlowLive.EditHelpers

  @doc "A flow of the project, or `nil`."
  @spec find_flow(Scope.t(), String.t()) :: Flow.t() | nil
  def find_flow(scope, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> Flows.get_project_flow(scope.project.id, id)
      :error -> nil
    end
  end

  @doc "The names of the steps, and of the tools of its AI, by key and in order."
  @spec steps(Flow.t()) :: [{String.t(), String.t()}]
  def steps(flow) do
    tools = for %{step: step} = tool when step != nil <- FlowExecutor.outside(flow), do: tool

    nodes =
      for %{"type" => type, "id" => id} = node <- flow.definition["nodes"] || [],
          type != "start",
          do: {EditHelpers.step_name(node), id}

    nodes ++ Enum.map(tools, &{"#{&1.step}: #{&1.name}", &1.key})
  end

  @spec names(Flow.t()) :: %{String.t() => String.t()}
  def names(flow), do: Map.new(steps(flow), fn {name, key} -> {key, name} end)

  @doc "The fields that the flow answers with, to suggest them."
  @spec answer_fields(Flow.t()) :: [String.t()]
  def answer_fields(flow) do
    for %{"type" => "end", "data" => data} <- flow.definition["nodes"] || [],
        %{"name" => name} <- data["response_schema"] || [],
        uniq: true,
        do: name
  end
end
