defmodule BlackboexWeb.Components.FlowEditor.JsonPreviewModal do
  @moduledoc """
  Modal for previewing the flow definition as formatted JSON. To take a flow away, `BlackboexWeb.FlowLive.Copy`.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Modal
  import BlackboexWeb.Components.Shared.CodeEditorField

  attr :json_preview, :string, required: true

  @spec json_preview_modal(map()) :: Phoenix.LiveView.Rendered.t()
  def json_preview_modal(assigns) do
    ~H"""
    <.modal
      show
      title="Flow Definition (JSON)"
      on_close="close_json_modal"
      class="flex h-[80vh] max-w-[80vw] flex-col"
    >
      <div class="relative min-h-0 flex-1 overflow-auto">
        <.code_editor_field
          id="code-editor-json-preview"
          value={@json_preview}
          max_height="h-full"
          class="w-full h-full rounded-lg"
        />
      </div>
      <div class="mt-4 flex justify-end">
        <.button
          variant="outline"
          size="sm"
          phx-click={JS.dispatch("phx:copy_to_clipboard", detail: %{text: @json_preview})}
        >
          <.icon name="hero-clipboard-document" class="mr-1.5 size-4 text-accent-sky" /> Copy
        </.button>
      </div>
    </.modal>
    """
  end
end
