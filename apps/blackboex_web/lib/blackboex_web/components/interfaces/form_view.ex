defmodule BlackboexWeb.Components.Interfaces.FormView do
  @moduledoc """
  A form as the person who answers sees it. The public page and the preview of the editor use it.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ValueField

  attr :id, :string, required: true
  attr :form, :map, required: true, doc: "the interface"
  attr :fields, :list, required: true, doc: "from `Interfaces.fields/1`"
  attr :values, :map, default: %{}
  attr :errors, :map, default: %{}
  attr :error, :string, default: nil, doc: "about the form, not a field"

  attr :uploads, :map,
    default: %{},
    doc: "by the name of the field, from `FileUploads.allow_fields/3`"

  attr :preview, :boolean, default: false, doc: "shows it without sending"

  @doc "Events: `change` and `send` with `answers`, and `cancel_file`."
  @spec form_view(map()) :: Phoenix.LiveView.Rendered.t()
  def form_view(assigns) do
    assigns = assign(assigns, :asked, Enum.reject(assigns.fields, & &1.hidden))

    ~H"""
    <form
      id={@id}
      phx-change={!@preview && "change"}
      phx-submit={!@preview && "send"}
      inert={@preview}
      class="space-y-5"
      novalidate
    >
      <.value_field
        :for={field <- @asked}
        id={"#{@id}-#{String.replace(field.name, ".", "-")}"}
        name={"answers[#{field.name}]"}
        type={field.type}
        label={field.label}
        help={help(field)}
        value={@values[field.name]}
        options={field.options}
        required={field.required}
        error={@errors[field.name]}
        upload={field.max_files > 0 && @uploads[field.name]}
        pills
      />
      <.hint :if={@error} tone="error">{@error}</.hint>
      <.button
        type="submit"
        variant="primary"
        class="w-full"
        data-testid="form-send"
      >
        {@form.submit_label} <.icon name="hero-arrow-right-mini" class="size-4" />
      </.button>
    </form>
    """
  end

  defp help(%{type: "list", help: nil}), do: "One in each line"
  defp help(field), do: field.help
end
