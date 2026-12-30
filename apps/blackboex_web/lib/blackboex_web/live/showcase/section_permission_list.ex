defmodule BlackboexWeb.Showcase.Sections.PermissionList do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.PermissionList
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.permission_list
    items={@tools}
    event="toggle_tool"
    option_event="toggle_tool_approval"
    choice_event="toggle_tool_action"
    option_label="Ask a person first"
  >
    <:empty>There is nothing to allow yet.</:empty>
  </.permission_list>
  """

  @items [
    %{
      type: "table",
      id: "0",
      name: "Customers",
      description: "Who buys, and how to reach them",
      icon: "hero-table-cells",
      color: "accent-teal",
      checked: true,
      option: false,
      choices: [
        %{value: "find", label: "Read", checked: true},
        %{value: "insert", label: "Add", checked: true},
        %{value: "delete", label: "Delete", checked: false}
      ]
    },
    %{
      type: "api",
      id: "1",
      name: "Refund",
      description: "Returns the money of an order",
      icon: "hero-bolt",
      color: "accent-amber",
      checked: true,
      option: true
    },
    %{
      type: "flow",
      id: "2",
      name: "Notify the team",
      description: nil,
      icon: "hero-arrow-path-rounded-square",
      color: "accent-violet",
      checked: false,
      option: false
    }
  ]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, items: @items)

    ~H"""
    <.section_header
      title="Permission List"
      description="Things to allow. What is allowed can say what exactly, and have a second option, such as asking a person first."
      module="BlackboexWeb.Components.Shared.PermissionList"
    />
    <div class="space-y-10">
      <.showcase_block title="Basic" code={@code_0}>
        <.permission_list
          items={@items}
          event="toggle_tool"
          option_event="toggle_tool_approval"
          choice_event="toggle_tool_action"
          option_label="Ask a person first"
        >
          <:empty>There is nothing to allow yet.</:empty>
        </.permission_list>
      </.showcase_block>
    </div>
    """
  end
end
