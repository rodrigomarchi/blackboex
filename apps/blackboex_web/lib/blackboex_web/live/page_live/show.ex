defmodule BlackboexWeb.PageLive.Show do
  @moduledoc """
  A page of the guide, to read. The other pages open in the editor (`PageLive.Edit`).
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Markdown, only: [document: 1]
  import BlackboexWeb.Components.UI.SectionHeading

  alias Blackboex.Pages
  alias Blackboex.Samples
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Components.Shared.Markdown

  @impl true
  def mount(%{"page_slug" => slug}, _session, socket) do
    scope = socket.assigns.current_scope
    guide = Samples.guide(scope.project.id)
    index = Enum.find_index(guide, &(&1.page.slug == slug))

    if index,
      do: {:ok, show(socket, guide, index)},
      else: {:ok, open_editor(socket, scope, Pages.get_page_by_slug(scope.project.id, slug))}
  end

  @impl true
  def handle_event("copy", _params, socket) do
    %{current_scope: scope, page: page} = socket.assigns

    attrs = %{
      title: "Copy of #{page.title}",
      content: page.content,
      organization_id: scope.organization.id,
      project_id: scope.project.id,
      user_id: scope.user.id
    }

    case Pages.create_page(attrs) do
      {:ok, copy} -> {:noreply, push_navigate(socket, to: project_path(scope, page_path(copy)))}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Could not copy the page")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-book-open" icon_class="text-accent-blue" title="Guide">
      <:actions>
        <.button variant="outline" size="sm" phx-click="copy" data-testid="guide-copy">
          <.icon name="hero-document-duplicate" class="size-4" /> Make a copy
        </.button>
        <.button
          :if={@screen}
          variant="primary"
          size="sm"
          navigate={Areas.screen_path(@screen, @current_scope)}
          data-testid="guide-open"
        >
          Open the screen <.icon name="hero-arrow-right-mini" class="size-4" />
        </.button>
      </:actions>
    </.page_header>
    <.page id="guide">
      <div class="grid items-start gap-10 xl:grid-cols-[minmax(0,1fr)_14rem]">
        <article class="mx-auto w-full max-w-3xl space-y-8">
          <header class="flex items-start gap-4">
            <.icon_badge icon={@sample.icon} color={@sample.color} size="md" class="mt-1" />
            <div class="min-w-0">
              <p class="text-xs font-medium text-muted-foreground">
                <.link
                  :if={@above}
                  navigate={address(@current_scope, @above)}
                  class="hover:text-foreground hover:underline"
                >
                  {@above.sample.title}
                </.link>
                <span :if={!@above}>{@sample.category}</span>
              </p>
              <h2 class="text-2xl font-bold tracking-tight">{@page.title}</h2>
              <p class="mt-1 text-sm text-muted-foreground">{@sample.description}</p>
            </div>
          </header>

          <.document id={"guide-#{@page.id}"} content={@page.content} />

          <section :for={{title, entries} <- @below} class="space-y-3" data-role="guide-section">
            <.section_heading>{title}</.section_heading>
            <div class="grid gap-3 sm:grid-cols-2">
              <.link_tile
                :for={entry <- entries}
                navigate={address(@current_scope, entry)}
                title={entry.sample.title}
                description={entry.sample.description}
              >
                <:media><.icon_badge icon={entry.sample.icon} color={entry.sample.color} /></:media>
              </.link_tile>
            </div>
          </section>

          <nav class="flex justify-between gap-4 border-t pt-4 text-sm" aria-label="Pages">
            <.link
              :if={@previous}
              navigate={address(@current_scope, @previous)}
              class="flex items-center gap-1.5 text-muted-foreground hover:text-foreground"
              data-testid="guide-previous"
            >
              <.icon name="hero-arrow-left-mini" class="size-4" /> {@previous.sample.title}
            </.link>
            <.link
              :if={@next}
              navigate={address(@current_scope, @next)}
              class="ml-auto flex items-center gap-1.5 text-muted-foreground hover:text-foreground"
              data-testid="guide-next"
            >
              {@next.sample.title} <.icon name="hero-arrow-right-mini" class="size-4" />
            </.link>
          </nav>
        </article>

        <aside :if={@headings != []} class="sticky top-0 hidden space-y-2 xl:block">
          <.section_heading>On this page</.section_heading>
          <ul class="space-y-1 border-l">
            <li :for={heading <- @headings}>
              <a
                href={"##{heading.id}"}
                class="-ml-px block border-l border-transparent py-0.5 pl-3 text-xs text-muted-foreground hover:border-primary hover:text-foreground"
              >
                {heading.text}
              </a>
            </li>
          </ul>
        </aside>
      </div>
    </.page>
    """
  end

  defp show(socket, guide, index) do
    %{page: page, sample: sample} = Enum.at(guide, index)

    assign(socket,
      page: page,
      sample: sample,
      page_title: page.title,
      headings: Markdown.headings(page.content),
      above: above(guide, sample),
      below: below(guide, sample),
      previous: if(index > 0, do: Enum.at(guide, index - 1)),
      next: Enum.at(guide, index + 1),
      # A screen of one thing, as /flows/:id/quality, has no address here
      screen:
        if(sample.parent_sample_uuid,
          do: Enum.find(sample.screens, &(not String.contains?(&1, ":")))
        )
    )
  end

  defp above(guide, sample),
    do: Enum.find(guide, &(&1.sample.sample_uuid == sample.parent_sample_uuid))

  # In groups, in the order of the guide
  defp below(guide, sample) do
    entries = Enum.filter(guide, &(&1.sample.parent_sample_uuid == sample.sample_uuid))

    for category <- entries |> Enum.map(& &1.sample.category) |> Enum.uniq(),
        do: {category, Enum.filter(entries, &(&1.sample.category == category))}
  end

  defp open_editor(socket, scope, nil) do
    socket
    |> put_flash(:error, "Page not found")
    |> push_navigate(to: project_path(scope, "/pages"))
  end

  defp open_editor(socket, scope, page),
    do: push_navigate(socket, to: project_path(scope, "/pages/#{page.slug}/edit"))

  defp address(scope, entry), do: project_path(scope, page_path(entry.page))
end
