defmodule BlackboexWeb.Components.FlowEditor.AutomationDrawer do
  @moduledoc """
  How a flow starts without its editor: its form, its chat, its schedules and its address for other
  systems, and the flow that runs when it fails.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Schedules.ScheduleFormat
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.Shared.ClockDial
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect

  alias Blackboex.FlowSchedules
  alias Blackboex.FlowSchedules.Cadence
  alias Blackboex.Interfaces

  attr :show, :boolean, required: true
  attr :flow, :map, required: true
  attr :schedules, :list, required: true
  attr :interfaces, :map, required: true, doc: "its form and its chat, by kind"
  attr :flows, :list, required: true, doc: "the flows that can run when this one fails"
  attr :project_path, :string, required: true

  attr :webhook_secret, :string,
    default: nil,
    doc: "only after a person who can change the flow asked to see it"

  @spec automation_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def automation_drawer(assigns) do
    assigns =
      assign(assigns,
        now: DateTime.utc_now(),
        chat?: Interfaces.chat_problem(assigns.flow) == nil
      )

    ~H"""
    <.drawer
      :if={@show}
      title="Automation"
      icon="hero-calendar-days"
      icon_class="bg-accent-cyan/10 text-accent-cyan"
      on_close="close_automation_drawer"
      body_class="space-y-8 p-4"
      data-testid="flow-automation-drawer"
    >
      <section class="space-y-3">
        <.section_heading>People start it</.section_heading>
        <.interface_entry
          interface={@interfaces["form"]}
          kind="form"
          path={"#{@project_path}/forms"}
          icon="hero-clipboard-document-list"
          color="accent-rose"
          title="Make a form"
          description="People fill in the fields of the Start step"
        />
        <.interface_entry
          interface={@interfaces["chat"]}
          kind="chat"
          path={"#{@project_path}/chats"}
          icon="hero-chat-bubble-left-right"
          color="accent-violet"
          title="Make a chat"
          description={
            if @chat?,
              do: "Each message starts the flow, and its result is the reply",
              else: "The Start step asks for more than the message of a person"
          }
          disabled={!@chat?}
        />
      </section>

      <section class="space-y-3">
        <.section_heading>
          Runs by itself
          <:actions>
            <.button
              :if={@schedules != []}
              variant="outline"
              size="compact"
              navigate={"#{@project_path}/schedules/new?flow=#{@flow.id}"}
            >
              <.icon name="hero-plus-mini" class="size-3.5" /> Add
            </.button>
          </:actions>
        </.section_heading>

        <.link_tile
          :for={schedule <- @schedules}
          navigate={"#{@project_path}/schedules/#{schedule.id}/edit"}
          title={schedule |> FlowSchedules.cadence() |> Cadence.describe()}
          description={next_run(schedule, @flow, @now)}
          data-role="flow-schedule"
        >
          <:media>
            <.clock_dial
              hours={schedule |> FlowSchedules.cadence() |> cadence_hours()}
              icon={cadence_icon(FlowSchedules.cadence(schedule).kind)}
              class={if live?(schedule, @flow), do: "text-accent-cyan", else: "text-muted-foreground"}
            />
          </:media>
        </.link_tile>

        <.link_tile
          :if={@schedules == []}
          navigate={"#{@project_path}/schedules/new?flow=#{@flow.id}"}
          title="Add a schedule"
          description="It runs at the times that you choose"
          dashed
          data-testid="flow-add-schedule"
        >
          <:media><.icon name="hero-plus-circle" class="size-6 text-accent-cyan" /></:media>
        </.link_tile>
      </section>

      <section class="space-y-3" data-role="flow-webhook">
        <.section_heading>Another system starts it</.section_heading>
        <.copy_link url={webhook_url(@flow)} open={false} label="Copy the address" />
        <.webhook_secret secret={@webhook_secret} />
        <.hint icon="hero-shield-check-mini">
          The other system sends the secret in the header Authorization, after the word Bearer. Or
          it signs the request with it, as GitHub, Stripe, Shopify and Slack do.
        </.hint>
      </section>

      <section class="space-y-3">
        <.section_heading>When it fails</.section_heading>
        <div>
          <.panel padding="sm" class="flex items-center gap-3">
            <.icon name="hero-arrow-path" class="size-4 shrink-0 text-accent-violet" />
            <span class="truncate text-sm">{@flow.name}</span>
          </.panel>
          <div class="ml-5 flex h-9 items-center border-l-2 border-dashed border-accent-red/50 pl-3">
            <.hint tone="error" icon="hero-x-circle-mini">fails</.hint>
          </div>
          <form id="flow-error-flow-form" phx-change="set_error_flow">
            <.inline_select
              name="error_flow_id"
              value={@flow.error_flow_id || ""}
              options={[
                {"Nothing runs", ""}
                | for(
                    flow <- @flows,
                    flow.takes_failure or flow.id == @flow.error_flow_id,
                    do: {flow.name, flow.id}
                  )
              ]}
              aria-label="Flow that runs when this one fails"
              data-testid="flow-error-flow"
            />
          </form>
        </div>
        <.hint>
          That flow gets the error, the step that failed and the input of the run. Use it to warn
          your team, or to try something else.
        </.hint>
      </section>
    </.drawer>
    """
  end

  attr :secret, :string, default: nil

  defp webhook_secret(%{secret: nil} = assigns) do
    ~H"""
    <.panel padding="sm" class="flex items-center gap-3">
      <.icon name="hero-key" class="size-4 shrink-0 text-accent-amber" />
      <span class="flex-1 text-sm">Secret</span>
      <.button
        variant="outline"
        size="compact"
        phx-click="show_webhook_secret"
        data-testid="flow-webhook-show"
      >
        <.icon name="hero-eye-mini" class="size-3.5" /> Show
      </.button>
    </.panel>
    """
  end

  defp webhook_secret(assigns) do
    ~H"""
    <.panel padding="sm">
      <form id="flow-webhook-form" phx-submit="save_webhook_secret" class="space-y-3">
        <div class="flex items-center gap-2">
          <.icon name="hero-key" class="size-4 shrink-0 text-accent-amber" />
          <.inline_input
            name="secret"
            value={@secret}
            aria-label="Secret"
            autocomplete="off"
            class="font-mono text-xs"
            data-testid="flow-webhook-secret"
          />
          <.copy_button url={@secret} label="Copy the secret" />
        </div>
        <p class="text-xs text-muted-foreground">
          When the other system gives you a secret, write it here.
        </p>
        <div class="flex gap-2">
          <.button type="submit" variant="outline" size="compact">
            <.icon name="hero-check-mini" class="size-3.5" /> Save the secret
          </.button>
          <.button
            type="button"
            variant="ghost-muted"
            size="compact"
            phx-click="request_confirm"
            phx-value-action="new_webhook_secret"
          >
            <.icon name="hero-arrow-path-mini" class="size-3.5" /> Create another
          </.button>
        </div>
      </form>
    </.panel>
    """
  end

  defp next_run(%{enabled: false}, _flow, _now), do: "Paused"

  defp next_run(schedule, flow, now) do
    if live?(schedule, flow),
      do: "#{until(schedule.next_run_at, now)} · #{city(schedule.timezone)}",
      else: "Waits until the flow is active"
  end

  defp live?(schedule, flow), do: schedule.enabled and flow.status == "active"

  attr :interface, :map, default: nil
  attr :kind, :string, required: true
  attr :path, :string, required: true
  attr :icon, :string, required: true
  attr :color, :string, required: true
  attr :title, :string, required: true
  attr :description, :string, required: true
  attr :disabled, :boolean, default: false

  defp interface_entry(%{interface: nil} = assigns) do
    ~H"""
    <.button
      variant="outline"
      class="h-auto w-full justify-start gap-4 whitespace-normal rounded-lg border-dashed bg-card p-4 text-left hover:border-primary hover:bg-card"
      phx-click="create_interface"
      phx-value-kind={@kind}
      disabled={@disabled}
      data-testid={"flow-add-#{@kind}"}
    >
      <.icon_badge icon={@icon} color={@color} />
      <span>
        <span class="block text-sm font-semibold">{@title}</span>
        <span class="block text-xs font-normal text-muted-foreground">{@description}</span>
      </span>
    </.button>
    """
  end

  defp interface_entry(assigns) do
    ~H"""
    <.link_tile
      navigate={"#{@path}/#{@interface.id}"}
      title={@interface.title}
      description={
        if Interfaces.open?(@interface), do: "People can use it now", else: "Not published"
      }
      data-role={"flow-#{@kind}"}
    >
      <:media><.icon_badge icon={@icon} color={@color} /></:media>
    </.link_tile>
    """
  end
end
