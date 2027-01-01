defmodule BlackboexWeb.FlowLive.Components.SchemaBuilderTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :unit

  import BlackboexWeb.FlowLive.Components.SchemaBuilder

  defp html(field) do
    render_component(&schema_builder/1,
      schema_id: "state_schema",
      fields: [field],
      show_initial_value: true
    )
  end

  defp object(name, fields),
    do: %{"name" => name, "type" => "object", "constraints" => %{}, "fields" => fields}

  test "shows an object, with the fields inside of it" do
    html = html(object("order", [%{"name" => "customer", "type" => "string"}]))
    assert html =~ "order"
    assert html =~ "customer"
  end

  test "shows an object that nobody described" do
    assert html(%{"name" => "saved", "type" => "object", "initial_value" => %{}}) =~ "saved"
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
end
