defmodule Blackboex.CodeGen.HandlerRuntime do
  @moduledoc """
  Functions available to the code of a published API while it runs.

  `env/1` and `validation_errors/1` are imported into the handler and its helper modules. The project env vars
  live in the process that runs the handler: `Sandbox` puts them there before the call.
  The functions of `CodeGen.HandlerTables` are also imported.
  """

  alias Blackboex.CodeGen.HandlerTables
  alias Blackboex.FlowExecutor.EnvResolver

  @env_key {__MODULE__, :env}
  @max_detail_length 500

  @type env :: %{optional(String.t()) => String.t()}

  @doc "Prefixes code with the imports that make `env/1`, `validation_errors/1` and the tables available to every module in it."
  @spec with_import(String.t()) :: String.t()
  def with_import(code) do
    # In one line, so the lines in the errors of the compiler do not change
    "import #{inspect(__MODULE__)}, only: [env: 1, validation_errors: 1], warn: false; " <>
      "import #{inspect(HandlerTables)}, only: #{inspect(HandlerTables.functions())}, warn: false" <>
      "\n\n" <> code
  end

  @doc "Value of a project env var, or `nil` when the project does not define it."
  @spec env(String.t()) :: String.t() | nil
  def env(name) when is_binary(name), do: Map.get(all(), name)

  @doc """
  What is wrong in a changeset, for the answer of an API: each field and its sentences.

      %{quantity: ["must be greater than 0"]}
  """
  @spec validation_errors(Ecto.Changeset.t()) :: map()
  def validation_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      values = Map.new(opts, fn {key, value} -> {to_string(key), value} end)
      Regex.replace(~r/%{(\w+)}/, message, fn _whole, name -> value_text(values[name]) end)
    end)
  end

  defp value_text(value) when is_binary(value), do: value
  defp value_text(value), do: inspect(value)

  @doc "Replaces the env vars visible to the current process."
  @spec put_all(env()) :: :ok
  def put_all(env) when is_map(env) do
    Process.put(@env_key, env)
    :ok
  end

  @doc "Sets one env var for the current process. Available in API tests."
  @spec put_env(String.t(), String.t()) :: :ok
  def put_env(name, value) when is_binary(name) and is_binary(value) do
    put_all(Map.put(all(), name, value))
  end

  @doc "Reads a map field. `CodeGen.ASTHardener` turns `map.key` into this call."
  @spec field(term(), atom()) :: term()
  def field(map, key) do
    case map do
      %{^key => value} -> value
      other -> raise KeyError, key: key, term: other
    end
  end

  @doc "Same as `field/2`, but `nil` has every field: `get_in(map.key)`."
  @spec optional_field(term(), atom()) :: term()
  def optional_field(nil, _key), do: nil
  def optional_field(map, key), do: field(map, key)

  @doc """
  Message of an exception raised by a handler, safe to return to the API caller:
  without env var values and internal module names.
  """
  @spec error_detail(Exception.t()) :: String.t()
  def error_detail(exception), do: exception |> Exception.message() |> sanitize(all())

  @doc "Removes env var values and internal module names from an error message."
  @spec sanitize(String.t(), env()) :: String.t()
  def sanitize(message, env) do
    message
    |> EnvResolver.redact_text(env)
    |> String.replace(~r/Blackboex\.DynamicApi\.Api_[a-f0-9_]+\./, "")
    |> String.replace(~r/Elixir\./, "")
    |> String.slice(0, @max_detail_length)
  end

  defp all, do: Process.get(@env_key, %{})
end
