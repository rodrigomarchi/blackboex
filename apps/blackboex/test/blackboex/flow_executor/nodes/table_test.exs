defmodule Blackboex.FlowExecutor.Nodes.TableTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowExecutor.Nodes.Table
  alias Blackboex.Tables

  setup [:create_user_and_org, :create_project, :create_table]

  setup %{user: user, org: org, project: project},
    do: %{flow: flow_fixture(%{user: user, org: org, project: project})}

  defp node(table, data),
    do: {"table", Map.merge(%{"name" => "Table", "table_id" => table.id}, data)}

  defp run(ctx, data, input \\ %{}, others \\ []) do
    definition = linear_definition([node(ctx.table, data) | others])
    ctx.flow |> set_definition!(definition) |> FlowExecutor.execute_sync(input)
  end

  defp matching(column, value, operator \\ "eq"),
    do: [%{"column" => column, "operator" => operator, "value" => value}]

  defp names(table) do
    {:ok, rows} = Tables.list_rows(table, sort: {:asc, "name"})
    Enum.map(rows, & &1.data["name"])
  end

  test "adds a row with the values of the flow", %{table: table} = ctx do
    values = %{"name" => "{{input.person.name}} Lima", "age" => "{{input.age}}"}
    data = %{"operation" => "insert", "values" => values}

    assert {:ok, %{output: row}} = run(ctx, data, %{"person" => %{"name" => "Ana"}, "age" => 30})
    assert %{"name" => "Ana Lima", "age" => 30, "id" => id} = row
    assert Tables.get_row(table, id).data == %{"name" => "Ana Lima", "age" => 30}
  end

  test "says what is wrong with the values", ctx do
    data = %{"operation" => "insert", "values" => %{"age" => "x"}}
    assert {:error, %{error: error}} = run(ctx, data)
    assert error =~ "name is required"
    assert error =~ "age must be a number"
  end

  test "finds a list, or the first row", %{table: table} = ctx do
    for {name, age} <- [{"Ana", 30}, {"Bia", 20}, {"Caio", 9}],
        do: row_fixture(table, %{"name" => name, "age" => age})

    data = %{"filters" => matching("age", "{{input.min}}", "gte"), "sort" => "age"}
    assert {:ok, %{output: rows}} = run(ctx, data, %{"min" => 10})
    assert Enum.map(rows, & &1["name"]) == ["Bia", "Ana"]

    first = Map.merge(data, %{"result" => "first", "sort_direction" => "desc"})
    assert {:ok, %{output: %{"name" => "Ana"}}} = run(ctx, first, %{"min" => 10})
    assert {:ok, %{output: nil}} = run(ctx, first, %{"min" => 99})
  end

  test "a filter without a value is an error, never every row", %{table: table} = ctx do
    row_fixture(table, %{"name" => "Ana"})
    data = %{"operation" => "delete", "filters" => matching("email", "{{input.email}}")}
    assert {:error, %{error: "the condition of email has no value"}} = run(ctx, data)
    assert names(table) == ["Ana"]
  end

  test "changes the rows that match, all or none", %{table: table} = ctx do
    row_fixture(table, %{"name" => "Ana", "plan" => "free"})
    row_fixture(table, %{"name" => "Bia", "plan" => "free"})
    update = %{"operation" => "update", "filters" => matching("plan", "free")}

    assert {:ok, %{output: %{"count" => 2}}} =
             run(ctx, Map.put(update, "values", %{"plan" => "paid"}))

    # The second row repeats the email of the first
    wrong = %{update | "filters" => matching("plan", "paid")}
    assert {:error, %{error: _}} = run(ctx, Map.put(wrong, "values", %{"email" => "a@b.c"}))
    assert {:ok, 0} = Tables.count_rows(table, filters: matching("email", nil, "not_empty"))
  end

  test "adds the row that is missing", %{table: table} = ctx do
    data = %{
      "operation" => "update",
      "filters" => matching("email", "{{input.email}}"),
      "values" => %{"name" => "{{input.name}}", "email" => "{{input.email}}"},
      "insert_missing" => true
    }

    assert {:ok, _} = run(ctx, data, %{"email" => "a@b.c", "name" => "Ana"})
    assert {:ok, _} = run(ctx, data, %{"email" => "a@b.c", "name" => "Ana Lima"})
    assert names(table) == ["Ana Lima"]
  end

  test "deletes", %{table: table} = ctx do
    row = row_fixture(table, %{"name" => "Ana"})
    row_fixture(table, %{"name" => "Bia"})
    data = %{"operation" => "delete", "filters" => matching("id", row.id)}
    assert {:ok, %{output: %{"count" => 1}}} = run(ctx, data)
    assert names(table) == ["Bia"]
  end

  test "of another project does not exist", ctx do
    other = %{ctx | table: table_fixture()}
    assert {:error, %{error: error}} = run(other, %{})
    assert error =~ "does not exist in the project"
  end

  test "runs again after a deploy without a second row", %{table: table} do
    context = %{project_id: table.project_id, node_execution_id: Ecto.UUID.generate()}

    options = [
      table_id: table.id,
      operation: "insert",
      filters: [],
      values: %{"name" => "Ana"},
      state_key: "table"
    ]

    arguments = %{input: %{}, state: %{}}
    assert Table.run(arguments, context, options) == Table.run(arguments, context, options)
    assert names(table) == ["Ana"]
  end

  test "removes the row when the flow fails later, if asked", %{table: table} = ctx do
    fail = [{"elixir_code", %{"name" => "Fail", "code" => ~s|raise "no"|}}]
    data = %{"operation" => "insert", "values" => %{"name" => "Ana"}}
    assert {:error, _} = run(ctx, data, %{}, fail)
    assert names(table) == ["Ana"]
    assert {:error, _} = run(ctx, Map.put(data, "undo", true), %{}, fail)
    assert names(table) == ["Ana"]
  end

  test "the test of a fix reads the table and does not change it", %{table: table} = ctx do
    row_fixture(table, %{"name" => "Ana"})
    fail = {"elixir_code", %{"name" => "Fail", "code" => ~s|raise "no"|}}
    works = {"elixir_code", %{"name" => "Fail", "code" => "input"}}
    insert = node(table, %{"operation" => "insert", "values" => %{"name" => "Bia"}})

    definition = &linear_definition([node(table, %{}), &1, insert])
    failed = ended_execution_fixture(%{flow: ctx.flow, definition: definition.(fail)})

    {:ok, test} = FlowExecutor.test_fix(failed, definition.(works))
    assert {:ok, %{halted: true}} = FlowExecutor.execute(test.id)
    assert names(table) == ["Ana"]

    assert {:ok, %{output: %{"name" => "Bia"}}} = FlowExecutor.allow_call(test, "n4")
    assert FlowExecutions.get_execution(test.id).status == "completed"
  end
end
