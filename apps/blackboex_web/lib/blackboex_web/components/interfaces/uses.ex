defmodule BlackboexWeb.Components.Interfaces.Uses do
  @moduledoc "How much people use a page: the total with a small chart, and what to do when nobody did yet."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.MiniBars
  import BlackboexWeb.Components.StatusHelpers

  alias Blackboex.Interfaces

  attr :count, :map, required: true, doc: "`%{total: _, days: _}`"
  attr :unit, :string, required: true, doc: ~S|what it counts: "Answers"|

  @spec use_stats(map()) :: Phoenix.LiveView.Rendered.t()
  def use_stats(assigns) do
    ~H"""
    <div class="flex items-end justify-between gap-4 border-b bg-card px-5 py-4">
      <div>
        <p class="text-2xl font-semibold leading-none tabular-nums" data-role="total">
          {@count.total}
        </p>
        <p class="mt-1 text-xs text-muted-foreground">
          {@unit}, {Enum.sum(@count.days)} in the last {length(@count.days)} days
        </p>
      </div>
      <.mini_bars
        values={@count.days}
        label={"#{@unit} in each of the last #{length(@count.days)} days"}
        class="h-10 text-primary"
      />
    </div>
    """
  end

  attr :interface, :map, required: true
  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :url, :string, required: true, doc: "its public address"
  attr :path, :string, required: true, doc: "where to publish it"

  @doc "When nobody used it: shares the link, or goes to publish it."
  @spec no_uses(map()) :: Phoenix.LiveView.Rendered.t()
  def no_uses(assigns) do
    assigns = assign(assigns, :open?, Interfaces.open?(assigns.interface))

    ~H"""
    <.empty_state
      icon={@icon}
      icon_class="text-primary"
      title={@title}
      description={
        if @open?,
          do: "Share the link. What people send appears here by itself.",
          else: "Publish it first. Then you can share its link."
      }
      class="m-6 flex-1"
    >
      <:actions>
        <.copy_link :if={@open?} url={@url} class="w-96 text-left" />
        <.button :if={!@open?} variant="primary" navigate={@path}>
          Go to {@interface.title}
        </.button>
      </:actions>
    </.empty_state>
    """
  end

  attr :status, :string, required: true
  attr :label, :boolean, default: true, doc: "without it, the text is only for the mouse"
  attr :class, :any, default: nil
  attr :rest, :global

  @doc "What the flow did with it."
  @spec flow_status(map()) :: Phoenix.LiveView.Rendered.t()
  def flow_status(assigns) do
    assigns = assign(assigns, :text, status_text(assigns.status))

    ~H"""
    <span class={["inline-flex items-center gap-2", @class]} title={@text} {@rest}>
      <span class={["size-1.5 shrink-0 rounded-full", execution_status_dot(@status)]} />
      <span class={!@label && "sr-only"}>{@text}</span>
    </span>
    """
  end

  defp status_text("completed"), do: "The flow ended well"
  defp status_text("failed"), do: "The flow failed"
  defp status_text("halted"), do: "The flow waits"
  defp status_text(_running), do: "The flow is running"
end
