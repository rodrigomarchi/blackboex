defmodule BlackboexWeb.Components.Shared.ViewOnly do
  @moduledoc "Says that a person can see the project, and change nothing in it."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Icon

  alias Blackboex.Policy

  attr :scope, :map, required: true
  attr :class, :any, default: nil

  @spec view_only(map()) :: Phoenix.LiveView.Rendered.t()
  def view_only(assigns) do
    ~H"""
    <.badge
      :if={Policy.view_only?(@scope)}
      variant="secondary"
      class={@class}
      title="Your role in this project is Viewer. An admin can change it."
      data-role="view-only"
    >
      <.icon name="hero-eye-mini" class="mr-1 size-3.5 text-accent-sky" /> View only
    </.badge>
    """
  end
end
