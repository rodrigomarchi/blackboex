defmodule BlackboexWeb.Components.Shared.DataView do
  @moduledoc """
  Data for people to read: one line for each field of an object, and of the objects and the lists
  inside it. Only what is very deep shows as JSON, and a file as something to open.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.Shared.LocalTime

  alias Blackboex.Files

  # After these levels, lines inside lines are harder to read than JSON
  @max_depth 3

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
          <.value value={value} file_path={@file_path} />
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

  attr :value, :any, required: true
  attr :file_path, :any, required: true
  attr :depth, :integer, default: 1

  defp value(%{value: %{"file_id" => _id}} = assigns),
    do: ~H|<.file_chips files={[@value]} path={@file_path} />|

  defp value(%{value: value, depth: depth} = assigns)
       when is_map(value) and value != %{} and depth < @max_depth do
    ~H"""
    <dl class="space-y-2">
      <div :for={{name, value} <- Enum.sort(@value)}>
        <dt class="truncate text-xs text-muted-foreground" title={name}>{label(name)}</dt>
        <dd class="min-w-0"><.value value={value} file_path={@file_path} depth={@depth + 1} /></dd>
      </div>
    </dl>
    """
  end

  defp value(%{value: [_first | _others] = value, depth: depth} = assigns)
       when depth < @max_depth do
    assigns =
      assign(assigns,
        only_files?: Files.references(value) == value,
        groups?: Enum.any?(value, &(is_map(&1) or is_list(&1)))
      )

    ~H"""
    <.file_chips :if={@only_files?} files={@value} path={@file_path} />
    <ul
      :if={!@only_files?}
      class={["max-h-96 overflow-auto", if(@groups?, do: "space-y-2", else: "space-y-0.5")]}
    >
      <li :for={item <- @value} class={@groups? && "border-l-2 border-border pl-3"}>
        <.value value={item} file_path={@file_path} depth={@depth + 1} />
      </li>
    </ul>
    """
  end

  defp value(%{value: value} = assigns) when value in [%{}, []],
    do: ~H|<span class="text-muted-foreground">—</span>|

  defp value(%{value: value} = assigns) when is_map(value) or is_list(value) do
    ~H"""
    <pre class="max-h-48 overflow-auto whitespace-pre-wrap break-words font-mono text-xs"><%= Jason.encode!(@value, pretty: true) %></pre>
    <.file_chips files={Files.references(@value)} path={@file_path} class="mt-2" />
    """
  end

  defp value(%{value: value} = assigns) when value in [nil, ""],
    do: ~H|<span class="text-muted-foreground">—</span>|

  defp value(%{value: value} = assigns) when is_boolean(value),
    do: ~H|{if @value, do: "Yes", else: "No"}|

  # The time that flows and tables give, such as `2027-01-02T13:55:00Z`
  defp value(%{value: <<_date::binary-size(10), "T", _rest::binary>> = value} = assigns) do
    case DateTime.from_iso8601(value) do
      {:ok, at, _offset} ->
        # The same value can be many times in a page
        assigns = assign(assigns, at: at, id: "time-#{System.unique_integer([:positive])}")
        ~H|<.local_time id={@id} at={@at} />|

      {:error, _not_a_time} ->
        ~H|<span class="whitespace-pre-wrap break-words">{@value}</span>|
    end
  end

  defp value(assigns),
    do: ~H|<span class="whitespace-pre-wrap break-words">{to_string(@value)}</span>|

  defp label(name), do: name |> to_string() |> String.replace("_", " ") |> String.capitalize()
end
