defmodule BlackboexWeb.Showcase.Sections.DayTimeline do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.DayTimeline
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.day_timeline
    now={~U[2026-01-05 12:00:00Z]}
    local_now={~N[2026-01-05 09:00:00]}
    icon="hero-arrow-path-micro"
    class="text-accent-cyan"
    lanes={[
      %{name: "Every 5 minutes", marks: [], full: true},
      %{name: "Backup", marks: [{~U[2026-01-06 05:30:00Z], "02:30"}], full: false}
    ]}
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Day Timeline"
      description="The next 24 hours, with a lane for each thing and a mark for each time something happens."
      module="BlackboexWeb.Components.Shared.DayTimeline"
    />
    <div class="space-y-10">
      <.showcase_block title="Lanes" code={@code_0}>
        <.day_timeline
          now={~U[2026-01-05 12:00:00Z]}
          local_now={~N[2026-01-05 09:00:00]}
          icon="hero-arrow-path-micro"
          class="text-accent-cyan"
          lanes={[
            %{name: "Every 5 minutes", marks: [], full: true},
            %{name: "Backup", marks: [{~U[2026-01-06 05:30:00Z], "02:30"}], full: false}
          ]}
        />
      </.showcase_block>
    </div>
    """
  end
end
