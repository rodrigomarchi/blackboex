defmodule BlackboexWeb.Components.Interfaces.EmbedSettings do
  @moduledoc """
  The section of the editor to put a form or a chat inside another site: which sites can, and the
  code that goes there.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Helpers, only: [translate_error: 1]
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.SitePreview
  import BlackboexWeb.Components.UI.InlineInput

  attr :form, :map, required: true, doc: "of the changeset"
  attr :draft, :map, required: true, doc: "the interface with the changes"
  attr :sites, :list, required: true, doc: "as they are on the screen, with the empty ones"
  attr :code, :string, required: true, doc: "for the other site"

  attr :example_path, :string,
    default: nil,
    doc: "a site that has it, to try. Only when it is open"

  @spec embed_settings(map()) :: Phoenix.LiveView.Rendered.t()
  def embed_settings(assigns) do
    sites = Enum.reject(assigns.sites, &(&1 == ""))
    slots = Enum.with_index(sites ++ [""], 1)
    assigns = assign(assigns, slots: slots, errors: assigns.form[:sites].errors)

    ~H"""
    <.form_section title="In your site" icon="hero-window" icon_class="text-accent-orange">
      <.hint :if={@draft.access == "project"} icon="hero-lock-closed-mini">
        Only a page for anyone with the link can be inside another site.
      </.hint>
      <div :if={@draft.access == "public"} class="space-y-4" data-role="embed">
        <.form_choice label="Sites that can show it">
          <div class="space-y-2">
            <.inline_input
              :for={{site, index} <- @slots}
              id={"site-#{index}"}
              name="form[sites][]"
              value={site}
              placeholder="https://www.your-site.com"
              aria-label={"Site #{index}"}
              phx-debounce="400"
            />
          </div>
        </.form_choice>
        <.hint :for={error <- @errors} tone="error">{translate_error(error)}</.hint>
        <.hint :if={@errors == []}>
          Use <code class="font-mono text-foreground">https://*.your-site.com</code>
          for all that is below an address.
        </.hint>

        <.form_choice label="Code for the site">
          <div class="flex items-start gap-1 rounded-lg border bg-background py-1.5 pl-3 pr-1">
            <code class="min-w-0 flex-1 select-all break-all py-1 font-mono text-xs" data-role="code">{@code}</code>
            <.copy_button url={@code} label="Copy the code" />
          </div>
        </.form_choice>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <.hint class="min-w-0 flex-1">
            {if @draft.kind == "chat",
              do: "A button appears in the corner of the page, and opens the chat.",
              else: "The form appears in the place where you put the code."}
          </.hint>
          <.button
            :if={@example_path}
            variant="outline"
            size="compact"
            href={@example_path}
            target="_blank"
          >
            <.icon name="hero-play" class="mr-1.5 size-3.5 text-accent-emerald" /> Try it in a site
          </.button>
        </div>
      </div>
    </.form_section>
    """
  end

  attr :draft, :map, required: true

  @doc "Where it appears in the first of its sites."
  @spec embed_preview(map()) :: Phoenix.LiveView.Rendered.t()
  def embed_preview(assigns) do
    ~H"""
    <.site_preview
      address={hd(@draft.sites)}
      class={[scope_class(@draft.color), @draft.look == "light" && "look-light"]}
    >
      <div :if={@draft.kind == "form"} class="overflow-hidden rounded-md border bg-card">
        <div class="h-1 bg-primary" />
        <p class="truncate px-3 py-4 text-xs font-medium">{@draft.title}</p>
      </div>
      <:corner>
        <span
          :if={@draft.kind == "chat"}
          class="flex size-10 items-center justify-center rounded-full bg-primary text-primary-foreground shadow-lg"
        >
          <.icon name="hero-chat-bubble-left-right" class="size-5" />
        </span>
      </:corner>
    </.site_preview>
    """
  end
end
