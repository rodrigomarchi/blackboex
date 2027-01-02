defmodule BlackboexWeb.Components.Interfaces.PublicFrame do
  @moduledoc """
  What the pages for people have in common: the color, the sheet with a title, and the message
  that takes the place of the content.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Logo

  attr :color, :string, required: true
  attr :look, :string, values: ~w(dark light), default: "dark"
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  @doc "The whole page. Its color paints all that is inside."
  @spec public_frame(map()) :: Phoenix.LiveView.Rendered.t()
  def public_frame(assigns) do
    ~H"""
    <div
      class={[
        scope_class(@color),
        @look == "light" && "look-light",
        "relative isolate flex flex-col bg-background text-foreground",
        @class
      ]}
      {@rest}
    >
      <div class="absolute inset-x-0 top-0 -z-10 h-80 bg-linear-to-b from-primary/25 to-transparent" />
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "Who made the page work, at the bottom."
  @spec made_with(map()) :: Phoenix.LiveView.Rendered.t()
  def made_with(assigns) do
    ~H"""
    <p class="flex items-center justify-center gap-2 py-6 text-2xs text-muted-foreground">
      Made with <.logo_full class="h-3.5 opacity-70" />
    </p>
    """
  end

  attr :title, :string, required: true
  attr :description, :string, default: nil
  attr :level, :string, values: ~w(h1 h2), default: "h1"
  slot :inner_block, required: true

  @doc "A sheet with a line of the color at the top, a title and the content."
  @spec sheet(map()) :: Phoenix.LiveView.Rendered.t()
  def sheet(assigns) do
    ~H"""
    <article class="overflow-hidden rounded-xl border bg-card shadow-lg">
      <div class="h-1.5 bg-primary" />
      <div class="space-y-6 p-6 sm:p-8">
        <header :if={@title != ""}>
          <.dynamic_tag tag_name={@level} class="text-2xl font-semibold tracking-tight">
            {@title}
          </.dynamic_tag>
          <p
            :if={@description not in [nil, ""]}
            class="mt-2 whitespace-pre-line text-sm leading-relaxed text-muted-foreground"
            phx-no-format
          >{@description}</p>
        </header>
        {render_slot(@inner_block)}
      </div>
    </article>
    """
  end

  attr :state, :atom, required: true, values: [:missing, :log_in, :forbidden]
  attr :name, :string, required: true, doc: ~S|what is behind it: "form"|
  attr :log_in_path, :string, default: nil

  @doc "The whole page, for who cannot come in. It never says what is inside."
  @spec closed_door(map()) :: Phoenix.LiveView.Rendered.t()
  def closed_door(assigns) do
    ~H"""
    <.public_frame color="blue" class="min-h-screen justify-center px-4">
      <div class="mx-auto w-full max-w-md">
        <.sheet title="">
          <.notice
            :if={@state == :missing}
            icon="hero-magnifying-glass"
            title="There is nothing here"
          >
            Check the link, or ask for a new one.
          </.notice>
          <.notice
            :if={@state == :log_in}
            icon="hero-lock-closed"
            title={"This #{@name} is for the team"}
          >
            <p>Log in to open it.</p>
            <.button variant="primary" href={@log_in_path}>Log in</.button>
          </.notice>
          <.notice
            :if={@state == :forbidden}
            icon="hero-lock-closed"
            title={"This #{@name} is for the team"}
          >
            Your account cannot see its project. Ask an admin to add you.
          </.notice>
        </.sheet>
        <.made_with />
      </div>
    </.public_frame>
    """
  end

  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :busy, :boolean, default: false
  attr :rest, :global
  slot :inner_block

  @doc "One message in the place of the content: it was sent, it is closed, it is working."
  @spec notice(map()) :: Phoenix.LiveView.Rendered.t()
  def notice(assigns) do
    ~H"""
    <div class="flex flex-col items-center py-6 text-center" role="status" {@rest}>
      <span class="flex size-14 items-center justify-center rounded-full bg-primary/15 text-primary animate-in zoom-in-50 duration-300">
        <.icon name={@icon} class={["size-7", @busy && "motion-safe:animate-spin"]} />
      </span>
      <h2 class="mt-4 text-lg font-semibold">{@title}</h2>
      <div
        :if={@inner_block != []}
        class="mt-2 max-w-sm space-y-4 text-sm leading-relaxed text-muted-foreground"
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end
end
