defmodule BlackboexWeb.Components.Editor.AgentChat do
  @moduledoc """
  Single parameterized chat panel for the streaming-message agent families
  (Flow, Page, Playground).

  These three editors share the exact same chat surface — a role-tagged
  message timeline (`Chat.Panel.basic_timeline/1`), a streaming block, the
  shared composer/input form, loading/cancel/new-chat controls, and the
  optional `LlmNotConfiguredBanner` — differing only in their copy
  (title/icon/timeline id/placeholder/empty state) and whether the stream is
  rendered as code or markdown. `agent_chat/1` folds those wrappers into one
  component keyed by `variant`.

  ## Variants

    * `:flow` — "Flow Agent", timeline `#flow-chat-timeline`, supports the
      `current_stream_mode` (`:edit` renders code, `:explain` renders markdown).
    * `:page` — "Page Assistant", timeline `#page-chat-timeline`.
    * `:playground` — "Playground Agent", timeline `#playground-chat-timeline`.

  Every variant keeps the same event contract the parent LiveView already
  handles:

    * `phx-submit="send_chat"` on the form (value under `"message"`)
    * `phx-change="chat_input_change"` on the form
    * `phx-click="new_chat"` on the header "New conversation" button
    * `phx-click="cancel_chat"` on the header cancel button while a run is active

  ## Bespoke families

  The API chat (`ChatPanel`, a stateful `LiveComponent` with grouped tool
  steps, pending-edit review, quick actions, and a run summary) is intentionally
  NOT routed through this component — its timeline is a family-specific surface,
  not the shared streaming-message timeline. It composes the shared shell
  (`Chat.Panel.agent_chat_panel/1`) directly, so the visual grammar stays in sync.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Editor.Chat.Panel,
    only: [agent_chat_panel: 1, basic_timeline: 1]

  import BlackboexWeb.Components.Editor.PlanReviewCard,
    only: [plan_review_card: 1, plan_first_toggle: 1]

  @type message :: %{
          required(:role) => String.t(),
          required(:content) => String.t(),
          optional(:run_id) => String.t() | nil,
          optional(:timestamp) => DateTime.t() | nil
        }

  @variants %{
    flow: %{
      title: "Flow Agent",
      icon: "hero-sparkles",
      timeline_id: "flow-chat-timeline",
      empty_description:
        "Ask the agent to create or edit the flow: \"classify each message with AI and ask me before replying\", \"add an http_request\", \"connect the condition to the end node\"...",
      input_placeholder:
        "Ask: generate an approval flow, add a delay, connect it to the webhook..."
    },
    page: %{
      title: "Page Assistant",
      icon: "hero-sparkles",
      timeline_id: "page-chat-timeline",
      empty_description: "Ask the agent to write or edit this page content.",
      input_placeholder:
        "Ask: rewrite the intro, add an installation section, translate to English..."
    },
    playground: %{
      title: "Playground Agent",
      icon: "hero-bolt",
      timeline_id: "playground-chat-timeline",
      empty_description: "Ask the agent to generate or edit this playground code.",
      input_placeholder: "Ask: generate a script, add IO.puts, refactor with pipe..."
    }
  }

  attr :variant, :atom,
    required: true,
    values: [:flow, :page, :playground],
    doc: "Selects the title/icon/timeline id/placeholder/empty-state copy for the family."

  attr :messages, :list, required: true
  attr :input, :string, default: ""
  attr :loading, :boolean, default: false
  attr :current_stream, :string, default: nil

  attr :current_stream_mode, :atom,
    default: nil,
    doc: "Flow only: `:edit` streams code, `:explain` streams markdown."

  attr :doing, :string, default: nil, doc: "What the agent does while nothing is written."

  attr :cancelable, :boolean, default: false
  attr :llm_configured?, :boolean, default: true
  attr :configure_url, :string, default: nil

  attr :plan, :any,
    default: nil,
    doc:
      "Pending leaf plan to review (`%{title, status, steps}`), or nil. Renders the approve card."

  attr :plan_first, :boolean,
    default: false,
    doc: "Whether the next message drafts a plan first. Toggle is shown when no plan is pending."

  @spec agent_chat(map()) :: Phoenix.LiveView.Rendered.t()
  def agent_chat(assigns) do
    config = Map.fetch!(@variants, assigns.variant)

    assigns =
      assigns
      |> Map.put_new(:plan, nil)
      |> Map.put_new(:plan_first, false)
      |> Map.put(:config, config)
      |> Map.put(
        :timeline_empty,
        assigns.messages == [] and assigns.current_stream in [nil, ""] and not assigns.loading
      )

    ~H"""
    <.agent_chat_panel
      title={@config.title}
      icon={@config.icon}
      timeline_id={@config.timeline_id}
      empty_description={@config.empty_description}
      timeline_empty={@timeline_empty}
      loading={@loading}
      llm_configured?={@llm_configured?}
      configure_url={@configure_url}
      input={@input}
      input_name="message"
      input_placeholder={@config.input_placeholder}
      input_disabled={@loading}
      submit_disabled={@loading}
      new_conversation_disabled={@loading || @messages == []}
      show_cancel?={@loading and @cancelable}
      cancel_event="cancel_chat"
    >
      <:composer_before>
        <.plan_review_card
          :if={@plan}
          title={@plan.title}
          status={@plan.status}
          steps={@plan.steps}
          disabled={@loading}
        />
        <.plan_first_toggle :if={is_nil(@plan)} active={@plan_first} disabled={@loading} />
      </:composer_before>

      <:timeline>
        <.basic_timeline
          messages={@messages}
          loading={@loading}
          current_stream={@current_stream}
          current_stream_mode={@current_stream_mode}
          thinking_label={@doing || "Agent thinking..."}
        />
      </:timeline>
    </.agent_chat_panel>
    """
  end
end
