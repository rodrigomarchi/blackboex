defmodule BlackboexWeb.Components.Shared.DataView do
  @moduledoc """
  Data for people to read: one line for each field of an object, and of an object inside it. A list
  or what is deeper shows as JSON inside its line, and a file as something to open.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.FileChip

  alias Blackboex.Files

  attr :data, :any, required: true
  attr :class, :any, default: nil

  attr :file_path, :any,
    default: nil,
    doc: "the address of a file, by its reference"

  @spec data_view(map()) :: Phoenix.LiveView.Rendered.t()
  def data_view(%{data: %{"file_id" => _id}} = assigns),
    do: ~H|<.value value={@data} file_path={@file_path} />|

  def data_view(%{data: data} = assigns) when is_map(data) and map_size(data) > 0 do
    ~H"""
    <dl class={classes(["divide-y divide-border/60 rounded-lg border bg-muted/20 text-sm", @class])}>
      <div
        :for={{name, value} <- Enum.sort(@data)}
        class="grid gap-x-4 gap-y-0.5 px-3 py-2 sm:grid-cols-[10rem_1fr]"
      >
        <dt class="truncate text-muted-foreground" title={name}>{label(name)}</dt>
        <dd class="min-w-0">
          <.fields :if={object?(value)} data={value} file_path={@file_path} />
          <.value :if={!object?(value)} value={value} file_path={@file_path} />
        </dd>
      </div>
    </dl>
    """
  end

  def data_view(%{data: data} = assigns) when data in [nil, %{}, [], ""], do: ~H""

  def data_view(assigns) do
    ~H"""
    <div class={classes(["rounded-lg border bg-muted/20 px-3 py-2 text-sm", @class])}>
      <.value value={@data} file_path={@file_path} />
    </div>
    """
  end

  attr :data, :map, required: true
  attr :file_path, :any, required: true

  defp fields(assigns) do
    ~H"""
    <dl class="space-y-2">
      <div :for={{name, value} <- Enum.sort(@data)}>
        <dt class="truncate text-xs text-muted-foreground" title={name}>{label(name)}</dt>
        <dd class="min-w-0"><.value value={value} file_path={@file_path} /></dd>
      </div>
    </dl>
    """
  end

  defp object?(%{"file_id" => _id}), do: false
  defp object?(value), do: is_map(value) and value != %{}

  attr :value, :any, required: true
  attr :file_path, :any, required: true

  defp value(%{value: value} = assigns) when is_map(value) or is_list(value) do
    files = Files.references(value)

    # When there is nothing but files, their data says nothing more
    assigns =
      assign(assigns, files: files, only_files?: files != [] and files == List.wrap(value))

    ~H"""
    <pre
      :if={!@only_files?}
      class="max-h-48 overflow-auto whitespace-pre-wrap break-words font-mono text-xs"
    ><%= Jason.encode!(@value, pretty: true) %></pre>
    <.file_chips files={@files} path={@file_path} class={!@only_files? && "mt-2"} />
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
