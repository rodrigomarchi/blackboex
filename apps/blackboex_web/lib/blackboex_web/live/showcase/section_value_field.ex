defmodule BlackboexWeb.Showcase.Sections.ValueField do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ValueField
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.value_field id="f-name" name="f[name]" type="text" label="Name" required />
  <.value_field id="f-plan" name="f[plan]" type="choice" label="Plan" options={["Free", "Pro"]} />
  <.value_field id="f-since" name="f[since]" type="date" label="Since" help="The first order" />
  <.value_field id="f-age" name="f[age]" type="number" label="Age" value="x" error="must be a number" />
  <.value_field id="f-size" name="f[size]" type="choice" label="Size" options={~w(S M L)} pills />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Value Field"
      description="A field for a value whose type comes from data: a column of a table, or a field of a form."
      module="BlackboexWeb.Components.Shared.ValueField"
    />
    <div class="space-y-10">
      <.showcase_block title="Types, help and error" code={@code_0}>
        <div class="max-w-sm space-y-4">
          <.value_field id="f-name" name="f[name]" type="text" label="Name" required />
          <.value_field
            id="f-plan"
            name="f[plan]"
            type="choice"
            label="Plan"
            options={["Free", "Pro"]}
          />
          <.value_field
            id="f-since"
            name="f[since]"
            type="date"
            label="Since"
            help="The first order"
          />
          <.value_field
            id="f-age"
            name="f[age]"
            type="number"
            label="Age"
            value="x"
            error="must be a number"
          />
          <.value_field
            id="f-size"
            name="f[size]"
            type="choice"
            label="Size"
            options={~w(S M L)}
            pills
          />
        </div>
      </.showcase_block>
    </div>
    """
  end
end
