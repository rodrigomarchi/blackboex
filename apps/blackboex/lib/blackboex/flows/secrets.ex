defmodule Blackboex.Flows.Secrets do
  @moduledoc """
  Takes the secrets out of what leaves a project.

  A secret that a person wrote in a step becomes `{{env.CALL_CRM_TOKEN}}`, with the name of the
  step, so the flow works again when that variable exists. The value of a variable of the project
  that is written anywhere becomes the name of the variable.
  """

  alias Blackboex.FlowExecutor.EnvResolver

  @auth_fields ~w(token password key_value)
  @secret_name ~r/auth|token|secret|passw|cookie|api[-_]?key|access[-_]?key|signature/i
  @scheme ~r/^\s*((?:Bearer|Basic|Token)\s+)?(.*)$/is
  # Shorter values are words such as "true", and not secrets
  @min_length 8

  @doc "`env` has the values of the project. The same secret gets the same name in every flow."
  @spec hide([map()], %{String.t() => String.t()}) :: [map()]
  def hide(definitions, env) do
    {definitions, _names} =
      Enum.map_reduce(definitions, %{}, fn definition, names ->
        definition |> EnvResolver.redact(env) |> hide_definition(names)
      end)

    definitions
  end

  @doc "The same for the code of an API, where a variable is `env(\"NAME\")`."
  @spec hide_code(String.t(), %{String.t() => String.t()}) :: String.t()
  def hide_code(code, env) do
    env
    |> Enum.filter(fn {_name, value} -> byte_size(value) >= @min_length end)
    |> Enum.sort_by(fn {_name, value} -> -byte_size(value) end)
    |> Enum.reduce(code, fn {name, value}, code ->
      String.replace(code, value, "\#{env(\"#{name}\")}")
    end)
  end

  defp hide_definition(%{"nodes" => nodes} = definition, names) do
    {nodes, names} = Enum.map_reduce(nodes, names, &hide_node/2)
    {%{definition | "nodes" => nodes}, names}
  end

  defp hide_definition(definition, names), do: {definition, names}

  defp hide_node(%{"type" => "http_request", "data" => data} = node, names) do
    step = data["name"] || node["id"]
    {data, names} = hide_request(data, step, names)
    {%{node | "data" => data}, names}
  end

  defp hide_node(node, names), do: {node, names}

  # What a step sends to undo itself is a request too
  defp hide_request(request, step, names) do
    Enum.map_reduce(request, names, fn
      {"auth_config", %{} = auth}, names ->
        hide_fields("auth_config", auth, step, names, &(&1 in @auth_fields))

      {"headers", %{} = headers}, names ->
        hide_fields("headers", headers, step, names, &(&1 =~ @secret_name))

      {"url", url}, names when is_binary(url) ->
        hide_url(url, step, names)

      {"undo_config", %{} = undo}, names ->
        {undo, names} = hide_request(undo, step, names)
        {{"undo_config", undo}, names}

      field, names ->
        {field, names}
    end)
    |> then(fn {fields, names} -> {Map.new(fields), names} end)
  end

  defp hide_fields(field, values, step, names, secret?) do
    {values, names} =
      Enum.map_reduce(values, names, fn {name, value}, names ->
        if is_binary(value) and secret?.(name) do
          [_all, scheme, secret] = Regex.run(@scheme, value)
          {secret, names} = hide_value(secret, "#{step} #{name}", names)
          {{name, scheme <> secret}, names}
        else
          {{name, value}, names}
        end
      end)

    {{field, Map.new(values)}, names}
  end

  defp hide_url(url, step, names) do
    {parts, names} =
      ~r/[?&][^=&]+=[^&]*/
      |> Regex.split(url, include_captures: true)
      |> Enum.map_reduce(names, fn part, names ->
        with [_all, start, name, value] <- Regex.run(~r/^([?&]([^=&]+)=)(.*)$/s, part),
             true <- name =~ @secret_name do
          {value, names} = hide_value(value, "#{step} #{name}", names)
          {start <> value, names}
        else
          _not_a_secret -> {part, names}
        end
      end)

    {{"url", Enum.join(parts)}, names}
  end

  # What is only a placeholder is not a secret
  defp hide_value(value, label, names) do
    if String.trim(String.replace(value, ~r/\{\{.*?\}\}/s, "")) == "" do
      {value, names}
    else
      names = Map.put_new_lazy(names, value, fn -> free_name(label, Map.values(names)) end)
      {"{{env.#{names[value]}}}", names}
    end
  end

  defp free_name(label, taken) do
    name = label |> String.upcase() |> String.replace(~r/[^A-Z0-9]+/, "_") |> String.trim("_")
    name = if name =~ ~r/^[A-Z]/, do: name, else: "STEP_#{name}"

    [name]
    |> Stream.concat(Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{name}_#{&1}"))
    |> Enum.find(&(&1 not in taken))
  end
end
