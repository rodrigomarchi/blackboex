defmodule BlackboexWeb.ComponentHelpers do
  @moduledoc """
  Helpers for the shadcn-style components in `components/ui/`.

  Imported by `use BlackboexWeb.Component`. Adapted from `SaladUI.Helpers`
  0.14 (MIT), which the UI components were originally generated from.
  """

  use Phoenix.Component

  @side_classes %{
    "top" => "bottom-full mb-2",
    "bottom" => "top-full mt-2",
    "left" => "right-full mr-2",
    "right" => "left-full ml-2"
  }

  @horizontal_align_classes %{
    "start" => "left-0",
    "center" => "left-1/2 -translate-x-1/2 slide-in-from-left-1/2",
    "end" => "right-0"
  }

  @vertical_align_classes %{
    "start" => "top-0",
    "center" => "top-1/2 -translate-y-1/2 slide-in-from-top-1/2",
    "end" => "bottom-0"
  }

  # TwMerge only knows the sizes of Tailwind. It takes `text-2xs` for a color, and drops it when
  # another color comes after. A length is what it takes for a size.
  @own_size "text-2xs"
  @known_size "text-[0.625rem]"

  @doc "Joins classes. When two of them conflict, the last one stays. Components call `classes/1`."
  @spec merge_classes(String.t() | list()) :: String.t()
  def merge_classes(input) do
    input
    |> TwMerge.join()
    |> String.replace(@own_size, @known_size)
    |> List.wrap()
    |> TwMerge.merge()
    |> String.replace(@known_size, @own_size)
  end

  @doc "Returns the classes that position floating content on `side`, aligned by `align`."
  @spec side_variant(String.t(), String.t()) :: String.t()
  def side_variant(side, align \\ "center") do
    "#{align_class(side, align)} #{@side_classes[side]}"
  end

  defp align_class(side, align) when side in ["top", "bottom"],
    do: @horizontal_align_classes[align]

  defp align_class(side, align) when side in ["left", "right"],
    do: @vertical_align_classes[align]

  @doc """
  Resolves the classes for `input` from a `%{variants: ..., default_variants: ...}` config.

  Variants missing from `input` fall back to `default_variants`.
  """
  @spec variant_class(map(), map()) :: String.t()
  def variant_class(config, input) do
    defaults = Map.get(config, :default_variants, %{})

    config
    |> Map.get(:variants, %{})
    |> Enum.map(fn {key, options} ->
      value = Map.get(input, key) || Map.get(defaults, key)
      Map.get(options, String.to_existing_atom(value))
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  @doc """
  Renders `tag`, which is either an HTML tag name or a function component.

  All other assigns are forwarded to it. Defaults to a `div`.
  """
  @spec dynamic(map()) :: Phoenix.LiveView.Rendered.t()
  def dynamic(%{tag: component} = assigns) when is_function(component, 1) do
    assigns |> Map.delete(:tag) |> component.()
  end

  def dynamic(assigns) do
    tag_name = assigns[:tag] || "div"

    assigns |> Map.delete(:tag) |> assign(:tag_name, tag_name) |> dynamic_tag()
  end

  @doc """
  Fills `:id`, `:name` and `:value` from a form `:field`, and applies `:"default-value"`.
  """
  @spec prepare_assign(map()) :: map()
  def prepare_assign(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    name = if assigns[:multiple], do: field.name <> "[]", else: field.name

    assigns
    |> assign(:field, nil)
    |> assign(:id, assigns[:id] || field.id)
    |> assign(:name, assigns[:name] || name)
    |> assign(:value, assigns[:value] || field.value)
    |> prepare_assign()
  end

  def prepare_assign(assigns) do
    value =
      if assigns[:value] in [nil, "", []], do: assigns[:"default-value"], else: assigns[:value]

    assign(assigns, :value, value)
  end

  @doc "Builds an inline style from a list of property maps and raw CSS strings."
  @spec style([map() | String.t() | nil]) :: String.t()
  def style(items) when is_list(items) do
    {maps, raw} = Enum.split_with(items, &is_map/1)

    properties =
      maps
      |> Enum.reduce(%{}, &Map.merge(&2, &1))
      |> Enum.map_join("; ", fn {property, value} -> "#{property}: #{value}" end)

    Enum.join([properties <> ";" | Enum.reverse(raw)], "; ")
  end

  @doc "The inline style of an element that can have a fixed height."
  @spec height_style(String.t() | nil, String.t() | nil) :: String.t() | nil
  def height_style(nil, style), do: style
  def height_style(height, style), do: String.trim_trailing("height: #{height}; #{style}")
end
