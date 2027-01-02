defmodule BlackboexWeb.Components.FlowEditor.RunDrawer do
  @moduledoc """
  Right-side drawer for executing a test run of a flow with JSON input.

  Replaces the previous modal approach. On successful execution the caller
  navigates to `?execution=<id>` so the result is shown in the executions drawer.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.ValueField
  import BlackboexWeb.Components.UI.AlertBanner
  import BlackboexWeb.Components.UI.FieldLabel

  attr :show, :boolean, default: false
  attr :run_input, :string, required: true
  attr :running, :boolean, default: false
  attr :unsaved, :boolean, default: false, doc: "if the canvas has a change that is not saved"
  attr :run_error, :any, default: nil
  attr :fields, :list, default: [], doc: "the fields of files, from `Interfaces.file_fields/1`"
  attr :uploads, :map, default: %{}

  @spec run_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def run_drawer(%{show: false} = assigns) do
    ~H"""
    """
  end

  def run_drawer(assigns) do
    ~H"""
    <.drawer
      title="Test Run"
      icon="hero-play"
      icon_class="bg-emerald-500/10 text-emerald-500"
      on_close="close_run_drawer"
      data-testid="flow-run-drawer"
    >
      <div>
        <.field_label>Input (JSON)</.field_label>
        <.code_editor_field
          id="run-drawer-input"
          value={@run_input}
          readonly={false}
          event="update_run_input"
          class="w-full rounded-lg"
          height="200px"
        />
      </div>

      <form
        :if={@fields != []}
        id="run-files"
        phx-change="choose_file"
        phx-submit="choose_file"
        class="space-y-4"
      >
        <.value_field
          :for={field <- @fields}
          id={"run-file-#{field.name}"}
          name={field.name}
          type={field.type}
          label={field.label}
          required={field.required}
          upload={@uploads[field.name]}
        />
      </form>

      <.button
        variant="primary"
        size="sm"
        phx-click="execute_test_run"
        disabled={@running}
        class="w-full"
        data-testid="flow-run-execute"
      >
        <%= if @running do %>
          <.icon name="hero-arrow-path" class="mr-1.5 size-4 animate-spin" /> Running...
        <% else %>
          <.icon name="hero-play" class="mr-1.5 size-4 text-accent-emerald" />
          {if @unsaved, do: "Save & run", else: "Run"}
        <% end %>
      </.button>

      <.alert_banner :if={@run_error} variant="destructive" icon="hero-exclamation-circle">
        <p class="text-xs font-medium mb-1">Error</p>
        <.code_editor_field
          id="run-drawer-error"
          value={@run_error}
          max_height="max-h-40"
          class="mt-1"
        />
      </.alert_banner>
    </.drawer>
    """
  end
end
