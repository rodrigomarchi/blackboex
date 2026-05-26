defmodule Blackboex.CodeGen.ASTValidator do
  @moduledoc """
  Validates generated code by walking the AST and checking for dangerous operations.

  Ensures that user-generated code only uses allowed modules and doesn't perform
  dangerous operations like file I/O, system commands, or process manipulation.
  """

  alias Blackboex.LLM.SecurityConfig

  # Kernel functions that must be blocked as bare calls
  @blocked_kernel_functions [
    :spawn,
    :spawn_link,
    :spawn_monitor,
    :exit,
    :throw,
    :send,
    :apply
  ]

  # Specific function calls on allowed modules that must be blocked
  # (prevents runtime module construction bypass)
  @blocked_function_calls %{
    String => [:to_atom, :to_existing_atom],
    Kernel => [:send, :apply, :spawn, :spawn_link, :spawn_monitor, :exit, :throw],
    List => [:to_atom],
    Ecto.Changeset => [:unsafe_validate_unique]
  }

  @max_atoms 1000

  @spec validate(String.t()) :: {:ok, Macro.t()} | {:error, [String.t()]}
  def validate(code) when is_binary(code) do
    atom_counter = :counters.new(1, [:atomics])

    static_atoms_encoder = fn token, _meta ->
      count = :counters.get(atom_counter, 1)

      if count >= @max_atoms do
        {:error, "too many unique atoms (limit: #{@max_atoms})"}
      else
        :counters.add(atom_counter, 1, 1)

        try do
          {:ok, String.to_existing_atom(token)}
        rescue
          ArgumentError ->
            {:ok, String.to_atom(token)}
        end
      end
    end

    case Code.string_to_quoted(code,
           static_atoms_encoder: static_atoms_encoder,
           columns: true
         ) do
      {:ok, ast} ->
        violations = walk(ast, [])

        case violations do
          [] -> {:ok, ast}
          errors -> {:error, Enum.reverse(errors)}
        end

      {:error, {_meta, message, token}} ->
        msg = format_parse_error(message, token)
        {:error, ["parse error: #{msg}"]}
    end
  end

  # Module reference: check if blocked
  defp walk({:__aliases__, _meta, parts} = node, acc) do
    module = Module.concat(parts)

    acc =
      if blocked_elixir_module?(module) do
        ["blocked module: #{inspect(module)}" | acc]
      else
        acc
      end

    walk_children(node, acc)
  end

  # Elixir module function call: Module.func(args)
  defp walk({{:., _meta1, [{:__aliases__, _meta2, parts}, func]}, _meta3, args}, acc) do
    module = Module.concat(parts)

    acc =
      if blocked_elixir_module?(module) do
        ["blocked module: #{inspect(module)}" | acc]
      else
        check_blocked_function_call(acc, module, func)
      end

    walk_list(args, acc)
  end

  # Erlang module call: :erlang.func(args)
  defp walk({{:., _meta1, [erlang_mod, _func]}, _meta2, args}, acc)
       when is_atom(erlang_mod) do
    acc =
      cond do
        blocked_elixir_module?(erlang_mod) ->
          ["blocked module: #{inspect(erlang_mod)}" | acc]

        blocked_erlang_module?(erlang_mod) ->
          ["blocked Erlang module: #{inspect(erlang_mod)}" | acc]

        true ->
          acc
      end

    walk_list(args, acc)
  end

  # Quoted module atom such as :"Elixir.System" may appear as the module atom
  # itself rather than an alias node. Block it before dynamic dispatch can use it.
  defp walk(atom, acc) when is_atom(atom) do
    if blocked_elixir_module?(atom) do
      ["blocked module: #{inspect(atom)}" | acc]
    else
      acc
    end
  end

  # Blocked Kernel functions as bare calls: spawn(...), exit(...), etc.
  defp walk({func, _meta, args}, acc)
       when is_atom(func) and is_list(args) and func in @blocked_kernel_functions do
    ["blocked function: #{func}/#{length(args)} is not allowed" | walk_list(args, acc)]
  end

  # receive block
  defp walk({:receive, _meta, _args} = node, acc) do
    ["blocked construct: receive is not allowed" | walk_children(node, acc)]
  end

  # import of dangerous module
  defp walk({:import, _meta, args} = node, acc) do
    acc = check_import(args, acc)
    walk_children(node, acc)
  end

  # require of dangerous module
  defp walk({:require, _meta, args} = node, acc) do
    acc = check_require(args, acc)
    walk_children(node, acc)
  end

  # Generic 3-tuple AST node
  defp walk({_form, _meta, children} = _node, acc) when is_list(children) do
    walk_list(children, acc)
  end

  # 2-tuple (keyword pairs, etc.)
  defp walk({left, right}, acc) do
    acc = walk(left, acc)
    walk(right, acc)
  end

  # Lists
  defp walk(list, acc) when is_list(list) do
    walk_list(list, acc)
  end

  # Leaf nodes (numbers, strings, non-module atoms)
  defp walk(_leaf, acc), do: acc

  defp walk_children({_form, _meta, children}, acc) when is_list(children) do
    walk_list(children, acc)
  end

  defp walk_children(_node, acc), do: acc

  defp walk_list(list, acc) when is_list(list) do
    Enum.reduce(list, acc, &walk/2)
  end

  defp walk_list(_not_list, acc), do: acc

  defp check_import([{:__aliases__, _meta, parts} | _rest], acc) do
    module = Module.concat(parts)

    if blocked_elixir_module?(module) do
      ["blocked import: import #{inspect(module)} is not allowed" | acc]
    else
      acc
    end
  end

  defp check_import(_args, acc), do: acc

  defp check_require([{:__aliases__, _meta, parts} | _rest], acc) do
    module = Module.concat(parts)

    if blocked_elixir_module?(module) do
      ["blocked require: require #{inspect(module)} is not allowed" | acc]
    else
      acc
    end
  end

  defp check_require(_args, acc), do: acc

  defp check_blocked_function_call(acc, module, func) do
    blocked_fns = Map.get(@blocked_function_calls, module, [])

    if func in blocked_fns do
      ["blocked function: #{inspect(module)}.#{func} is not allowed" | acc]
    else
      acc
    end
  end

  defp blocked_elixir_module?(module) when is_atom(module) do
    module in prohibited_elixir_modules()
  end

  defp blocked_erlang_module?(module) when is_atom(module) do
    module in prohibited_erlang_modules()
  end

  defp prohibited_elixir_modules do
    SecurityConfig.prohibited_modules()
    |> Enum.reject(&String.starts_with?(&1, ":"))
    |> Enum.map(&Module.concat(String.split(&1, ".")))
  end

  defp prohibited_erlang_modules do
    SecurityConfig.prohibited_modules()
    |> Enum.filter(&String.starts_with?(&1, ":"))
    |> Enum.map(fn ":" <> module -> String.to_atom(module) end)
  end

  # Safely format parse error messages — Code.string_to_quoted can return
  # tuples like {"unexpected reserved word: ", ""} instead of plain strings.
  @spec format_parse_error(term(), term()) :: String.t()
  defp format_parse_error(message, token) when is_binary(message) and is_binary(token) do
    "#{message}#{token}"
  end

  defp format_parse_error({msg, extra}, token) when is_binary(msg) do
    format_parse_error("#{msg}#{extra}", token)
  end

  defp format_parse_error(message, token) do
    "#{inspect(message)}#{inspect(token)}"
  end
end
