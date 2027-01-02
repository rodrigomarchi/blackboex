defmodule BlackboexWeb.Showcase.Sections.RunModal do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.InputFields
  import BlackboexWeb.Showcase.Helpers

  @code ~S"""
  <.run_drawer show input={@flow_input} uploads={@uploads} running={@running} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns =
      assign(assigns,
        code: @code,
        fields: flow_input([field("name", "text"), field("size", "choice", ~w(S M L))]),
        json: flow_input([])
      )

    ~H"""
    <.section_header
      title="RunDrawer"
      description="Runs a flow by hand, with the fields of its Start step. The input is JSON when it has none. After it, the executions drawer shows the result."
      module="BlackboexWeb.Components.FlowEditor.RunDrawer"
    />
    <div class="space-y-10">
      <.showcase_block title="The fields of the Start step" code={@code}>
        <div class="max-w-sm">
          <.input_fields id="showcase-fields" input={@fields} />
        </div>
      </.showcase_block>
      <.showcase_block title="Without fields">
        <div class="max-w-sm">
          <.input_fields id="showcase-any" input={@json} />
        </div>
      </.showcase_block>
    </div>
    """
  end

  defp flow_input(fields),
    do: %{
      fields: fields,
      values: %{"size" => "M"},
      others: %{},
      json: "{}",
      errors: %{},
      error: nil
    }

  defp field(name, type, options \\ []) do
    %{
      name: name,
      type: type,
      label: String.capitalize(name),
      options: options,
      required: true,
      max_files: 0
    }
  end
end
