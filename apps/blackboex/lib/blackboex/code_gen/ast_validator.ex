defmodule Blackboex.CodeGen.ASTValidator do
  @moduledoc """
  Decides which user code may run. Every path that compiles or evaluates code written by
  users or by AI goes through `validate/2` and runs the AST that it returns.

  It is an allowlist: a module, an Erlang function or a compile hook that
  `Blackboex.LLM.SecurityConfig` does not list is rejected. Code cannot call a module
  held in a variable either, because its value is only known while the code runs.

  `data.field` is the exception that syntax cannot settle: when `data` is an atom, Elixir
  calls a function with that name. `CodeGen.ASTHardener` rewrites it to a plain map read,
  so run the returned AST and never the original text.
  """

  alias Blackboex.CodeGen.ASTHardener
  alias Blackboex.LLM.SecurityConfig

  @max_atoms 1000

  # Module attributes that make the compiler call functions or change how it compiles.
  @blocked_attributes [
    :after_compile,
    :after_verify,
    :before_compile,
    :compile,
    :external_resource,
    :on_definition,
    :on_load
  ]

  @reserved_namespaces [:"Elixir", :Blackboex, :BlackboexWeb]

  @typedoc """
  - `:allowed_modules` - replaces `SecurityConfig.allowed_modules/0`
  - `:modules` - names of modules defined in other files of the same code
  - `:defmodule` - whether the code can define modules (default `true`)
  - `:inside_module` - whether the code is the body of a module (default `false`)
  """
  @type option ::
          {:allowed_modules, [String.t()]}
          | {:modules, [String.t()]}
          | {:defmodule, boolean()}
          | {:inside_module, boolean()}

  @spec validate(String.t(), [option()]) :: {:ok, Macro.t()} | {:error, [String.t()]}
  def validate(code, opts \\ []) when is_binary(code) do
    with {:ok, ast} <- parse(code) do
      case ast |> walk(context(ast, opts), []) |> Enum.reverse() |> Enum.uniq() do
        [] -> {:ok, ASTHardener.harden(ast)}
        violations -> {:error, violations}
      end
    end
  end

  @doc "Names of the modules that the code defines, both short and nested (`A.B`)."
  @spec defined_modules(String.t()) :: [String.t()]
  def defined_modules(code) when is_binary(code) do
    case parse(code) do
      {:ok, ast} -> definitions(ast, [])
      {:error, _reasons} -> []
    end
  end

  # ── Parsing ────────────────────────────────────────────────

  defp parse(code) do
    counter = :counters.new(1, [:atomics])

    case Code.string_to_quoted(code,
           static_atoms_encoder: &encode_atom(&1, &2, counter),
           columns: true
         ) do
      {:ok, ast} ->
        {:ok, ast}

      {:error, {_meta, message, token}} ->
        {:error, ["parse error: #{text(message)}#{text(token)}"]}
    end
  end

  # Atoms are never garbage collected, so one source can only create a limited number.
  defp encode_atom(token, _meta, counter) do
    if :counters.get(counter, 1) >= @max_atoms do
      {:error, "too many unique atoms (limit: #{@max_atoms})"}
    else
      :counters.add(counter, 1, 1)
      {:ok, String.to_atom(token)}
    end
  end

  # The parser returns some messages as `{before, after}` instead of a string.
  defp text({before, rest}), do: "#{text(before)}#{text(rest)}"
  defp text(message), do: message

  # ── Names known before the walk ────────────────────────────

  defp context(ast, opts) do
    allowed = Keyword.get_lazy(opts, :allowed_modules, &SecurityConfig.allowed_modules/0)
    imported = ast |> collect(&imported_module/1) |> Enum.map(&name/1)
    blocked = SecurityConfig.blocked_functions()

    %{
      allowed: MapSet.new(allowed ++ SecurityConfig.exception_modules()),
      erlang: SecurityConfig.allowed_erlang_functions(),
      blocked: blocked,
      blocked_local: ["Kernel" | imported] |> Enum.flat_map(&Map.get(blocked, &1, [])),
      local: MapSet.new(definitions(ast, []) ++ Keyword.get(opts, :modules, [])),
      aliases: ast |> collect(&aliases/1) |> Enum.group_by(&elem(&1, 0), &elem(&1, 1)),
      defmodule: Keyword.get(opts, :defmodule, true),
      inside_module: Keyword.get(opts, :inside_module, false)
    }
  end

  defp collect(ast, fun) do
    ast |> Macro.prewalker() |> Enum.flat_map(fun)
  end

  defp imported_module({:import, _, [{:__aliases__, _, parts} | _]}), do: [parts]
  defp imported_module(_node), do: []

  # `alias A.B` => [{:B, [:A, :B]}]
  defp aliases({directive, _, [target | opts]}) when directive in [:alias, :require] do
    for {:__aliases__, _, parts} <- targets(target), Enum.all?(parts, &is_atom/1) do
      {alias_as(opts) || List.last(parts), parts}
    end
  end

  defp aliases(_node), do: []

  defp targets({{:., _, [{:__aliases__, _, base}, :{}]}, _, leaves}) do
    Enum.map(leaves, fn
      {:__aliases__, meta, parts} -> {:__aliases__, meta, base ++ parts}
      other -> other
    end)
  end

  defp targets(target), do: [target]

  defp alias_as([[{:as, {:__aliases__, _, [name]}} | _]]), do: name
  defp alias_as(_opts), do: nil

  defp definitions({:defmodule, _, [{:__aliases__, _, parts} | body]}, parent) do
    if Enum.all?(parts, &is_atom/1) do
      full = parent ++ parts
      Enum.uniq([name(parts), name(full) | definitions(body, full)])
    else
      []
    end
  end

  defp definitions({form, _, args}, parent), do: definitions([form, args], parent)
  defp definitions({left, right}, parent), do: definitions([left, right], parent)

  defp definitions(list, parent) when is_list(list),
    do: Enum.flat_map(list, &definitions(&1, parent))

  defp definitions(_leaf, _parent), do: []

  # ── Walk ───────────────────────────────────────────────────

  defp walk({:defmodule, _, [target | body]}, ctx, acc) do
    acc = check_definition(target, ctx, acc)
    walk(body, %{ctx | inside_module: true}, acc)
  end

  defp walk({directive, _, [target | opts]}, ctx, acc)
       when directive in [:alias, :import, :require, :use] do
    acc =
      Enum.reduce(targets(target), acc, fn
        {:__aliases__, _, parts}, acc -> check_reference(parts, ctx, acc, "#{directive} ")
        _other, acc -> ["blocked #{directive}: only a module name is allowed" | acc]
      end)

    check_directive_options(opts, ctx, acc)
  end

  defp walk({:@, _, [{attribute, _, args}]}, ctx, acc) when is_atom(attribute) do
    acc =
      if attribute in @blocked_attributes and is_list(args),
        do: ["blocked attribute: @#{attribute} is not allowed" | acc],
        else: acc

    walk(args, ctx, acc)
  end

  # &name/arity: here the name looks like a variable
  defp walk({:&, _, [{:/, _, [{fun, _, scope}, arity]}]}, ctx, acc)
       when is_atom(fun) and is_atom(scope) and is_integer(arity) do
    check_local_call(fun, arity, ctx, acc)
  end

  defp walk({:&, _, [{:/, _, [{{:., _, [left, fun]}, _, []}, arity]}]}, ctx, acc)
       when is_atom(fun) and is_integer(arity) do
    check_remote_call(left, fun, ctx, acc)
  end

  defp walk({:__aliases__, _, parts}, ctx, acc), do: check_reference(parts, ctx, acc)

  # "text #{value}" calls Kernel.to_string/1 behind the scenes
  defp walk({{:., _, [Kernel, :to_string]}, _, args}, ctx, acc), do: walk(args, ctx, acc)

  # data.field
  defp walk({{:., _, [left, _field]}, meta, []}, ctx, acc)
       when is_tuple(left) and elem(left, 0) not in [:__aliases__, :__MODULE__] do
    if meta[:no_parens],
      do: walk(left, ctx, acc),
      else: walk(left, ctx, [dynamic_call() | acc])
  end

  defp walk({{:., _, [left, fun]}, _, args}, ctx, acc) do
    walk(args, ctx, check_remote_call(left, fun, ctx, acc))
  end

  defp walk({fun, _, args}, ctx, acc) when is_atom(fun) and is_list(args) do
    walk(args, ctx, check_local_call(fun, length(args), ctx, acc))
  end

  defp walk({form, _, args}, ctx, acc), do: walk(args, ctx, walk(form, ctx, acc))
  defp walk({left, right}, ctx, acc), do: walk(right, ctx, walk(left, ctx, acc))
  defp walk(list, ctx, acc) when is_list(list), do: Enum.reduce(list, acc, &walk(&1, ctx, &2))

  # A module can also be written as an atom: :"Elixir.File"
  defp walk(atom, ctx, acc) when is_atom(atom) do
    case Atom.to_string(atom) do
      "Elixir." <> name -> check_name(name, ctx, acc, "")
      _other -> acc
    end
  end

  defp walk(_leaf, _ctx, acc), do: acc

  # ── Checks ─────────────────────────────────────────────────

  defp check_directive_options([[{:as, {:__aliases__, _, [as]}} | rest]], ctx, acc) do
    acc =
      if hidden_module?(Atom.to_string(as), ctx),
        do: ["blocked alias: the name #{as} already belongs to another module" | acc],
        else: acc

    walk(rest, ctx, acc)
  end

  defp check_directive_options(opts, ctx, acc), do: walk(opts, ctx, acc)

  defp check_definition(_target, %{defmodule: false}, acc) do
    ["defmodule is not allowed here" | acc]
  end

  defp check_definition({:__aliases__, _, [first | _] = parts}, _ctx, acc) do
    cond do
      not Enum.all?(parts, &is_atom/1) ->
        ["blocked module definition: use a fixed name" | acc]

      first in @reserved_namespaces or existing_module?(name(parts)) ->
        ["blocked module definition: the name #{name(parts)} is already in use" | acc]

      true ->
        acc
    end
  end

  defp check_definition(_target, _ctx, acc) do
    ["blocked module definition: use a fixed name" | acc]
  end

  defp check_reference(parts, ctx, acc, prefix \\ "")

  # __MODULE__.Helper is inside the user's own namespace
  defp check_reference([{:__MODULE__, _, _} | rest], %{inside_module: true}, acc, _prefix)
       when rest != [] do
    if Enum.all?(rest, &is_atom/1), do: acc, else: [dynamic_call() | acc]
  end

  defp check_reference(parts, ctx, acc, prefix) do
    if Enum.all?(parts, &is_atom/1),
      do: check_name(name(parts), ctx, acc, prefix),
      else: [dynamic_call() | acc]
  end

  defp check_name(name, ctx, acc, prefix) do
    if Enum.any?(resolve(name, ctx), &(&1 in ctx.allowed or &1 in ctx.local)) and
         not hidden_module?(name, ctx),
       do: acc,
       else: ["blocked module: #{prefix}#{name} is not allowed" | acc]
  end

  # An alias or a nested module only counts inside its scope. Outside of it the same name
  # would reach the real module, so that name must not exist.
  defp hidden_module?(name, ctx), do: name not in ctx.allowed and existing_module?(name)

  defp check_remote_call({:__aliases__, _, parts} = left, fun, ctx, acc) do
    acc = walk(left, ctx, acc)

    if Enum.all?(parts, &is_atom/1),
      do: check_function(name(parts), fun, ctx, acc),
      else: acc
  end

  defp check_remote_call({:__MODULE__, _, _}, _fun, %{inside_module: true}, acc), do: acc

  defp check_remote_call(module, fun, ctx, acc) when is_atom(module) do
    case Atom.to_string(module) do
      "Elixir." <> name -> check_function(name, fun, ctx, check_name(name, ctx, acc, ""))
      _erlang -> check_erlang(module, fun, ctx, acc)
    end
  end

  defp check_remote_call(left, _fun, ctx, acc), do: walk(left, ctx, [dynamic_call() | acc])

  defp check_function(name, fun, ctx, acc) do
    if Enum.any?(resolve(name, ctx), &(fun in Map.get(ctx.blocked, &1, []))),
      do: ["blocked function: #{name}.#{fun} is not allowed" | acc],
      else: acc
  end

  defp check_erlang(module, fun, ctx, acc) do
    case ctx.erlang do
      %{^module => :all} ->
        acc

      %{^module => functions} ->
        if fun in functions,
          do: acc,
          else: ["blocked function: #{inspect(module)}.#{fun} is not allowed" | acc]

      _not_listed ->
        ["blocked Erlang module: #{inspect(module)} is not allowed" | acc]
    end
  end

  defp check_local_call(fun, arity, ctx, acc) do
    if fun in ctx.blocked_local,
      do: ["blocked function: #{fun}/#{arity} is not allowed" | acc],
      else: acc
  end

  defp dynamic_call do
    "blocked dynamic call: call a module by its name, and read map fields without parentheses"
  end

  # ── Names ──────────────────────────────────────────────────

  # The name as written and, when it starts with an alias, the module it stands for
  defp resolve(name, ctx) do
    [first | rest] = String.split(name, ".")

    expanded =
      for {as, targets} <- ctx.aliases, Atom.to_string(as) == first, target <- targets do
        Enum.join([name(target) | rest], ".")
      end

    [name | expanded]
  end

  defp name(parts), do: Enum.map_join(parts, ".", &to_name/1)

  defp to_name(part) when is_atom(part), do: Atom.to_string(part)
  defp to_name(part), do: Macro.to_string(part)

  # Looks at the files of the installed applications. Modules compiled from user code
  # have no file, so they never make a name unavailable.
  defp existing_module?(name) do
    :code.where_is_file(~c"Elixir.#{name}.beam") != :non_existing
  end
end
