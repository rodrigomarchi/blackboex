defmodule Blackboex.FlowExecutor.EnvResolver do
  @moduledoc """
  Resolves the `{{env.NAME}}` placeholders of a flow definition map, with the plaintext values of
  the project (`Blackboex.ProjectEnvVars`).

  Works with plain maps (BlackboexFlow definition format), not ParsedFlow
  structs — placeholder substitution happens AFTER validation but BEFORE
  parsing, so downstream node steps never see raw placeholders.

  ## Redaction

  `redact/2` replaces env values back with their `{{env.NAME}}` placeholder
  before persisting execution outputs. Only values with `byte_size >= 8`
  are considered for redaction so trivial values like `"1"`, `"true"`, or
  `"GET"` don't mangle unrelated output text. Real secrets (API keys,
  tokens, signatures) all comfortably clear that threshold.
  """

  alias Blackboex.ProjectEnvVars

  @env_pattern ~r/\{\{env\.([a-zA-Z0-9_]+)\}\}/

  # Minimum byte length for a value to be redacted. Values below this limit
  # (`"1"`, `"true"`, `"GET"`, short booleans / enums) would corrupt
  # unrelated output if we replaced them blindly. Real secrets are always
  # well above 8 bytes.
  @redact_min_length 8

  @doc """
  Walks all string values in a flow definition map, finds every match of
  `{{env.NAME}}`, and replaces them with the plaintext
  value stored in `ProjectEnvVars` under the given project.

  Returns `{:ok, resolved_definition}` when every referenced env var exists,
  or `{:error, {:missing_env, name}}` at the first missing name (fail-fast).
  """
  @spec resolve(map(), Ecto.UUID.t() | nil) ::
          {:ok, map()} | {:error, {:missing_env, String.t()}}
  def resolve(definition, project_id) do
    env_names = names(definition)

    case fetch_env_values(env_names, project_id) do
      {:ok, env_map} -> {:ok, replace_env(definition, env_map)}
      {:error, _} = error -> error
    end
  end

  @doc """
  Given a map of name→value pairs, replaces occurrences of those values back
  to `{{env.NAME}}` placeholders. Used before somebody reads an execution
  (`FlowExecutions.hide_secrets/1`) and in the errors that are saved.

  Values shorter than 8 bytes are **not** redacted — values like `"1"`,
  `"true"`, or `"GET"` collide with legitimate output fragments and their
  blanket replacement causes more confusion than it prevents. Secrets in
  practice always clear that threshold.
  """
  @spec redact(term(), %{optional(String.t()) => String.t()}) :: term()
  def redact(definition, env_values) do
    deep_map_strings(definition, &redact_text(&1, env_values))
  end

  @doc "Same as `redact/2` for a single string."
  @spec redact_text(String.t(), %{optional(String.t()) => String.t()}) :: String.t()
  def redact_text(text, env_values) when is_binary(text) do
    env_values
    |> Enum.filter(fn {_name, value} ->
      is_binary(value) and byte_size(value) >= @redact_min_length
    end)
    |> Enum.flat_map(fn {name, value} -> [{name, value}, {name, escaped(value)}] end)
    # Longest first, so a value contained in another one does not leave part of it
    |> Enum.sort_by(fn {_name, value} -> -byte_size(value) end)
    |> Enum.reduce(text, fn {name, value}, acc ->
      String.replace(acc, value, "{{env.#{name}}}")
    end)
  end

  # Inside of a JSON or of an inspected text, a quote or a new line has another form
  defp escaped(value), do: value |> Jason.encode!() |> String.slice(1..-2//1)

  @doc "The names of the variables that the definition uses."
  @spec names(map()) :: [String.t()]
  def names(definition) do
    definition
    |> collect_strings([])
    |> Enum.flat_map(fn str ->
      @env_pattern
      |> Regex.scan(str, capture: :all_but_first)
      |> List.flatten()
    end)
    |> Enum.uniq()
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp collect_strings(value, acc) when is_binary(value), do: [value | acc]

  defp collect_strings(value, acc) when is_map(value) do
    Enum.reduce(value, acc, fn {_k, v}, a -> collect_strings(v, a) end)
  end

  defp collect_strings(value, acc) when is_list(value) do
    Enum.reduce(value, acc, fn item, a -> collect_strings(item, a) end)
  end

  defp collect_strings(_value, acc), do: acc

  defp fetch_env_values([], _project_id), do: {:ok, %{}}

  defp fetch_env_values(names, project_id) do
    runtime_map = ProjectEnvVars.load_runtime_map(project_id)

    Enum.reduce_while(names, {:ok, %{}}, fn name, {:ok, acc} ->
      case Map.fetch(runtime_map, name) do
        {:ok, value} -> {:cont, {:ok, Map.put(acc, name, value)}}
        :error -> {:halt, {:error, {:missing_env, name}}}
      end
    end)
  end

  defp replace_env(definition, env_map) do
    deep_map_strings(definition, fn str ->
      Regex.replace(@env_pattern, str, fn _full, name ->
        Map.get(env_map, name, "{{env.#{name}}}")
      end)
    end)
  end

  defp deep_map_strings(value, fun) when is_binary(value), do: fun.(value)

  defp deep_map_strings(value, fun) when is_map(value) do
    Map.new(value, fn {k, v} -> {k, deep_map_strings(v, fun)} end)
  end

  defp deep_map_strings(value, fun) when is_list(value) do
    Enum.map(value, fn item -> deep_map_strings(item, fun) end)
  end

  defp deep_map_strings(value, _fun), do: value
end
