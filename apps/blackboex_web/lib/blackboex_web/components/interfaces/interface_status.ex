defmodule BlackboexWeb.Components.Interfaces.InterfaceStatus do
  @moduledoc "If people can use a published page now, and who can open it."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  attr :interface, :map, required: true

  @doc "If people can use it now, and if not, why."
  @spec interface_status(map()) :: Phoenix.LiveView.Rendered.t()
  def interface_status(assigns) do
    {label, dot} =
      case assigns.interface do
        %{published: false} -> {"Not published", "bg-muted-foreground"}
        %{flow: %{status: "active"}} -> {"Published", "bg-success"}
        _flow_stopped -> {"The flow is not active", "bg-warning"}
      end

    assigns = assign(assigns, label: label, dot: dot)

    ~H"""
    <span
      class="inline-flex shrink-0 items-center gap-1.5 text-2xs text-muted-foreground"
      data-role="interface-status"
    >
      <span class={["size-1.5 rounded-full", @dot]} /> {@label}
    </span>
    """
  end

  attr :access, :string, required: true

  @spec access_label(map()) :: Phoenix.LiveView.Rendered.t()
  def access_label(%{access: "public"} = assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1">
      <.icon name="hero-globe-alt-mini" class="size-3.5" /> Anyone with the link
    </span>
    """
  end

  def access_label(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1">
      <.icon name="hero-lock-closed-mini" class="size-3.5" /> Only the project
    </span>
    """
  end
end
