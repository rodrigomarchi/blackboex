defmodule BlackboexWeb.Components.Interfaces.FormFieldEditor do
  @moduledoc """
  How each field of a form looks: its label, its type, its help and if the form asks for it.
  Which fields exist comes from the Start step of the flow. Goes inside the form of the page.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect

  attr :fields, :list, required: true, doc: "from `Interfaces.fields/1`"
  attr :name, :string, required: true, doc: "of the inputs: `form[fields]`"

  @spec form_field_editor(map()) :: Phoenix.LiveView.Rendered.t()
  def form_field_editor(assigns) do
    ~H"""
    <ul class="divide-y rounded-lg border" data-role="form-fields">
      <li
        :for={{field, index} <- Enum.with_index(@fields)}
        class={["space-y-2 px-3 py-3", field.hidden && "opacity-60"]}
        data-field={field.name}
      >
        <input type="hidden" name={"#{@name}[#{index}][name]"} value={field.name} />
        <div class="flex items-center gap-2 text-2xs text-muted-foreground">
          <.type_icon type={field.type} />
          <code class="truncate font-mono">{field.name}</code>
          <span :if={field.required} class="ml-auto">Required</span>
          <label :if={!field.required} class="ml-auto flex cursor-pointer items-center gap-1.5">
            <input type="hidden" name={"#{@name}[#{index}][hidden]"} value="true" />
            <input
              type="checkbox"
              name={"#{@name}[#{index}][hidden]"}
              value="false"
              checked={!field.hidden}
              class="size-3.5 accent-primary"
            /> Ask for it
          </label>
        </div>
        <div :if={!field.hidden} class="grid gap-2 sm:grid-cols-[1fr_10rem]">
          <.inline_input
            name={"#{@name}[#{index}][label]"}
            value={field.label}
            maxlength="200"
            aria-label={"Label of #{field.name}"}
            phx-debounce="200"
          />
          <.inline_select
            :if={length(field.types) > 1}
            name={"#{@name}[#{index}][type]"}
            value={field.type}
            options={type_options(field.types)}
            aria-label={"Type of #{field.name}"}
          />
          <p
            :if={length(field.types) == 1}
            class="flex items-center rounded-lg bg-muted/30 px-3 text-sm text-muted-foreground"
          >
            <input type="hidden" name={"#{@name}[#{index}][type]"} value={field.type} />
            {type_label(field.type)}
          </p>
          <.inline_input
            name={"#{@name}[#{index}][help]"}
            value={field.help}
            maxlength="500"
            placeholder="Help under the field, if it needs one"
            aria-label={"Help of #{field.name}"}
            class="text-xs sm:col-span-2"
            phx-debounce="200"
          />
        </div>
        <div :if={field.hidden} class="hidden">
          <input type="hidden" name={"#{@name}[#{index}][label]"} value={field.label} />
          <input type="hidden" name={"#{@name}[#{index}][type]"} value={field.type} />
          <input type="hidden" name={"#{@name}[#{index}][help]"} value={field.help} />
        </div>
      </li>
    </ul>
    """
  end
end
