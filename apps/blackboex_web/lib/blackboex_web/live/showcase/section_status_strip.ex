defmodule BlackboexWeb.Showcase.Sections.StatusStrip do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.StatusStrip
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.status_strip items={[
    %{status: "completed", title: "Completed · Jan 4, 09:00", path: "/showcase"},
    %{status: "failed", title: "Failed · Jan 5, 09:00", path: "/showcase"},
    %{status: "completed", title: "Completed · Jan 6, 09:00", path: "/showcase"}
  ]} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Status Strip"
      description="The last results of something that repeats, one bar for each."
      module="BlackboexWeb.Components.Shared.StatusStrip"
    />
    <div class="space-y-10">
      <.showcase_block title="Last runs" code={@code_0}>
        <.status_strip items={[
          %{status: "completed", title: "Completed · Jan 4, 09:00", path: "/showcase"},
          %{status: "failed", title: "Failed · Jan 5, 09:00", path: "/showcase"},
          %{status: "completed", title: "Completed · Jan 6, 09:00", path: "/showcase"}
        ]} />
      </.showcase_block>
    </div>
    """
  end
end
