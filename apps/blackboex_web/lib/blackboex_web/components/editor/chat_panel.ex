defmodule BlackboexWeb.Components.Editor.ChatPanel do
  @moduledoc """
  LiveComponent for the agent conversation timeline.
  Renders a compact, IDE-style timeline with collapsible tool steps,
  run summary at the end, and vertical timeline connector.
  """

  use BlackboexWeb, :live_component

  import BlackboexWeb.Components.Editor.Chat.Panel,
    only: [
      agent_chat_panel: 1,
      streaming_step: 1,
      system_step: 1,
      thinking_step: 1,
      timeline_container: 1
    ]

  import BlackboexWeb.Components.Editor.Chat.ChatMessage, only: [render_message_step: 1]

  import BlackboexWeb.Components.Editor.Chat.PipelineStatus,
    only: [
      render_run_summary: 1,
      render_tool_step: 1,
      render_standalone_result: 1,
      render_status_step: 1
    ]

  import BlackboexWeb.Components.Editor.ChatPanelHelpers,
    only: [
      group_events: 1,
      has_active_tool_call?: 1,
      quick_actions: 1
    ]

  import BlackboexWeb.Components.Editor.PlanReviewCard,
    only: [plan_review_card: 1, plan_first_toggle: 1]

  @impl true
  def render(assigns) do
    grouped_events = group_events(assigns.events)

    assigns =
      assigns
      |> assign(:grouped_events, grouped_events)
      |> assign(:cancelable, Map.get(assigns, :cancelable, false))
      |> assign(:plan, Map.get(assigns, :plan))
      |> assign(:plan_first, Map.get(assigns, :plan_first, false))
      |> assign(
        :timeline_empty,
        grouped_events == [] and assigns.streaming_tokens == "" and not assigns.loading
      )

    ~H"""
    <div class="h-full">
      <.agent_chat_panel
        title="Agent Timeline"
        icon="hero-bolt"
        timeline_id="chat-messages"
        empty_description="Describe what you want the agent to build or change."
        timeline_empty={@timeline_empty}
        loading={@loading}
        input={@input}
        input_name="chat_input"
        input_placeholder="Describe the changes..."
        input_disabled={@loading}
        submit_disabled={@loading}
        change_event={nil}
        new_conversation_event="request_confirm"
        new_conversation_value_action="clear_conversation"
        show_cancel?={@loading and @cancelable}
        cancel_event="cancel_pipeline"
      >
        <:timeline>
          <%= if @grouped_events != [] or @loading or @streaming_tokens != "" or @run do %>
            <.timeline_container>
              <%= for entry <- @grouped_events do %>
                <%= case entry do %>
                  <% {:message, %{role: "system"} = event} -> %>
                    <.system_step content={event.content} />
                  <% {:message, event} -> %>
                    <.render_message_step event={event} />
                  <% {:tool_group, call, result} -> %>
                    <.render_tool_step call={call} result={result} streaming_tokens="" />
                  <% {:tool_call, call} -> %>
                    <.render_tool_step
                      call={call}
                      result={nil}
                      streaming_tokens={@streaming_tokens}
                      active={@loading}
                    />
                  <% {:tool_result, result} -> %>
                    <.render_standalone_result result={result} />
                  <% {:status, event} -> %>
                    <.render_status_step event={event} />
                <% end %>
              <% end %>

              <.streaming_step
                :if={
                  @loading and not has_active_tool_call?(@grouped_events) and @streaming_tokens != ""
                }
                content={@streaming_tokens}
              />
              <.thinking_step
                :if={
                  @loading and not has_active_tool_call?(@grouped_events) and @streaming_tokens == ""
                }
                label="Thinking..."
              />

              <.render_run_summary :if={@run && !@loading} run={@run} />
            </.timeline_container>
          <% end %>
        </:timeline>

        <:composer_before>
          <.plan_review_card :if={@plan} plan={@plan} disabled={@loading} />
          <.plan_first_toggle :if={is_nil(@plan)} active={@plan_first} disabled={@loading} />
          <div class="flex flex-wrap gap-1">
            <%= for action <- quick_actions(@template_type) do %>
              <.button
                type="button"
                variant="outline"
                size="pill"
                phx-click="quick_action"
                phx-value-text={action}
                class="text-2xs text-muted-foreground"
              >
                {action}
              </.button>
            <% end %>
          </div>
        </:composer_before>
      </.agent_chat_panel>
    </div>
    """
  end
end
