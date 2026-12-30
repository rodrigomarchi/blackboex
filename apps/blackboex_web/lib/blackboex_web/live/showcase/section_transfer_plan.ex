defmodule BlackboexWeb.Showcase.Sections.TransferPlan do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.TransferPlan
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.transfer_route title="Orders" from="Staging" to="Production" />
  <.transfer_plan plan={Flows.plan_transfer(package, project)} base={project_path(scope, "")} />
  """

  @code_1 ~S"""
  <.package_contents package={Flows.pack(flow)} />
  """

  @flow %{slug: "orders", name: "Orders", definition: %{"nodes" => [%{}, %{}, %{}, %{}]}}
  @table %{
    slug: "customers",
    name: "Customers",
    columns: [%{name: "email", type: "text"}, %{name: "plan", type: "choice"}]
  }
  @api %{slug: "price", name: "Price", files: [%{}, %{}]}
  @manual %{slug: "manual", name: "Manual", language: "english"}

  @changes %{
    steps: [
      %{
        id: "n2",
        type: "delay",
        name: "Wait",
        change: :changed,
        fields: [%{name: "duration_ms", lines: [del: ["1000"], ins: ["5000"]]}]
      }
    ],
    connections: [],
    moved: 0
  }

  @plan %{
    project: %{name: "Production"},
    items: [
      %{kind: "flow", entry: @flow, action: :update, changes: @changes},
      %{kind: "api", entry: @api, action: :create, changes: nil},
      %{
        kind: "table",
        entry: @table,
        action: :update,
        changes: %{columns: @table.columns, options: []}
      },
      %{kind: "knowledge", entry: @manual, action: :same, changes: nil},
      %{
        kind: "table",
        entry: %{@table | slug: "stock", name: "Stock"},
        action: :conflict,
        changes: [%{column: "count", type: "text", needs: "number"}]
      }
    ],
    missing: %{env: ["CRM_TOKEN"], ai: true, steps: [%{flow: "Orders", step: "Find"}]}
  }

  @package %{flows: [@flow], apis: [@api], tables: [@table], collections: [@manual]}

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1, plan: @plan, package: @package)

    ~H"""
    <.section_header
      title="Transfer Plan"
      description="What a flow takes with it to another project or to a file: what is new, what changes and what is missing there."
      module="BlackboexWeb.Components.FlowEditor.TransferPlan"
    />
    <div class="space-y-10">
      <.showcase_block title="To another project" code={@code_0}>
        <div class="space-y-4">
          <.transfer_route title="Orders" from="Staging" to="Production" />
          <.transfer_plan plan={@plan} base="#" />
        </div>
      </.showcase_block>
      <.showcase_block title="What is in a file" code={@code_1}>
        <.package_contents package={@package} />
      </.showcase_block>
    </div>
    """
  end
end
