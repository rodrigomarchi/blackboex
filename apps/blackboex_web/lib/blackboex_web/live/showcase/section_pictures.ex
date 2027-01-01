defmodule BlackboexWeb.Showcase.Sections.Pictures do
  @moduledoc false

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Pictures
  import BlackboexWeb.Components.Shared.PillLink
  import BlackboexWeb.Components.Shared.ThingCard, only: [preview_area: 1]
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.preview_area color="accent-violet">
    <.flow_picture definition={@flow.definition} />
  </.preview_area>
  <.preview_area color="accent-blue">
    <.api_picture method="POST" path="/api/acme/sales/quote" response={%{"total" => 42}} />
  </.preview_area>
  <.preview_area color="accent-emerald"><.code_picture code={@playground.code} /></.preview_area>
  <.preview_area color="accent-sky"><.page_picture content={@page.content} /></.preview_area>
  """

  @code_1 ~S|<.pill_link patch="?show=active" label="Active" count={3} current />|

  @definition %{
    "nodes" => [
      %{"id" => "1", "type" => "start", "position" => %{"x" => 0, "y" => 100}},
      %{"id" => "2", "type" => "condition", "position" => %{"x" => 300, "y" => 100}},
      %{"id" => "3", "type" => "http_request", "position" => %{"x" => 600, "y" => 0}},
      %{"id" => "4", "type" => "end", "position" => %{"x" => 600, "y" => 200}}
    ],
    "edges" => [
      %{"source" => "1", "target" => "2"},
      %{"source" => "2", "target" => "3"},
      %{"source" => "2", "target" => "4"}
    ]
  }

  @page "# Meeting notes\n\n- What we decided\n- Who does it\n\nWe talk again on Monday."

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns =
      assign(assigns, code_0: @code_0, code_1: @code_1, definition: @definition, page: @page)

    ~H"""
    <.section_header
      title="Pictures"
      description="What is inside a flow, an API, a playground and a page, for the cards of the lists and the ways to start."
      module="BlackboexWeb.Components.Shared.Pictures"
    />
    <div class="space-y-10">
      <.showcase_block title="In their place" code={@code_0}>
        <div class="grid gap-5 md:grid-cols-2">
          <.preview_area color="accent-violet" class="rounded-lg">
            <.flow_picture definition={@definition} />
          </.preview_area>
          <.preview_area color="accent-blue" class="rounded-lg">
            <.api_picture method="POST" path="/api/acme/sales/quote" response={%{"total" => 42}} />
          </.preview_area>
          <.preview_area color="accent-emerald" class="rounded-lg">
            <.code_picture code={"# Sum\nIO.puts(1 + 1)"} />
          </.preview_area>
          <.preview_area color="accent-sky" class="rounded-lg">
            <.page_picture content={@page} />
          </.preview_area>
        </div>
        <div class="mt-4"><.paper_picture content={@page} /></div>
      </.showcase_block>

      <.showcase_block title="Pill link" code={@code_1}>
        <nav class="flex gap-1" aria-label="Example">
          <.pill_link patch="?" label="All" current={false} />
          <.pill_link patch="?" label="Active" count={3} current />
        </nav>
      </.showcase_block>
    </div>
    """
  end
end
