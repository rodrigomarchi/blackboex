defmodule BlackboexWeb.Showcase.Sections.LocalTime do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.local_time id="created" at={@thing.inserted_at} />
  <.local_time id="created-day" at={@thing.inserted_at} show="day" />
  <.local_time id="started" at={@run.started_at} show="clock" />
  <.local_time id="ended" at={nil} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, at: ~U[2026-12-30 17:02:11Z])

    ~H"""
    <.section_header
      title="Local time"
      description="A moment in the time zone of who reads it. The title has it in UTC."
      module="BlackboexWeb.Components.Shared.LocalTime"
    />
    <div class="space-y-10">
      <.showcase_block title="What it shows" code={@code_0}>
        <div class="flex flex-wrap gap-6 text-sm">
          <.local_time id="showcase-moment" at={@at} />
          <.local_time id="showcase-day" at={@at} show="day" />
          <.local_time id="showcase-clock" at={@at} show="clock" />
          <.local_time id="showcase-none" at={nil} />
        </div>
      </.showcase_block>
    </div>
    """
  end
end
