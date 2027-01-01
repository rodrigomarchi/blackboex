defmodule BlackboexWeb.Components.Editor.ArtifactReviewBar do
  @moduledoc """
  Primary review band for generated artifact proposals.

  This belongs in the main artifact shell (editor/canvas), not inside the chat
  timeline. Parent LiveViews handle:

    * `phx-click="accept_proposal"`
    * `phx-click="reject_proposal"`
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge

  alias BlackboexWeb.Helpers.AgentChat

  attr :proposal, :map, default: nil
  attr :label, :string, default: "Generated proposal"
  attr :accept_event, :string, default: "accept_proposal"
  attr :reject_event, :string, default: "reject_proposal"
  attr :disabled, :boolean, default: false

  attr :show_changes, :boolean,
    default: nil,
    doc:
      "whether the lines that change are on the screen, and not the whole text. Sends `toggle_changes`"

  slot :actions, doc: "before the decision, such as a button that shows the change"

  @spec artifact_review_bar(map()) :: Phoenix.LiveView.Rendered.t()
  def artifact_review_bar(%{proposal: nil} = assigns) do
    ~H"""
    """
  end

  def artifact_review_bar(assigns) do
    ~H"""
    <div
      data-role="artifact-review-bar"
      class="flex shrink-0 items-center justify-between gap-3 border-b bg-info/10 px-4 py-2"
    >
      <div class="min-w-0">
        <div class="flex items-center gap-2">
          <.icon name="hero-pencil-square" class="size-4 text-info-foreground" />
          <span class="text-xs font-semibold text-info-foreground">{@label}</span>
          <.badge variant="status" size="xs" class="bg-info/15 text-info-foreground">
            REVIEW
          </.badge>
        </div>
        <p class="truncate text-xs text-muted-foreground">
          {proposal_summary(@proposal)}
        </p>
      </div>

      <div class="flex shrink-0 items-center gap-2">
        {render_slot(@actions)}
        <.button
          :if={@show_changes != nil}
          type="button"
          variant="ghost-muted"
          size="compact"
          phx-click="toggle_changes"
          class="rounded-md"
        >
          <.icon
            name={if @show_changes, do: "hero-document-text", else: "hero-arrows-right-left"}
            class="size-3"
          /> {if @show_changes, do: "Whole text", else: "Changes"}
        </.button>
        <.button
          type="button"
          variant="ghost-muted"
          size="compact"
          phx-click={@reject_event}
          disabled={@disabled}
          class="rounded-md"
        >
          <.icon name="hero-x-mark" class="size-3" /> Reject
        </.button>
        <.button
          type="button"
          variant="success"
          size="compact"
          phx-click={@accept_event}
          disabled={@disabled}
          class="rounded-md"
        >
          <.icon name="hero-check" class="size-3" /> Accept
        </.button>
      </div>
    </div>
    """
  end

  defp proposal_summary(proposal) do
    AgentChat.headline(proposal[:summary]) || "Review the draft before applying it."
  end
end
