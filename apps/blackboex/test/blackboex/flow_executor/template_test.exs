defmodule Blackboex.FlowExecutor.TemplateTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.FlowExecutor.Template

  @arguments %{
    input: %{"customer" => %{"name" => "Ana"}, "items" => [%{"id" => 7}], "paid" => false},
    state: %{"total" => 12.5}
  }

  test "fills values at any depth" do
    assert Template.render("{{input.customer.name}} {{ state.total }}", @arguments) == "Ana 12.5"
    assert Template.render("{{input.items.0.id}} {{input.paid}}", @arguments) == "7 false"
  end

  test "objects, lists and the whole input become JSON" do
    assert Template.render("{{input.customer}}", @arguments) == ~s({"name":"Ana"})
    assert Template.render("{{input}}", %{input: [1, 2], state: %{}}) == "[1,2]"
    assert Template.render("{{input}}", %{input: "hello", state: %{}}) == "hello"
  end

  test "a value that does not exist is empty" do
    template = "[{{input.a.b}}{{input.items.9}}{{input.items.x}}{{input.paid.x}}]"
    assert Template.render(template, @arguments) == "[]"
  end

  test "other texts between braces stay" do
    assert Template.render("{{env.KEY}} {{other}} {{inputs}}", @arguments) ==
             "{{env.KEY}} {{other}} {{inputs}}"
  end

  test "a placeholder alone keeps the value as it is" do
    assert Template.value("{{state.total}}", @arguments) == 12.5
    assert Template.value(" {{input.paid}} ", @arguments) == false
    assert Template.value("{{input.items}}", @arguments) == [%{"id" => 7}]
    assert Template.value("{{input.nothing}}", @arguments) == nil
    assert Template.value("R$ {{state.total}}", @arguments) == "R$ 12.5"
    assert Template.value(3, @arguments) == 3
  end

  test "the function receives each value" do
    assert Template.render("/{{input.customer.name}}", @arguments, &String.upcase/1) == "/ANA"
  end
end
