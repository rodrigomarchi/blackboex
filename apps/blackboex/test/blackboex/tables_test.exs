defmodule Blackboex.TablesTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Files
  alias Blackboex.Tables

  @moduletag :integration

  setup [:create_user_and_org, :create_project, :create_table]

  defp columns(table), do: Enum.map(table.columns, &Map.from_struct/1)
  defp names({:ok, rows}), do: Enum.map(rows, & &1.data["name"])

  defp find(table, filters, opts \\ []) do
    filters = for {c, o, v} <- filters, do: %{"column" => c, "operator" => o, "value" => v}
    table |> Tables.list_rows([filters: filters, sort: {:asc, "name"}] ++ opts) |> names()
  end

  describe "tables" do
    test "belong to a project", %{project: project, table: table} do
      other = project_fixture()
      assert Enum.map(Tables.list(project.id), & &1.id) == [table.id]
      assert Tables.get(project.id, table.id).id == table.id
      assert Tables.get_by_slug(project.id, table.slug).id == table.id
      assert Tables.get(other.id, table.id) == nil
      assert Tables.get(project.id, "nothing") == nil
    end

    test "count their rows", %{project: project, table: table} do
      assert Tables.row_counts(project.id) == %{}
      row_fixture(table, %{"name" => "Ana"})
      assert Tables.row_counts(project.id) == %{table.id => 1}
    end

    test "need columns that can be told apart", %{project: project} do
      assert {:error, changeset} = Tables.create(project, %{name: "A", columns: []})
      assert %{columns: [_]} = errors_on(changeset)

      two = [%{name: "a"}, %{name: "a"}]
      assert {:error, changeset} = Tables.create(project, %{name: "A", columns: two})
      assert "there are two columns named a" in errors_on(changeset).columns

      for column <- [%{name: "Full name"}, %{name: "id"}, %{name: "a", type: "choice"}] do
        assert {:error, %{valid?: false}} =
                 Tables.create(project, %{name: "A", columns: [column]})
      end
    end

    test "do not repeat a name in the project", %{project: project, table: table} do
      attrs = %{name: table.name, columns: [%{name: "a"}]}
      assert {:error, changeset} = Tables.create(project, attrs)
      assert "is already the name of another table" in errors_on(changeset).name
      assert {:ok, _table} = Tables.create(project_fixture(), attrs)
    end
  end

  describe "values" do
    test "become what the column keeps", %{project: project} do
      types = ~w(text long_text number boolean date datetime json)
      columns = Enum.map(types, &%{name: &1, type: &1})
      table = table_fixture(%{project: project, columns: columns})

      row =
        row_fixture(table, %{
          "text" => 5,
          "long_text" => "",
          "number" => " 1.5 ",
          "boolean" => "true",
          "date" => "2026-12-31",
          "datetime" => "2026-12-31T15:00:00-03:00",
          "json" => %{"a" => [1]}
        })

      assert Tables.get_row(table, row.id).data == %{
               "text" => "5",
               "number" => 1.5,
               "boolean" => true,
               "date" => "2026-12-31",
               "datetime" => "2026-12-31T18:00:00Z",
               "json" => %{"a" => [1]}
             }

      assert {:error, errors} =
               Tables.insert_row(table, %{
                 "text" => [],
                 "number" => "x",
                 "boolean" => "maybe",
                 "date" => "31/12/2026",
                 "datetime" => 5,
                 "other" => 1
               })

      assert errors |> Map.keys() |> Enum.sort() == ~w(boolean date datetime number other text)
    end

    test "are required, unique and one of the options", %{table: table} do
      row = row_fixture(table, %{"name" => "Ana", "email" => "ana@example.com"})

      assert {:error, errors} =
               Tables.insert_row(table, %{"email" => "a@example.com", "plan" => "gold"})

      assert errors == %{"name" => "is required", "plan" => "must be one of: free, paid"}

      again = %{"name" => "Bia", "email" => "ana@example.com"}
      assert {:error, %{"email" => "is already in" <> _}} = Tables.insert_row(table, again)

      # The row itself does not count, and neither do the empty ones
      assert {:ok, _row} = Tables.update_row(table, row.id, %{"name" => "Ana Maria"})
      row_fixture(table, %{"name" => "Bia"})
      row_fixture(table, %{"name" => "Caio"})
    end

    test "with a null character are refused", %{table: table} do
      assert {:error, %{"base" => _}} = Tables.insert_row(table, %{"name" => "a\0b"})
    end
  end

  describe "rows" do
    test "are changed in part, and deleted", %{table: table} do
      row = row_fixture(table, %{"name" => "Ana", "age" => 30})
      assert {:ok, row} = Tables.update_row(table, row.id, %{"age" => nil, "plan" => "paid"})
      assert row.data == %{"name" => "Ana", "plan" => "paid"}
      assert %{"id" => _, "name" => "Ana", "inserted_at" => _} = Tables.row_map(row)

      assert {:ok, _row} = Tables.delete_row(table, row.id)
      assert Tables.delete_row(table, row.id) == {:error, :not_found}
      assert Tables.update_row(table, row.id, %{}) == {:error, :not_found}
    end

    test "of another table are not found", %{project: project, table: table} do
      row = row_fixture(table_fixture(%{project: project}), %{"name" => "Ana"})
      assert Tables.get_row(table, row.id) == nil
      assert Tables.delete_row(table, row.id) == {:error, :not_found}
    end

    test "with the same id are added once", %{table: table} do
      id = Ecto.UUID.generate()
      assert {:ok, one} = Tables.insert_row(table, %{"name" => "Ana"}, id: id)
      assert {:ok, two} = Tables.insert_row(table, %{"name" => "Ana"}, id: id)
      assert one.id == two.id
      assert Tables.count_rows(table) == {:ok, 1}
    end

    test "are added together or not at all", %{table: table} do
      wrong = [%{"name" => "Ana"}, %{"age" => 1}]
      assert {:error, {2, %{"name" => "is required"}}} = Tables.insert_rows(table, wrong)
      assert Tables.count_rows(table) == {:ok, 0}
      assert {:ok, 2} = Tables.insert_rows(table, [%{"name" => "Ana"}, %{"name" => "Bia"}])
    end
  end

  describe "finding rows" do
    setup %{table: table} do
      row_fixture(table, %{"name" => "Ana", "age" => 9, "plan" => "free"})
      row_fixture(table, %{"name" => "Bia", "age" => 30, "plan" => "paid"})
      row_fixture(table, %{"name" => "100%", "age" => 200})
      :ok
    end

    test "by each operator", %{table: table} do
      assert find(table, [{"name", "eq", "Ana"}]) == ["Ana"]
      assert find(table, [{"plan", "neq", "paid"}]) == ["100%", "Ana"]
      assert find(table, [{"name", "contains", "%"}]) == ["100%"]
      assert find(table, [{"name", "contains", "bI"}]) == ["Bia"]
      # As numbers, not as texts
      assert find(table, [{"age", "gt", "30"}]) == ["100%"]
      assert find(table, [{"age", "gte", 30}, {"plan", "eq", "paid"}]) == ["Bia"]
      assert find(table, [{"age", "lt", 30}]) == ["Ana"]
      assert find(table, [{"age", "lte", 30}]) == ["Ana", "Bia"]
      assert find(table, [{"plan", "empty", nil}]) == ["100%"]
      assert find(table, [{"plan", "not_empty", nil}]) == ["Ana", "Bia"]
      assert find(table, [{"plan", "eq", ""}]) == ["100%"]
    end

    test "with a text, an order and a page", %{table: table} do
      assert table |> Tables.list_rows(search: "pai") |> names() == ["Bia"]
      assert table |> Tables.list_rows(sort: {:desc, "age"}) |> names() == ["100%", "Bia", "Ana"]
      assert table |> Tables.list_rows(limit: 1, offset: 1) |> names() == ["Bia"]
      assert Tables.count_rows(table, search: "a") == {:ok, 2}
    end

    test "says what is wrong with the request", %{table: table} do
      for filter <- [
            %{"column" => "x"},
            %{"column" => "age", "operator" => "like"},
            %{"column" => "age", "value" => "x"},
            %{"column" => "age", "operator" => "gt"},
            %{}
          ] do
        assert {:error, %{"base" => _}} = Tables.list_rows(table, filters: [filter])
      end

      assert {:error, %{"base" => _}} = Tables.list_rows(table, sort: {:asc, "x"})
    end
  end

  describe "changing the columns" do
    test "keeps the values of a column with another name", %{table: table} do
      row = row_fixture(table, %{"name" => "Ana", "age" => 30})
      [name | others] = columns(table)

      assert {:ok, table} =
               Tables.update(table, %{columns: [%{name | name: "full_name"} | others]})

      assert Tables.get_row(table, row.id).data == %{"full_name" => "Ana", "age" => 30}
    end

    test "two columns can swap their names", %{project: project} do
      table = table_fixture(%{project: project, columns: [%{name: "a"}, %{name: "b"}]})
      row = row_fixture(table, %{"a" => "1", "b" => "2"})
      [a, b] = columns(table)
      {:ok, table} = Tables.update(table, %{columns: [%{a | name: "b"}, %{b | name: "a"}]})
      assert Tables.get_row(table, row.id).data == %{"b" => "1", "a" => "2"}
    end

    test "converts and removes values", %{table: table} do
      row = row_fixture(table, %{"name" => "Ana", "email" => "a@example.com", "age" => 30})
      [name, _email, age, _plan] = columns(table)
      assert {:ok, table} = Tables.update(table, %{columns: [name, %{age | type: "text"}]})
      assert Tables.get_row(table, row.id).data == %{"name" => "Ana", "age" => "30"}
    end

    test "changes nothing when a row does not fit", %{table: table} do
      row_fixture(table, %{"name" => "Ana", "age" => 30})
      row_fixture(table, %{"name" => "Ana"})
      [name, email, age, plan] = columns(table)

      for {column, message} <- [
            {%{name | type: "number"}, "name: 2 rows with a value that does not fit"},
            {%{name | unique: true}, "name: 1 row with a repeated value"}
          ] do
        assert {:error, changeset} = Tables.update(table, %{columns: [column, email, age, plan]})
        assert message in errors_on(changeset).columns
      end

      required = [name, email, %{age | required: true}, plan]
      assert {:error, changeset} = Tables.update(table, %{columns: required})
      assert "age: 1 row without a value" in errors_on(changeset).columns
      assert Tables.get(table.project_id, table.id).columns == table.columns
    end

    test "the name in code does not change with the name", %{table: table} do
      assert {:ok, changed} = Tables.update(table, %{name: "Clients"})
      assert {changed.name, changed.slug} == {"Clients", table.slug}
    end
  end

  describe "CSV" do
    defp export(table, opts \\ []) do
      {:ok, query} = Tables.export_query(table, opts)
      table |> Tables.export_csv(query, [], &[&2, &1]) |> IO.iodata_to_binary()
    end

    test "exports only the rows of some conditions, in an order", %{table: table} do
      for {name, age} <- [{"Ana", 30}, {"Bia", 20}, {"Caio", "9.0"}],
          do: row_fixture(table, %{"name" => name, "age" => age})

      filters = [%{"column" => "age", "operator" => "lt", "value" => "25"}]
      csv = export(table, filters: filters, sort: {:asc, "age"})
      assert [_names, "Caio,,9," <> _, "Bia,,20," <> _, ""] = String.split(csv, "\r\n")
      assert {:error, %{"base" => _}} = Tables.export_query(table, sort: {:asc, "gone"})
    end

    test "goes out and comes back the same", %{project: project, table: table} do
      rows = [
        %{"name" => "Lima, \"Ana\"", "age" => 30, "plan" => "free"},
        %{"name" => "=1+1\nline", "email" => "a@b.c"},
        %{"name" => "Zoë"}
      ]

      for row <- rows, do: row_fixture(table, row)
      csv = export(table)
      assert csv =~ "name,email,age,plan\r\n"
      assert csv =~ ~s("'=1+1\nline",a@b.c,,\r\n)

      copy = table_fixture(%{project: project})
      assert Tables.import_csv(copy, "\uFEFF" <> csv) == {:ok, 3}
      {:ok, copied} = Tables.list_rows(copy, sort: {:asc, "inserted_at"})
      assert Enum.sort(Enum.map(copied, & &1.data)) == Enum.sort(rows)
    end

    test "accepts other separators and an end without a line", %{table: table} do
      assert Tables.import_csv(table, "name;age\nAna;30\n\nBia;20") == {:ok, 2}
      assert Tables.import_csv(table, " Name ;AGE\nEva;40") == {:ok, 1}
      assert Tables.import_csv(table, "name\tage\r\nCaio\t9\r\n") == {:ok, 1}
    end

    test "says in which row the problem is, and adds nothing", %{table: table} do
      assert Tables.import_csv(table, "name,age\nAna,30\nBia,x") ==
               {:error, "line 3: age must be a number"}

      # Lines without anything count, as in a spreadsheet
      assert {:error, "line 4: " <> _} = Tables.import_csv(table, "name,age\nAna,30\n\nBia,x")

      for content <- ["", "a,a\n1,2", "a,\n1,2", ~s(name\n"Ana), <<255, 254>>] do
        assert {:error, message} = Tables.import_csv(table, content)
        assert is_binary(message)
      end

      assert Tables.import_csv(table, "name,Colour\nAna,1") ==
               {:error, "the table has no column Colour"}

      assert Tables.count_rows(table) == {:ok, 0}
    end
  end

  describe "columns of files" do
    setup %{project: project} do
      columns = [%{name: "name"}, %{name: "proof", type: "file"}]
      %{receipts: table_fixture(%{project: project, columns: columns})}
    end

    test "keep a file of the project while the row has it", ctx do
      file = file_fixture(%{project: ctx.project, name: "a.png", content: png()})
      reference = Files.reference(file)

      row =
        row_fixture(ctx.receipts, %{"name" => "Taxi", "proof" => %{reference | "name" => "x"}})

      assert row.data["proof"] == reference
      assert %{rows: [%{id: id}]} = Files.uses(file)
      assert id == row.id

      assert export(ctx.receipts) =~ "Taxi,a.png"

      {:ok, _row} = Tables.update_row(ctx.receipts, row.id, %{"proof" => nil})
      assert Files.uses(file).rows == []
    end

    test "refuse what is not a file of the project", ctx do
      insert = &Tables.insert_row(ctx.receipts, %{"proof" => &1})
      other = Files.reference(file_fixture())
      assert {:error, %{"proof" => "is not a file of this project"}} = insert.(other)
      assert {:error, %{"proof" => "must be a file"}} = insert.("a.png")
      assert {:error, %{"proof" => "must be a file"}} = insert.(%{"file_id" => "x"})
    end

    test "a row whose file was deleted can still change", ctx do
      file = file_fixture(%{project: ctx.project})
      reference = Files.reference(file)
      row = row_fixture(ctx.receipts, %{"name" => "Taxi", "proof" => reference})
      :ok = Files.delete(file)

      assert {:ok, %{data: %{"name" => "Bus", "proof" => ^reference}}} =
               Tables.update_row(ctx.receipts, row.id, %{"name" => "Bus"})

      assert {:ok, %{data: data}} = Tables.update_row(ctx.receipts, row.id, %{"proof" => nil})
      refute Map.has_key?(data, "proof")
    end

    test "let the files go when the column leaves", ctx do
      file = file_fixture(%{project: ctx.project})
      row_fixture(ctx.receipts, %{"name" => "Taxi", "proof" => Files.reference(file)})
      [name, _proof] = columns(ctx.receipts)
      {:ok, _table} = Tables.update(ctx.receipts, %{columns: [name]})
      assert Files.uses(file).rows == []
    end
  end
end
