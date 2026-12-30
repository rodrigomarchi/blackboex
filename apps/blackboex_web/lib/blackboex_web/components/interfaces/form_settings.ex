defmodule BlackboexWeb.Components.Interfaces.FormSettings do
  @moduledoc "The sections of the editor that only a form has: its fields, and what happens after."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.FormField
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Interfaces.FormFieldEditor
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.LinkTile

  attr :form, :map, required: true, doc: "of the changeset"
  attr :draft, :map, required: true, doc: "the interface with the changes"
  attr :fields, :list, required: true, doc: "from `Interfaces.fields/1`"
  attr :flow_path, :string, required: true

  @spec form_settings(map()) :: Phoenix.LiveView.Rendered.t()
  def form_settings(assigns) do
    ~H"""
    <.form_section title="Fields" icon="hero-queue-list" icon_class="text-accent-violet">
      <.link_tile
        :if={@fields == []}
        navigate={@flow_path}
        title="Add fields in the flow"
        description="The form asks for what the Start step needs, and it has no fields yet"
        dashed
      >
        <:media><.icon name="hero-plus-circle" class="size-6 text-accent-violet" /></:media>
      </.link_tile>
      <div :if={@fields != []} class="space-y-3">
        <.form_field_editor fields={@fields} name="form[fields]" />
        <.hint :if={Enum.any?(@fields, &(&1.type == "json"))} tone="warning">
          People have to write JSON in a field. To avoid it, give the field its own fields
          in the Start step.
        </.hint>
        <.hint>
          They come from the Start step of <.link navigate={@flow_path} class="link-primary">{@draft.flow.name}</.link>. Add
          or remove them there.
        </.hint>
      </div>
    </.form_section>

    <.form_section
      title="After"
      icon="hero-check-circle"
      icon_class="text-accent-emerald"
    >
      <div class="space-y-4">
        <.input field={@form[:submit_label]} label="Button" phx-debounce="200" />
        <.form_choice label="When it is sent, show">
          <.choice_tiles
            options={[
              {"message", "A message", "hero-chat-bubble-bottom-center-text"},
              {"result", "The answer of the flow", "hero-sparkles"}
            ]}
            selected={@draft.ending}
            event="choose"
            field="ending"
            label="What to show after"
            cols="2"
          />
        </.form_choice>
        <.input
          :if={@draft.ending == "message"}
          field={@form[:done_message]}
          type="textarea"
          rows="2"
          label="Message"
          phx-debounce="200"
        />
        <.hint :if={@draft.ending == "result"}>
          The person waits a little and sees what the End step gives. Do not put there what
          only you should see.
        </.hint>
      </div>
    </.form_section>
    """
  end
end
