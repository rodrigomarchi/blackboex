defmodule Blackboex.PlaygroundAgent.Project do
  @moduledoc """
  What the code of a playground can use of its project, as the model reads it: tables, flows, APIs and the
  names of the env vars, never their values. And how the last run of the code ended.
  """

  alias Blackboex.Apis
  alias Blackboex.Flows
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Playgrounds
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Tables

  @max_output 4_000

  @doc "The tables, the flows that are active, the APIs that are published and the names of the env vars."
  @spec describe(Ecto.UUID.t()) :: String.t()
  def describe(project_id) do
    flows = for %{status: "active"} = flow <- Flows.list_for_project(project_id), do: flow(flow)
    apis = for %{status: "published"} = api <- Apis.list_for_project(project_id), do: api(api)
    names = for env_var <- ProjectEnvVars.list_env_vars(project_id), do: "- #{env_var.name}"

    """
    What the project has, and nothing else exists:
    #{tables(Tables.list(project_id))}
    Active flows, for Api.call_flow:
    #{list(flows)}
    Published APIs, for Api.call_api:
    #{list(apis)}
    Env vars, for env["NAME"]:
    #{list(names)}
    """
    |> PromptFragments.untrusted_data_wrapper("project")
  end

  @doc "How the last run of exactly this code ended, or an empty text."
  @spec last_run(Ecto.UUID.t(), String.t()) :: String.t()
  def last_run(playground_id, code) do
    case Playgrounds.list_executions(playground_id) do
      [%{code_snapshot: ^code, status: status, output: output} | _older]
      when status in ["success", "error"] ->
        output =
          output
          |> PromptSanitizer.sanitize(max_chars: @max_output)
          |> PromptFragments.untrusted_data_wrapper("output")

        "The last run of this code ended with #{status}:\n#{output}"

      _other_code ->
        ""
    end
  end

  defp tables([]), do: "Tables of the project:\n- none"
  defp tables(tables), do: tables |> Tables.describe() |> String.trim()

  defp list([]), do: "- none"
  defp list(lines), do: Enum.join(lines, "\n")

  defp flow(flow) do
    """
    - #{title(flow)}#{about(flow)}
      receives: #{fields(Flows.payload_schema(flow), "any map")}
      answers: #{answer(flow)}\
    """
  end

  defp answer(flow) do
    if Flows.waits_for_answer?(flow) do
      flow
      |> Flows.answer_fields()
      |> Enum.map(&fields(&1, "unknown fields: print them to see"))
      |> Enum.uniq()
      |> Enum.join(", or: ")
    else
      "only execution_id and status_url, because it does not wait for the end"
    end
  end

  defp fields([], nothing), do: nothing

  defp fields(fields, _nothing),
    do: Enum.map_join(fields, ", ", &"#{&1["name"]}#{if &1["type"], do: " (#{&1["type"]})"}")

  defp about(%{description: description}) when description not in [nil, ""],
    do: ": #{PromptSanitizer.sanitize(description, max_chars: 500)}"

  defp about(_nothing), do: ""

  defp api(api) do
    "- #{title(api)}#{if api.requires_auth, do: ", needs its key"}: " <>
      "example of a call #{json(api.example_request)}, and of its answer #{json(api.example_response)}"
  end

  defp title(%{name: name, slug: slug}),
    do: "#{PromptSanitizer.sanitize(name)} (slug \"#{slug}\")"

  defp json(nil), do: "unknown"
  defp json(example), do: example |> Jason.encode!() |> PromptSanitizer.sanitize(max_chars: 1_000)
end
