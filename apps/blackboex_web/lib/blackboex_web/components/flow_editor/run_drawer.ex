defmodule BlackboexWeb.Components.FlowEditor.RunDrawer do
  @moduledoc """
  Right-side drawer that runs a flow by hand, with the fields of its Start step. After it, the
  caller goes to `?execution=<id>`, and the executions drawer shows the result.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.InputFields
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.UI.AlertBanner

  attr :show, :boolean, default: false
  attr :input, :map, required: true, doc: "the assign `flow_input`, from `BlackboexWeb.FlowInput`"
  attr :running, :boolean, default: false
  attr :unsaved, :boolean, default: false, doc: "if the canvas has a change that is not saved"
  attr :run_error, :string, default: nil
  attr :uploads, :map, default: %{}

  @doc "Event: `execute_test_run`, with what the fields have."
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
      <form
        id="run-form"
        phx-change="flow_input"
        phx-submit="execute_test_run"
        class="space-y-5"
        novalidate
      >
        <.input_fields id="run" input={@input} uploads={@uploads} />
        <.button
          type="submit"
          variant="primary"
          size="sm"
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
      </form>

      <.alert_banner :if={@run_error} variant="destructive" icon="hero-exclamation-circle">
        {@run_error}
      </.alert_banner>
    </.drawer>
    """
  end
end
