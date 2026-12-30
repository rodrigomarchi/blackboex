defmodule BlackboexWeb.Components.Interfaces.InterfaceCard do
  @moduledoc "A published page in a list: a picture of it, its flow, who opens it and how much it is used."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.MiniBars

  attr :interface, :map, required: true, doc: "with its flow"
  attr :path, :string, required: true, doc: "where to change it"
  attr :uses_path, :string, required: true
  attr :url, :string, required: true, doc: "its public address"
  attr :count, :map, required: true, doc: "`%{total: _, days: _}`"
  attr :unit, :string, required: true, doc: ~S|what it counts: "answers"|
  slot :picture, required: true
  slot :actions

  @spec interface_card(map()) :: Phoenix.LiveView.Rendered.t()
  def interface_card(assigns) do
    ~H"""
    <article
      class={[
        scope_class(@interface.color),
        "relative flex flex-col overflow-hidden rounded-xl border bg-card transition-colors hover:border-primary"
      ]}
      data-role="interface-card"
      data-id={@interface.id}
    >
      <div
        class="flex h-28 items-end justify-center overflow-hidden bg-linear-to-br from-primary/30 to-primary/5 px-8"
        aria-hidden="true"
      >
        <div class="w-full max-w-44 translate-y-2 space-y-1.5 rounded-t-lg border border-b-0 bg-card p-3 shadow-lg">
          {render_slot(@picture)}
        </div>
      </div>
      <div class="flex flex-1 flex-col gap-3 p-4">
        <div class="flex items-start gap-2">
          <div class="min-w-0 flex-1">
            <.link
              navigate={@path}
              class="block truncate text-sm font-semibold after:absolute after:inset-0"
            >
              {@interface.title}
            </.link>
            <p class="mt-0.5 flex items-center gap-1 truncate text-muted-caption">
              <.icon name="hero-arrow-path-micro" class="size-3 shrink-0 text-accent-violet" />
              <span class="truncate">{@interface.flow.name}</span>
            </p>
          </div>
          <.interface_status interface={@interface} />
        </div>
        <.link
          navigate={@uses_path}
          class="relative z-10 flex items-end justify-between gap-3 rounded-lg p-1 -m-1 hover:bg-muted/40"
        >
          <span>
            <span class="text-lg font-semibold leading-none tabular-nums" data-role="total">
              {@count.total}
            </span>
            <span class="text-xs text-muted-foreground">{@unit}</span>
          </span>
          <.mini_bars
            values={@count.days}
            label={"#{@unit} in each of the last #{length(@count.days)} days"}
            class="text-primary"
          />
        </.link>
        <div class="relative z-10 mt-auto flex items-center gap-1 border-t pt-2 text-xs text-muted-foreground">
          <.access_label access={@interface.access} />
          <span class="flex-1" />
          <.copy_button :if={@interface.published} url={@url} />
          <.button
            :if={@interface.published}
            variant="ghost-muted"
            size="icon-sm"
            href={@url}
            target="_blank"
            title="Open"
            aria-label="Open"
          >
            <.icon name="hero-arrow-top-right-on-square" class="size-4" />
          </.button>
          {render_slot(@actions)}
        </div>
      </div>
    </article>
    """
  end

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
