defmodule BlackboexWeb.Components.Tables.ColumnEditor do
  @moduledoc """
  The columns of a table inside its `<.form>`: name, type, options and rules of each one. Events:
  `on_add`, `on_remove` with `index`, `on_move` with `index` and `to`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.FormField
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.Components.UI.InlineInput

  attr :form, :any, required: true
  attr :on_add, :string, default: "add_column"
  attr :on_remove, :string, default: "remove_column"
  attr :on_move, :string, default: "move_column"

  @spec column_editor(map()) :: Phoenix.LiveView.Rendered.t()
  def column_editor(assigns) do
    assigns = assign(assigns, :last, length(assigns.form[:columns].value) - 1)

    ~H"""
    <div>
      <ul class="divide-y rounded-lg border" data-role="columns">
        <.inputs_for :let={column} field={@form[:columns]} skip_persistent_id>
          <li class="flex items-start gap-3 px-3 py-3" data-role="column">
            <div class="flex flex-col pt-0.5">
              <.move
                index={column.index}
                to={column.index - 1}
                disabled={column.index == 0}
                event={@on_move}
              />
              <.move
                index={column.index}
                to={column.index + 1}
                disabled={column.index == @last}
                event={@on_move}
              />
            </div>
            <div class="grid min-w-0 flex-1 gap-x-3 gap-y-1 sm:grid-cols-[1fr_11rem]">
              <.input
                field={column[:name]}
                placeholder="Name, such as email"
                aria-label="Name of the column"
                autocomplete="off"
                phx-debounce="blur"
                phx-mounted={column.index > 0 && column[:name].value in [nil, ""] && JS.focus()}
              />
              <div class="flex items-start gap-2">
                <span class="mt-2.5"><.type_icon type={column[:type].value} class="size-4" /></span>
                <div class="flex-1">
                  <.input
                    field={column[:type]}
                    type="select"
                    options={type_options()}
                    aria-label="Type of the column"
                  />
                </div>
              </div>
              <div :if={column[:type].value == "choice"} class="sm:col-span-2">
                <.inline_input
                  id={column[:options].id}
                  name={column[:options].name}
                  value={options_text(column[:options].value)}
                  placeholder="Options, with a comma between them"
                  aria-label="Options"
                  autocomplete="off"
                  phx-debounce="blur"
                />
                <.hint
                  :for={{message, _opts} <- shown_errors(column[:options])}
                  tone="error"
                  class="mt-1.5"
                >
                  Options: {message}
                </.hint>
              </div>
              <div class="flex gap-4 sm:col-span-2">
                <.input field={column[:required]} type="checkbox" label="Required" />
                <.input
                  :if={column[:type].value not in ~w(json boolean)}
                  field={column[:unique]}
                  type="checkbox"
                  label="No repeated values"
                />
              </div>
            </div>
            <.button
              type="button"
              variant="ghost-muted"
              size="icon-sm"
              phx-click={@on_remove}
              phx-value-index={column.index}
              disabled={@last == 0}
              title="Remove the column"
              aria-label="Remove the column"
              class="mt-1.5 hover:text-destructive"
            >
              <.icon name="hero-trash" class="size-4" />
            </.button>
          </li>
        </.inputs_for>
      </ul>
      <.button type="button" variant="outline" size="sm" class="mt-3" phx-click={@on_add}>
        <.icon name="hero-plus" class="size-4" /> Add column
      </.button>
    </div>
    """
  end

  attr :index, :integer, required: true
  attr :to, :integer, required: true
  attr :disabled, :boolean, required: true
  attr :event, :string, required: true

  defp move(assigns) do
    assigns = assign(assigns, :up, assigns.to < assigns.index)

    ~H"""
    <.button
      type="button"
      variant="ghost-muted"
      size="icon-xs"
      phx-click={@event}
      phx-value-index={@index}
      phx-value-to={@to}
      disabled={@disabled}
      title={if @up, do: "Move up", else: "Move down"}
      aria-label={if @up, do: "Move up", else: "Move down"}
    >
      <.icon name={if @up, do: "hero-chevron-up", else: "hero-chevron-down"} class="size-4" />
    </.button>
    """
  end

  defp options_text(options) when is_list(options), do: Enum.join(options, ", ")
  defp options_text(options), do: options

  defp shown_errors(field) do
    if field.form.source.action || Phoenix.Component.used_input?(field),
      do: field.errors,
      else: []
  end
end
