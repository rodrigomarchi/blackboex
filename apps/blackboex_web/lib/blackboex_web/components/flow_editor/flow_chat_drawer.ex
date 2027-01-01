defmodule BlackboexWeb.Components.FlowEditor.FlowChatDrawer do
  @moduledoc """
  Right-side drawer that wraps the Flow agent chat inside the Flow editor.

  Rendered only when `@show` is true. Close button dispatches
  `phx-click="toggle_chat"` so the parent LiveView flips the visibility
  assign with the same event that opens it.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Editor.AgentChat

  attr :show, :boolean, default: false
  attr :messages, :list, default: []
  attr :input, :string, default: ""
  attr :loading, :boolean, default: false
  attr :current_stream, :string, default: nil
  attr :current_stream_mode, :atom, default: nil
  attr :doing, :string, default: nil
  attr :cancelable, :boolean, default: false
  attr :plan, :any, default: nil
  attr :plan_first, :boolean, default: false
  attr :llm_configured?, :boolean, default: true
  attr :configure_url, :string, default: nil

  @spec flow_chat_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def flow_chat_drawer(%{show: false} = assigns) do
    ~H"""
    """
  end

  def flow_chat_drawer(assigns) do
    ~H"""
    <aside class="flex w-[26rem] shrink-0 flex-col border-l bg-card animate-in slide-in-from-right duration-200">
      <.agent_chat
        variant={:flow}
        messages={@messages}
        input={@input}
        loading={@loading}
        current_stream={@current_stream}
        current_stream_mode={@current_stream_mode}
        doing={@doing}
        cancelable={@cancelable}
        plan={@plan}
        plan_first={@plan_first}
        llm_configured?={@llm_configured?}
        configure_url={@configure_url}
      />
    </aside>
    """
  end
end
