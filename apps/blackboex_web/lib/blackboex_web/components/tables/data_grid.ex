defmodule BlackboexWeb.Components.Tables.DataGrid do
  @moduledoc """
  The rows of a table of the project, with the look of each type of column. Without `sort_path`
  and `row_path` it is only a picture, for example the preview of a table that does not exist yet.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Tables.TableFormat

  attr :id, :string, required: true

  attr :columns, :list,
    required: true,
    doc: "columns of a table, or maps like them with a `:label`"

  attr :rows, :list, required: true, doc: "maps with `:id` and `:data`"
  attr :selected, :string, default: nil, doc: "id of the row that is open"
  attr :sort, :any, default: nil, doc: "`{:asc | :desc, column}`"
  attr :sort_path, :any, default: nil, doc: "receives the name of a column"
  attr :row_path, :any, default: nil, doc: "receives a row"
  attr :class, :any, default: nil

  slot :lead, doc: "a column before the others, that receives the row" do
    attr :label, :string
  end

  @spec data_grid(map()) :: Phoenix.LiveView.Rendered.t()
  def data_grid(assigns) do
    ~H"""
    <div class={classes(["overflow-auto", @class])}>
      <table id={@id} class="w-full border-separate border-spacing-0 text-sm">
        <thead>
          <tr>
            <th
              :for={lead <- @lead}
              class="sticky top-0 z-10 border-b bg-card px-4 py-2.5 text-left text-xs font-medium text-muted-foreground"
            >
              {lead.label}
            </th>
            <th
              :for={column <- @columns}
              aria-sort={aria_sort(@sort, column.name)}
              class={[
                "sticky top-0 z-10 border-b bg-card px-4 py-2.5 text-xs font-medium text-muted-foreground",
                if(column.type == "number", do: "text-right", else: "text-left")
              ]}
            >
              <.maybe_link
                patch={@sort_path && @sort_path.(column.name)}
                class="inline-flex max-w-60 items-center gap-1.5 whitespace-nowrap"
              >
                <.type_icon type={column.type} />
                <span class="truncate">{Map.get(column, :label) || column_label(column.name)}</span>
                <span :if={column.required} class="text-destructive" title="Required">*</span>
                <.icon
                  :if={sort_icon(@sort, column.name)}
                  name={sort_icon(@sort, column.name)}
                  class="size-3"
                />
              </.maybe_link>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={row <- @rows}
            data-role="table-row"
            data-id={row.id}
            aria-selected={@row_path && to_string(row.id == @selected)}
            class={[
              @row_path && "relative hover:bg-muted/40",
              row.id == @selected && "bg-primary/10 hover:bg-primary/10"
            ]}
          >
            <td
              :for={lead <- @lead}
              class="whitespace-nowrap border-b border-border/60 px-4 py-2.5 text-xs text-muted-foreground"
            >
              {render_slot(lead, row)}
            </td>
            <td
              :for={{column, index} <- Enum.with_index(@columns)}
              class={[
                "max-w-xs truncate border-b border-border/60 px-4 py-2.5",
                column.type == "number" && "text-right",
                index == 0 && "font-medium"
              ]}
            >
              <%!-- The link of the first cell covers the row. A file has its own link --%>
              <.link
                :if={@row_path && index == 0 && column.type in ~w(file files)}
                patch={@row_path.(row)}
                class="absolute inset-0"
              >
                <span class="sr-only">Open the row</span>
              </.link>
              <.cell
                :if={column.type in ~w(file files)}
                column={column}
                value={row.data[column.name]}
              />
              <.maybe_link
                :if={column.type not in ~w(file files)}
                patch={if index == 0, do: @row_path && @row_path.(row)}
                class={@row_path && index == 0 && "after:absolute after:inset-0"}
              >
                <.cell column={column} value={row.data[column.name]} />
              </.maybe_link>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  attr :patch, :string, required: true
  attr :class, :any, required: true
  slot :inner_block, required: true

  defp maybe_link(%{patch: nil} = assigns),
    do: ~H|<span class={@class}>{render_slot(@inner_block)}</span>|

  defp maybe_link(assigns) do
    ~H"""
    <.link patch={@patch} class={[@class, "hover:text-foreground"]}>{render_slot(@inner_block)}</.link>
    """
  end

  defp aria_sort({:asc, name}, name), do: "ascending"
  defp aria_sort({:desc, name}, name), do: "descending"
  defp aria_sort(_sort, _name), do: nil

  defp sort_icon({:asc, name}, name), do: "hero-arrow-up-micro"
  defp sort_icon({:desc, name}, name), do: "hero-arrow-down-micro"
  defp sort_icon(_sort, _name), do: nil
end
