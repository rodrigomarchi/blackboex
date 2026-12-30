defmodule BlackboexWeb.Components.Tables.TableDrawers do
  @moduledoc "The panels at the side of the rows of a table: one row, a CSV file, and how to use it."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.ValueField
  import BlackboexWeb.Components.Tables.TableFormat

  @color "bg-accent-teal/15 text-accent-teal"

  attr :table, :map, required: true
  attr :row, :map, default: nil, doc: "nil for a new row"
  attr :values, :map, required: true
  attr :errors, :map, required: true

  @doc "Events: `change_row` and `save_row` with `row`, `close`, and the dialog of `delete_row`."
  @spec row_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def row_drawer(assigns) do
    assigns =
      assign(assigns, color: @color, key: if(assigns.row, do: assigns.row.id, else: "new"))

    ~H"""
    <.drawer
      title={if @row, do: "Row", else: "New row"}
      icon={if @row, do: "hero-pencil-square", else: "hero-plus"}
      icon_class={@color}
      on_close="close"
      body_class="flex flex-col"
      data-role="row-drawer"
    >
      <form
        id={"row-form-#{@key}"}
        phx-change="change_row"
        phx-submit="save_row"
        class="flex min-h-0 flex-1 flex-col"
        novalidate
      >
        <div class="flex-1 space-y-4 p-4">
          <.hint :if={@errors["base"]} tone="error">{@errors["base"]}</.hint>
          <.value_field
            :for={column <- @table.columns}
            id={"row-#{@key}-#{column.name}"}
            name={"row[#{column.name}]"}
            type={column.type}
            label={column_label(column.name)}
            value={@values[column.name]}
            options={column.options}
            required={column.required}
            error={@errors[column.name]}
          >
            <:icon><.type_icon type={column.type} /></:icon>
          </.value_field>
          <dl :if={@row} class="space-y-1 border-t pt-4 text-2xs text-muted-foreground">
            <.fact label="Added">{time(@row.inserted_at)}</.fact>
            <.fact label="Changed">{time(@row.updated_at)}</.fact>
            <.fact label="Id"><code class="select-all font-mono">{@row.id}</code></.fact>
          </dl>
        </div>
        <div class="sticky bottom-0 flex items-center gap-2 border-t bg-card p-4">
          <.button type="submit" variant="primary" class="flex-1" data-testid="row-save">
            {if @row, do: "Save", else: "Add row"}
          </.button>
          <.button
            :if={@row}
            type="button"
            variant="ghost-muted"
            size="icon"
            phx-click="request_confirm"
            phx-value-action="delete_row"
            phx-value-id={@row.id}
            title="Delete row"
            aria-label="Delete row"
            class="hover:text-destructive"
          >
            <.icon name="hero-trash" class="size-4" />
          </.button>
        </div>
      </form>
    </.drawer>
    """
  end

  attr :label, :string, required: true
  slot :inner_block, required: true

  defp fact(assigns) do
    ~H"""
    <div class="flex gap-2">
      <dt class="w-14 shrink-0">{@label}</dt>
      <dd class="min-w-0 truncate">{render_slot(@inner_block)}</dd>
    </div>
    """
  end

  attr :table, :map, required: true
  attr :upload, :any, required: true, doc: "from `allow_upload`"
  attr :error, :string, default: nil

  @doc "Events: `choose_file`, `cancel_file` with `ref`, `import` and `close`."
  @spec import_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def import_drawer(assigns) do
    assigns = assign(assigns, color: @color)

    ~H"""
    <.drawer
      title="Import a CSV file"
      icon="hero-arrow-up-tray"
      icon_class={@color}
      on_close="close"
      data-role="import-drawer"
    >
      <form id="import-form" phx-change="choose_file" phx-submit="import" class="space-y-4">
        <label
          phx-drop-target={@upload.ref}
          class="flex cursor-pointer flex-col items-center gap-2 rounded-lg border border-dashed px-4 py-8 text-center transition-colors hover:border-accent-teal phx-drop-target-active:border-accent-teal"
        >
          <.icon name="hero-document-arrow-up" class="size-8 text-accent-teal" />
          <span class="text-sm font-medium">Drop the file here, or click to choose</span>
          <span class="text-muted-caption">CSV, up to 5 MB</span>
          <.live_file_input upload={@upload} class="sr-only" />
        </label>

        <div :for={entry <- @upload.entries} class="rounded-lg border p-3">
          <div class="flex items-center gap-2 text-sm">
            <.icon name="hero-document-text" class="size-4 shrink-0 text-muted-foreground" />
            <span class="min-w-0 flex-1 truncate" data-role="file-name">{entry.client_name}</span>
            <.button
              type="button"
              variant="ghost-muted"
              size="icon-sm"
              phx-click="cancel_file"
              phx-value-ref={entry.ref}
              title="Remove the file"
              aria-label="Remove the file"
            >
              <.icon name="hero-x-mark" class="size-4" />
            </.button>
          </div>
          <.hint :for={error <- upload_errors(@upload, entry)} tone="error" class="mt-2">
            {upload_error(error)}
          </.hint>
        </div>
        <.hint :for={error <- upload_errors(@upload)} tone="error">{upload_error(error)}</.hint>
        <.hint :if={@error} tone="error">{@error}</.hint>

        <.button type="submit" variant="primary" class="w-full" disabled={@upload.entries == []}>
          Import
        </.button>
      </form>

      <div class="space-y-2 border-t pt-4">
        <p class="text-xs font-medium">The first line has the names of the columns</p>
        <ul class="space-y-1.5">
          <li :for={column <- @table.columns} class="flex items-center gap-2 text-xs">
            <.type_icon type={column.type} />
            <code class="font-mono">{column.name}</code>
            <span class="truncate text-muted-foreground">{rule(column)}</span>
          </li>
        </ul>
        <.hint class="pt-2">If one row is wrong, nothing is imported and you see which one.</.hint>
      </div>
    </.drawer>
    """
  end

  attr :table, :map, required: true
  attr :flows_path, :string, required: true

  @doc "How a flow, an agent and an API use the table, with code of its own columns."
  @spec use_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def use_drawer(assigns) do
    assigns = assign(assigns, color: @color, code: code(assigns.table))

    ~H"""
    <.drawer
      title={"Use #{@table.name}"}
      icon="hero-bolt"
      icon_class={@color}
      on_close="close"
      body_class="p-4 space-y-6"
      data-role="use-drawer"
    >
      <section class="space-y-3">
        <.way icon="hero-arrow-path" color="accent-violet" title="In a flow">
          Add the <strong>Table</strong> step to find, add, change or delete rows.
        </.way>
        <.link_tile navigate={@flows_path} title="Open the flows">
          <:media><.icon name="hero-arrow-path" class="size-4 text-accent-violet" /></:media>
        </.link_tile>
      </section>

      <section>
        <.way icon="hero-sparkles" color="accent-amber" title="With an agent">
          In an <strong>AI</strong> step, turn this table on as a tool. The agent looks for the rows
          that it needs, and you choose if a change waits for approval.
        </.way>
      </section>

      <section class="space-y-3">
        <.way icon="hero-cube" color="accent-blue" title="In the code of an API">
          The code knows the table as <code class="font-mono text-foreground">{@table.slug}</code>.
        </.way>
        <pre
          phx-no-format
          class="overflow-x-auto rounded-lg border bg-muted/30 p-3 font-mono text-xs leading-relaxed"
        >{@code}</pre>
      </section>
    </.drawer>
    """
  end

  attr :icon, :string, required: true
  attr :color, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  defp way(assigns) do
    ~H"""
    <div class="flex gap-3">
      <.icon_badge icon={@icon} color={@color} />
      <div>
        <h3 class="text-sm font-semibold">{@title}</h3>
        <p class="text-muted-caption">{render_slot(@inner_block)}</p>
      </div>
    </div>
    """
  end

  defp code(%{slug: slug, columns: [first | _more]}) do
    value = example(first)

    """
    table_find("#{slug}", %{"#{first.name}" => #{value}})

    table_insert("#{slug}", %{"#{first.name}" => #{value}})

    table_update("#{slug}", id, %{"#{first.name}" => #{value}})\
    """
  end

  defp example(%{type: "number"}), do: "10"
  defp example(%{type: "boolean"}), do: "true"
  defp example(%{type: "json"}), do: "%{}"
  defp example(%{type: "date"}), do: ~s("2026-12-31")
  defp example(%{type: "datetime"}), do: ~s("2026-12-31T18:00:00Z")
  defp example(%{type: "choice", options: [option | _more]}), do: inspect(option)
  defp example(_text), do: ~s("...")

  defp rule(%{type: "choice", options: options}), do: Enum.join(options, ", ")
  defp rule(%{type: "date"}), do: "2026-12-31"
  defp rule(%{type: "datetime"}), do: "2026-12-31T18:00:00Z"
  defp rule(%{type: "boolean"}), do: "true or false"
  defp rule(%{required: true}), do: "required"
  defp rule(_column), do: nil

  defp time(time), do: Calendar.strftime(time, "%b %-d, %Y, %H:%M UTC")

  defp upload_error(:too_large), do: "The file is larger than 5 MB."
  defp upload_error(:not_accepted), do: "Choose a .csv file."
  defp upload_error(:too_many_files), do: "Choose only one file."
  defp upload_error(_other), do: "The file did not arrive. Try again."
end
