defmodule BlackboexWeb.Components.Tables.TableFormat do
  @moduledoc "How each type of column looks: its icon, color, name and operators, and its values."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.FileChip

  @types [
    {"text", "Text", "hero-bars-2", "text-accent-sky"},
    {"long_text", "Long text", "hero-bars-3-bottom-left", "text-accent-sky"},
    {"number", "Number", "hero-hashtag", "text-accent-amber"},
    {"boolean", "Yes or no", "hero-check-circle", "text-accent-emerald"},
    {"date", "Date", "hero-calendar", "text-accent-rose"},
    {"datetime", "Date and time", "hero-clock", "text-accent-rose"},
    {"choice", "Choice", "hero-tag", "text-accent-violet"},
    {"file", "File", "hero-paper-clip", "text-accent-emerald"},
    {"json", "JSON", "hero-code-bracket", "text-accent-orange"}
  ]
  # Only the forms have these
  @form_types [
    {"email", "Email", "hero-at-symbol", "text-accent-sky"},
    {"files", "Files", "hero-paper-clip", "text-accent-emerald"},
    {"list", "List, one in each line", "hero-list-bullet", "text-accent-orange"}
  ]
  @by_type Map.new(@types ++ @form_types, fn {type, label, icon, color} ->
             {type, {label, icon, color}}
           end)

  @choice_colors [
    "bg-accent-violet/15 text-accent-violet",
    "bg-accent-sky/15 text-accent-sky",
    "bg-accent-emerald/15 text-accent-emerald",
    "bg-accent-amber/15 text-accent-amber",
    "bg-accent-rose/15 text-accent-rose",
    "bg-accent-cyan/15 text-accent-cyan"
  ]

  @empty [{"is empty", "empty"}, {"has a value", "not_empty"}]
  @same [{"is", "eq"}, {"is not", "neq"}]
  @dates [
    {"after", "gt"},
    {"on or after", "gte"},
    {"before", "lt"},
    {"on or before", "lte"}
  ]
  @numbers [{"greater than", "gt"}, {"at least", "gte"}, {"less than", "lt"}, {"at most", "lte"}]

  @doc "The types as options of a select."
  @spec type_options() :: [{String.t(), String.t()}]
  def type_options, do: for({type, label, _icon, _color} <- @types, do: {label, type})

  @spec type_label(String.t()) :: String.t()
  def type_label(type), do: elem(@by_type[type], 0)

  @doc "Some of the types as options of a select."
  @spec type_options([String.t()]) :: [{String.t(), String.t()}]
  def type_options(types), do: Enum.map(types, &{type_label(&1), &1})

  @doc ~S|"full_name" is "Full name".|
  @spec column_label(String.t()) :: String.t()
  def column_label(name), do: name |> String.replace("_", " ") |> String.capitalize()

  @doc "The operators that make sense for a type, as options of a select."
  @spec operator_options(String.t()) :: [{String.t(), String.t()}]
  def operator_options(type) when type in ~w(text long_text),
    do: @same ++ [{"contains", "contains"} | @empty]

  def operator_options("number"), do: @same ++ @numbers ++ @empty
  def operator_options(type) when type in ~w(date datetime), do: @same ++ @dates ++ @empty
  def operator_options("id"), do: [{"is", "eq"}]
  def operator_options("file"), do: @empty
  def operator_options("json"), do: [{"contains", "contains"} | @empty]
  def operator_options(_boolean_or_choice), do: @same ++ @empty

  attr :type, :string, required: true
  attr :class, :any, default: "size-3.5"

  @spec type_icon(map()) :: Phoenix.LiveView.Rendered.t()
  def type_icon(assigns) do
    {label, icon, color} = @by_type[assigns.type]
    assigns = assign(assigns, label: label, icon: icon, color: color)

    ~H"""
    <span title={@label} class="inline-flex shrink-0">
      <.icon name={@icon} class={classes([@color, @class])} />
    </span>
    """
  end

  attr :columns, :list, required: true
  attr :max, :integer, default: 5

  @doc "The columns in one line: an icon and a name for each."
  @spec column_chips(map()) :: Phoenix.LiveView.Rendered.t()
  def column_chips(assigns) do
    assigns = assign(assigns, :more, length(assigns.columns) - assigns.max)

    ~H"""
    <div class="flex flex-wrap gap-1.5">
      <span
        :for={column <- Enum.take(@columns, @max)}
        class="inline-flex max-w-40 items-center gap-1 rounded border bg-muted/30 px-1.5 py-0.5 text-2xs text-muted-foreground"
      >
        <.type_icon type={column.type} class="size-3" />
        <span class="truncate">{column_label(column.name)}</span>
      </span>
      <span :if={@more > 0} class="px-1 py-0.5 text-2xs text-muted-foreground">+{@more}</span>
    </div>
    """
  end

  attr :columns, :list, required: true
  attr :rows, :list, required: true, doc: "of `Tables.newest_rows/2`"

  @doc "The first columns with some rows, as small as a picture, for the card of a table."
  @spec table_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def table_picture(assigns) do
    assigns = assign(assigns, :columns, Enum.take(assigns.columns, 3))

    ~H"""
    <div class="w-full max-w-72 self-start overflow-hidden rounded-lg border bg-card text-2xs shadow-lg mt-3">
      <div class="grid auto-cols-fr grid-flow-col gap-2 border-b bg-muted/40 px-2.5 py-1.5 font-semibold">
        <span :for={column <- @columns} class="flex min-w-0 items-center gap-1">
          <.type_icon type={column.type} class="size-3" />
          <span class="truncate">{column_label(column.name)}</span>
        </span>
      </div>
      <div
        :for={row <- @rows}
        class="grid auto-cols-fr grid-flow-col gap-2 border-b border-border/50 px-2.5 py-1 text-muted-foreground **:text-2xs"
      >
        <span :for={column <- @columns} class="truncate">
          <.cell column={column} value={row.data[column.name]} />
        </span>
      </div>
      <p :if={@rows == []} class="px-2.5 py-3 text-center text-muted-foreground">No rows yet</p>
    </div>
    """
  end

  attr :column, :map, required: true
  attr :value, :any, required: true

  @doc "A value of a row, as people read it."
  @spec cell(map()) :: Phoenix.LiveView.Rendered.t()
  def cell(%{value: nil} = assigns),
    do: ~H|<span class="text-muted-foreground/40">—</span>|

  def cell(%{column: %{type: "boolean"}} = assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1.5">
      <.icon
        name={if @value, do: "hero-check-circle-mini", else: "hero-minus-circle-mini"}
        class={["size-4", if(@value, do: "text-accent-emerald", else: "text-muted-foreground/50")]}
      />
      {if @value, do: "Yes", else: "No"}
    </span>
    """
  end

  def cell(%{column: %{type: "choice"}} = assigns) do
    assigns = assign(assigns, :color, choice_color(assigns.column.options, assigns.value))
    ~H|<.badge variant="status" class={@color}>{@value}</.badge>|
  end

  def cell(%{value: %{"file_id" => _id}} = assigns),
    do: ~H|<.file_chip file={@value} size="sm" class="max-w-56" />|

  def cell(%{value: [%{"file_id" => _id} | _more]} = assigns),
    do: ~H|<.file_chips files={@value} size="sm" class="flex-nowrap" />|

  def cell(%{column: %{type: "json"}} = assigns),
    do: ~H|<code class="font-mono text-xs text-muted-foreground">{Jason.encode!(@value)}</code>|

  def cell(%{column: %{type: "list"}, value: value} = assigns) when is_list(value),
    do: ~H|{Enum.join(@value, ", ")}|

  def cell(%{column: %{type: "date"}, value: value} = assigns) do
    # An old answer of a form can have a text here
    text =
      case Date.from_iso8601(value) do
        {:ok, date} -> Calendar.strftime(date, "%b %-d, %Y")
        _not_a_date -> value
      end

    assigns = assign(assigns, :text, text)
    ~H|<span class="tabular-nums">{@text}</span>|
  end

  def cell(%{column: %{type: "datetime"}, value: value} = assigns) do
    case DateTime.from_iso8601(value) do
      {:ok, time, _offset} ->
        assigns =
          assign(assigns,
            day: Calendar.strftime(time, "%b %-d, %Y"),
            clock: Calendar.strftime(time, "%H:%M")
          )

        ~H"""
        <span class="tabular-nums" title="In UTC">
          {@day} <span class="text-muted-foreground">{@clock}</span>
        </span>
        """

      _not_a_time ->
        ~H|{@value}|
    end
  end

  def cell(%{column: %{type: "number"}} = assigns),
    do: ~H|<span class="tabular-nums">{to_string(@value)}</span>|

  def cell(%{value: value} = assigns) when is_map(value) or is_list(value),
    do: cell(assign(assigns, :column, %{type: "json"}))

  def cell(assigns), do: ~H|{@value}|

  defp choice_color(options, value) do
    case Enum.find_index(options, &(&1 == value)) do
      nil -> "bg-muted text-muted-foreground"
      index -> Enum.at(@choice_colors, rem(index, length(@choice_colors)))
    end
  end
end
