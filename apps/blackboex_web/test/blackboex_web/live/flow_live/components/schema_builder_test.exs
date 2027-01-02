defmodule BlackboexWeb.FlowLive.Components.SchemaBuilderTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import BlackboexWeb.FlowLive.Components.SchemaBuilder

  defp html(field, attrs \\ []) do
    render_component(&schema_builder/1, [schema_id: "state_schema", fields: [field]] ++ attrs)
  end

  defp state(field), do: html(field, rules: false, show_initial_value: true)

  defp object(name, fields),
    do: %{"name" => name, "type" => "object", "constraints" => %{}, "fields" => fields}

  test "shows an object, with the fields inside of it" do
    html = html(object("order", [%{"name" => "customer", "type" => "string"}]))
    assert html =~ "order"
    assert html =~ "customer"
  end

  test "shows an object that nobody described" do
    assert state(%{"name" => "saved", "type" => "object", "initial_value" => %{}}) =~ "saved"
  end

  test "shows a list of objects" do
    constraints = %{
      "item_type" => "object",
      "item_fields" => [%{"name" => "sku", "type" => "string"}]
    }

    assert html(%{"name" => "items", "type" => "array", "constraints" => constraints}) =~ "sku"
  end

  test "stops at the last level" do
    deep = object("one", [object("two", [object("three", [object("four", [])])])])
    html = html(deep)
    assert html =~ "three"
    refute html =~ "four"
  end

  test "says what each type and each rule is" do
    html = html(%{"name" => "size", "type" => "string", "required" => true})

    for text <- ["Text", "Whole number", "Yes or no", "List", "Required", "Rules"],
        do: assert(html =~ text)

    for text <- ["Shortest", "Longest", "Only these values", "Remove size"],
        do: assert(html =~ text)

    assert html =~ ~s(aria-checked="true")
  end

  test "a new field waits for its name" do
    assert html(%{"name" => "", "type" => "string"}) =~ "phx-mounted"
    refute html(%{"name" => "size", "type" => "string"}) =~ "phx-mounted"
  end

  test "a variable has a first value, and not the rules that the flow does not check" do
    html = state(%{"name" => "total", "type" => "integer", "initial_value" => 0})
    assert html =~ "Starts with"
    refute html =~ "Required"
    refute html =~ "Smallest"
  end

  test "the type of a field is in a form, so the browser sends it" do
    html = html(%{"name" => "size", "type" => "string"})
    form = "form[phx-change=schema_update_field][phx-value-prop=type] select[name=value]"
    assert html |> LazyHTML.from_fragment() |> LazyHTML.query(form) |> Enum.count() == 1
  end
end
