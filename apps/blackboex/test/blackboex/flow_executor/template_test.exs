defmodule Blackboex.FlowExecutor.TemplateTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Files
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

  describe "files" do
    test "link is an address that anyone can open for some days" do
      file = file_fixture()
      input = %{"doc" => Files.reference(file)}
      arguments = %{input: input, state: %{}, project_id: file.project_id}

      link = Template.render("{{input.doc.link}}", arguments)
      token = link |> String.split("/d/") |> List.last()
      assert Files.get_shared(token).id == file.id
      # The same address again, so what somebody already sent works
      assert Template.render("{{input.doc.link}}", arguments) == link

      assert Template.render("{{input.doc.link}}", %{arguments | project_id: project_fixture().id}) ==
               ""

      # Data of another system can have its own link
      other = %{input: %{"file_id" => "x", "link" => "there"}, state: %{}, project_id: "x"}
      assert Template.render("{{input.link}}", other) == "there"
    end

    test "values/2 gives what the placeholders have" do
      arguments = %{input: %{"a" => %{"b" => 1}}, state: %{"c" => [2]}}
      assert Template.values("{{input.a}} and {{state.c}}", arguments) == [%{"b" => 1}, [2]]
    end
  end
end
