defmodule Blackboex.ProjectEnvVars.Uses do
  @moduledoc "What in a project reads its env vars. Found in the code, so a name that code builds is not here."

  alias Blackboex.Apis
  alias Blackboex.Flows
  alias Blackboex.Playgrounds
  alias Blackboex.Repo

  # `{{env.NAME}}` in the fields of a flow, `env("NAME")` in an API, `env["NAME"]` in the rest
  @read ~r/\{\{\s*env\.(\w+)\s*\}\}|\benv\(\s*"(\w+)"|\benv\[\s*"(\w+)"/

  @type kind :: :flows | :apis | :playgrounds
  @type use_of :: %{kind: kind(), thing: struct()}

  @doc "The names of the env vars that some code, or any value with code inside, reads."
  @spec names(term()) :: [String.t()]
  def names(text) when is_binary(text) do
    @read
    |> Regex.scan(text, capture: :all_but_first)
    |> Enum.map(&List.last/1)
    |> Enum.uniq()
  end

  def names(%{} = map) when not is_struct(map), do: map |> Map.values() |> names()
  def names(list) when is_list(list), do: list |> Enum.flat_map(&names/1) |> Enum.uniq()
  def names(_other), do: []

  @doc "Who reads each env var of a project, by its name."
  @spec by_name(Ecto.UUID.t()) :: %{String.t() => [use_of()]}
  def by_name(project_id) do
    flows = for flow <- Flows.list_for_project(project_id), do: {:flows, flow, flow.definition}

    apis =
      for api <- project_id |> Apis.list_for_project() |> Repo.preload(:files),
          do: {:apis, api, Enum.map(api.files, & &1.content)}

    playgrounds =
      for playground <- Playgrounds.list_for_project(project_id),
          do: {:playgrounds, playground, playground.code}

    uses =
      for {kind, thing, code} <- flows ++ apis ++ playgrounds,
          name <- names(code),
          do: {name, %{kind: kind, thing: thing}}

    Enum.group_by(uses, &elem(&1, 0), &elem(&1, 1))
  end
end
