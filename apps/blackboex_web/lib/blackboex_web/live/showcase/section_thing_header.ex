defmodule BlackboexWeb.Showcase.Sections.ThingHeader do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.FlowHeader
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.thing_header kind={:tables} thing={@table} scope={@current_scope}>
    <:badge><.badge variant="secondary" size="xs">12 rows</.badge></:badge>
    <:actions>
      <.header_action icon="hero-view-columns" label="Columns" navigate={@columns_path} />
      <.button variant="primary" size="sm" patch={@new_path}>New row</.button>
    </:actions>
  </.thing_header>
  """

  @id "00000000-0000-0000-0000-000000000001"
  @flow %{id: @id, name: "User onboarding", status: "active"}
  @scope %{
    user: nil,
    organization: %{id: @id, slug: "acme"},
    project: %{id: @id, slug: "sales"},
    membership: nil,
    project_membership: nil
  }

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, flow: @flow, scope: @scope)

    ~H"""
    <.section_header
      title="Thing Header"
      description="The header of the screen of one thing: back to its list, its name, how it is and what to do with it. The name opens a search to go to another thing of the same kind."
      module="BlackboexWeb.Components.Shared.ThingHeader"
    />
    <div class="space-y-10">
      <.showcase_block title="In the flow editor" code={@code_0}>
        <div class="rounded-lg border">
          <.flow_header flow={@flow} scope={@scope} path="#" save_status={:saved} chat_open />
        </div>
      </.showcase_block>
    </div>
    """
  end
end
