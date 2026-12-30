defmodule BlackboexWeb.Showcase.Sections.ActivityFeed do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ActivityFeed
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.activity_feed days={[{"Today", [%{id: 1, icon: "hero-key-mini", color: "accent-amber", who: "ana@example.com",
    words: "created the API key", name: "Site", detail: "Prices", place: "Shop", time: "14:02", title: "..."}]}]} />
  """

  @days [
    {"Today",
     [
       %{
         id: 1,
         icon: "hero-key-mini",
         color: "accent-amber",
         who: "ana@example.com",
         words: "created the API key",
         name: "Site",
         detail: "Prices",
         place: "Shop",
         time: "14:02",
         title: "2026-12-30 17:02:11 UTC from 203.0.113.7"
       },
       %{
         id: 2,
         icon: "hero-arrow-right-end-on-rectangle-mini",
         color: "accent-sky",
         who: "ana@example.com",
         words: "logged in",
         name: nil,
         detail: nil,
         place: nil,
         time: "13:58",
         title: "2026-12-30 16:58:40 UTC from 203.0.113.7"
       }
     ]},
    {"Yesterday",
     [
       %{
         id: 3,
         icon: "hero-user-group-mini",
         color: "accent-blue",
         who: "leo@example.com",
         words: "changed the role of",
         name: "ana@example.com",
         detail: "member \u2192 admin",
         place: nil,
         time: "09:15",
         title: "2026-12-29 12:15:03 UTC from 198.51.100.4"
       }
     ]}
  ]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, days: @days)

    ~H"""
    <.section_header
      title="Activity Feed"
      description="Who did what, one day after another. Each entry reads as a sentence."
      module="BlackboexWeb.Components.Shared.ActivityFeed"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <.activity_feed days={@days} />
      </.showcase_block>
    </div>
    """
  end
end
