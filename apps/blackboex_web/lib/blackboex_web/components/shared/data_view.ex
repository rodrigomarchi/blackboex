defmodule BlackboexWeb.Components.Shared.DataView do
  @moduledoc """
  Data for people to read: one line for each field of an object. A list or a nested object
  shows as JSON inside its line.
  """
  use BlackboexWeb.Component

  attr :data, :any, required: true
  attr :class, :any, default: nil

  @spec data_view(map()) :: Phoenix.LiveView.Rendered.t()
  def data_view(%{data: data} = assigns) when is_map(data) and map_size(data) > 0 do
    ~H"""
    <dl class={classes(["divide-y divide-border/60 rounded-lg border bg-muted/20 text-sm", @class])}>
      <div
        :for={{name, value} <- Enum.sort(@data)}
        class="grid gap-x-4 gap-y-0.5 px-3 py-2 sm:grid-cols-[10rem_1fr]"
      >
        <dt class="truncate text-muted-foreground" title={name}>{label(name)}</dt>
        <dd class="min-w-0"><.value value={value} /></dd>
      </div>
    </dl>
    """
  end

  def data_view(%{data: data} = assigns) when data in [nil, %{}, [], ""], do: ~H""

  def data_view(assigns) do
    ~H"""
    <div class={classes(["rounded-lg border bg-muted/20 px-3 py-2 text-sm", @class])}>
      <.value value={@data} />
    </div>
    """
  end

  attr :value, :any, required: true

  defp value(%{value: value} = assigns) when is_map(value) or is_list(value) do
    ~H"""
    <pre class="max-h-48 overflow-auto whitespace-pre-wrap break-words font-mono text-xs"><%= Jason.encode!(@value, pretty: true) %></pre>
    """
  end

  defp value(%{value: value} = assigns) when value in [nil, ""],
    do: ~H|<span class="text-muted-foreground">—</span>|

  defp value(%{value: value} = assigns) when is_boolean(value),
    do: ~H|{if @value, do: "Yes", else: "No"}|

  defp value(assigns),
    do: ~H|<span class="whitespace-pre-wrap break-words">{to_string(@value)}</span>|

  defp label(name), do: name |> to_string() |> String.replace("_", " ") |> String.capitalize()
end
