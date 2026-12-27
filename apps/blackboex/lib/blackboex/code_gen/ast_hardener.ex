defmodule Blackboex.CodeGen.ASTHardener do
  @moduledoc """
  Rewrites `data.field` in user code so that it can only read a map.

  In Elixir, `data.field` calls `data`'s function `field` when `data` is an atom. Atoms
  can come from anywhere, so `m = :os; m.getenv` would return the environment of the
  server. After the rewrite, a value that is not a map raises `KeyError`.
  """

  alias Blackboex.CodeGen.HandlerRuntime

  # Macros that take a path such as `data.a.b`, with their number of arguments
  @path_macros [put_in: 2, update_in: 2, get_and_update_in: 2, pop_in: 1]

  @spec harden(Macro.t()) :: Macro.t()
  # Guards never call functions of a module held in a variable, and accept only map.field
  def harden({:when, meta, args}) when is_list(args) do
    {inputs, [guard]} = Enum.split(args, -1)
    {:when, meta, harden(inputs) ++ [guard]}
  end

  # get_in(data.a.b) stops at the first nil
  def harden({:get_in, _meta, [path]}), do: harden_optional(path)

  # put_in(data.a.b, value) => put_in(data, [Access.key!(:a), Access.key!(:b)], value)
  def harden({macro, meta, [path | args]} = node) when is_atom(macro) do
    with true <- {macro, length(args) + 1} in @path_macros,
         {root, [_ | _] = keys} <- split_path(path, []) do
      {macro, meta, [harden(root), keys | harden(args)]}
    else
      _not_a_path -> harden_node(node)
    end
  end

  def harden({{:., dot, [left, field]}, meta, []} = node) do
    if field_read?(node) do
      {{:., dot, [HandlerRuntime, :field]}, Keyword.delete(meta, :no_parens),
       [harden(left), field]}
    else
      node
    end
  end

  def harden({_form, _meta, _args} = node), do: harden_node(node)
  def harden({left, right}), do: {harden(left), harden(right)}
  def harden(list) when is_list(list), do: Enum.map(list, &harden/1)
  def harden(leaf), do: leaf

  defp harden_node({form, meta, args}), do: {harden(form), meta, harden(args)}

  defp harden_optional({{:., dot, [Access, :get]}, meta, [left, key]}) do
    {{:., dot, [Access, :get]}, meta, [harden_optional(left), harden(key)]}
  end

  defp harden_optional({{:., dot, [left, field]}, meta, []} = node) do
    if field_read?(node) do
      {{:., dot, [HandlerRuntime, :optional_field]}, Keyword.delete(meta, :no_parens),
       [harden_optional(left), field]}
    else
      harden(node)
    end
  end

  defp harden_optional(node), do: harden(node)

  defp split_path({{:., _, [Access, :get]}, _, [left, key]}, keys) do
    split_path(left, [harden(key) | keys])
  end

  defp split_path({{:., dot, [left, field]}, _, []} = node, keys) do
    if field_read?(node),
      do: split_path(left, [{{:., dot, [Access, :key!]}, dot, [field]} | keys]),
      else: {node, keys}
  end

  defp split_path(root, keys), do: {root, keys}

  defp field_read?({{:., _, [{form, _, _}, field]}, meta, []}) when is_atom(field) do
    form not in [:__aliases__, :__MODULE__] and Keyword.get(meta, :no_parens, false)
  end

  defp field_read?(_node), do: false
end
