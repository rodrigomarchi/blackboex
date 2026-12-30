defmodule BlackboexWeb.Components.Shared.ActivityFeed do
  @moduledoc """
  Who did what, one day after another: each entry reads as a sentence. The line at the left joins
  what happened in the same day.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.IconBadge

  attr :days, :list,
    required: true,
    doc:
      "`{label, entries}`. An entry has `:id`, `:icon`, `:color`, `:who`, `:words`, `:name`, `:detail`, `:place`, `:time` and `:title`"

  @spec activity_feed(map()) :: Phoenix.LiveView.Rendered.t()
  def activity_feed(assigns) do
    ~H"""
    <div class="space-y-6" data-role="activity">
      <section :for={{label, entries} <- @days}>
        <h2 class="mb-2 text-xs font-semibold text-muted-foreground">{label}</h2>
        <ol class="rounded-lg border bg-card px-4 pb-1 pt-4">
          <li
            :for={entry <- entries}
            id={"entry-#{entry.id}"}
            class="group flex items-stretch gap-3"
            data-role="activity-entry"
          >
            <div class="flex flex-col items-center" aria-hidden="true">
              <.icon_badge icon={entry.icon} color={entry.color} />
              <span class="my-1 w-px flex-1 bg-border group-last:invisible" />
            </div>
            <div class="min-w-0 flex-1 pb-5 pt-1.5">
              <p class="text-sm leading-snug text-muted-foreground">
                <span class="font-medium text-foreground">{entry.who}</span>
                {entry.words}
                <span :if={entry.name} class="break-words font-medium text-foreground">
                  {entry.name}
                </span>
                <span
                  :if={entry.detail}
                  class="ml-1 inline-block rounded-md bg-muted px-1.5 py-0.5 text-xs text-foreground"
                >
                  {entry.detail}
                </span>
              </p>
              <p
                :if={entry.place}
                class="mt-0.5 flex items-center gap-1 text-xs text-muted-foreground"
              >
                <.icon name="hero-folder-mini" class="size-3" /> {entry.place}
              </p>
            </div>
            <time
              class="shrink-0 pt-1.5 text-xs tabular-nums text-muted-foreground"
              title={entry.title}
            >
              {entry.time}
            </time>
          </li>
        </ol>
      </section>
    </div>
    """
  end
end
