defmodule BlackboexWeb.TableLiveTest do
  use BlackboexWeb.ConnCase, async: true

  @moduletag :liveview

  alias Blackboex.Files
  alias Blackboex.Tables

  setup [:register_and_log_in_user, :create_org, :create_project]

  setup %{org: org, project: project} do
    %{path: "/orgs/#{org.slug}/projects/#{project.slug}/tables"}
  end

  defp rows(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-role=table-row] td:first-child")
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
  end

  # It also has the conditions and the order of the page
  defp first_row_url(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-role=table-row] a")
    |> LazyHTML.attribute("href")
    |> hd()
  end

  describe "the list" do
    test "without tables, offers some to start from", ctx do
      {:ok, view, html} = live(ctx.conn, ctx.path)

      assert html =~ "Keep data in your project"
      refute_has(view, "[data-testid=list-new]")

      {:ok, _view, html} =
        view
        |> element("a[href='#{ctx.path}/new/orders']")
        |> render_click()
        |> follow_redirect(ctx.conn)

      assert html =~ "New, Paid, Sent, Canceled"
    end

    test "shows the newest rows of each table", ctx do
      people = table_fixture(%{project: ctx.project, name: "People"})
      for name <- ~w(Ana Bia Caio Davi), do: row_fixture(people, %{"name" => name})
      table_fixture(%{project: ctx.project, name: "Empty"})

      {:ok, _view, html} = live(ctx.conn, ctx.path)
      assert html =~ "Davi"
      refute html =~ "Ana"
      assert html =~ "No rows yet"
    end

    test "shows what each table has, and deletes one after asking", ctx do
      table = table_fixture(%{project: ctx.project, name: "People", description: "Who they are"})
      row_fixture(table, %{"name" => "Ana"})
      {:ok, view, html} = live(ctx.conn, ctx.path)

      assert html =~ "Who they are"
      assert view |> element("[data-role=row-count]") |> render() =~ "1"

      html = view |> element("[phx-value-verb=delete]") |> render_click()
      assert html =~ "Its 1 row goes away too"
      assert view |> element("#confirm-dialog-accept") |> render_click() =~ "People deleted."
      assert Tables.list(ctx.project.id) == []
    end

    test "never shows a table of another project", ctx do
      other = table_fixture(%{name: "Not yours"})
      {:ok, _view, html} = live(ctx.conn, ctx.path)
      refute html =~ "Not yours"

      for path <- ["#{ctx.path}/#{other.id}", "#{ctx.path}/#{other.id}/columns", "#{ctx.path}/x"] do
        assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, path)
        assert to == ctx.path
      end

      assert ctx.conn |> get("#{ctx.path}/#{other.id}/export") |> response(404)
    end
  end

  describe "the columns" do
    defp type(view, params), do: view |> form("#table-form", table: params) |> render_change()

    test "a new table, from its name to its first row", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "/new/blank")

      # Names become names of code while the user types
      html = type(view, %{name: "Clientes", columns: %{"0" => %{name: "Tamaño (cm)"}}})
      assert html =~ ~s(value="tamano_cm")

      view |> element("button", "Add column") |> render_click()
      type(view, %{columns: %{"1" => %{name: "plan", type: "choice"}}})

      html = type(view, %{columns: %{"1" => %{options: "free, paid"}}})
      assert view |> element("[data-role=preview]") |> render() =~ "paid"
      refute html =~ "add at least one"

      view |> element("button[phx-value-index='1'][phx-value-to='0']") |> render_click()

      {:ok, _view, html} =
        view |> form("#table-form") |> render_submit() |> follow_redirect(ctx.conn)

      assert html =~ "Table created."
      assert html =~ "No rows yet"
      assert [%{name: "Clientes", columns: [plan, date]}] = Tables.list(ctx.project.id)
      assert {plan.name, plan.options} == {"plan", ["free", "paid"]}
      assert date.name == "tamano_cm"
    end

    test "says what is missing", ctx do
      {:ok, view, html} = live(ctx.conn, ctx.path <> "/new/blank")
      refute html =~ "can&#39;t be blank"

      assert view |> form("#table-form") |> render_submit() =~ "can&#39;t be blank"
      view |> element("button", "Add column") |> render_click()
      html = type(view, %{columns: %{"0" => %{name: "a"}, "1" => %{name: "a"}}})
      assert html =~ "there are two columns named a"
    end

    test "changes a table with rows, and warns about what leaves", ctx do
      table = table_fixture(%{project: ctx.project})
      row_fixture(table, %{"name" => "Ana", "age" => 30, "plan" => "free"})
      {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/#{table.id}/columns")

      type(view, %{columns: %{"0" => %{name: "full_name"}}})

      html =
        view |> element("button[phx-click=remove_column][phx-value-index='3']") |> render_click()

      assert html =~ "Plan: the values go away when you save."

      view |> form("#table-form") |> render_submit() |> follow_redirect(ctx.conn)
      table = Tables.get(ctx.project.id, table.id)

      assert {:ok, [%{data: %{"full_name" => "Ana", "age" => 30} = data}]} =
               Tables.list_rows(table)

      refute data["plan"]
    end

    test "refuses a type that the rows do not fit", ctx do
      table = table_fixture(%{project: ctx.project})
      row_fixture(table, %{"name" => "Ana"})
      {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/#{table.id}/columns")

      type(view, %{columns: %{"0" => %{type: "number"}}})

      assert view |> form("#table-form") |> render_submit() =~
               "name: 1 row with a value that does not fit"
    end
  end

  describe "the rows" do
    setup ctx do
      table = table_fixture(%{project: ctx.project, name: "People"})

      for {name, age, plan} <- [{"Ana", 30, "free"}, {"Leo", 41, "paid"}, {"Bia", 25, "paid"}],
          do: row_fixture(table, %{"name" => name, "age" => age, "plan" => plan})

      %{table: table, path: "#{ctx.path}/#{table.id}"}
    end

    test "search, sort and conditions stay in the URL", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path)
      assert rows(view) == ["Bia", "Leo", "Ana"]

      view |> element("th a", "Age") |> render_click()
      assert_patch(view, ctx.path <> "?sort=age")
      assert rows(view) == ["Bia", "Ana", "Leo"]
      view |> element("th a", "Age") |> render_click()
      assert rows(view) == ["Leo", "Ana", "Bia"]

      view |> element("button", "Add condition") |> render_click()
      # A condition without a value does not hide anything
      assert length(rows(view)) == 3
      view |> form("#table-filters", filters: %{"0" => %{column: "plan"}}) |> render_change()
      view |> form("#table-filters", filters: %{"0" => %{value: "paid"}}) |> render_change()
      assert rows(view) == ["Leo", "Bia"]
      assert view |> element("[data-role=found]") |> render() =~ "2 rows of 3"

      {:ok, again, _html} = live(ctx.conn, first_row_url(view))
      assert rows(again) == ["Leo", "Bia"]

      view |> element("button[phx-click=remove_filter]") |> render_click()
      view |> form("#table-search", q: "an") |> render_change()
      assert rows(view) == ["Ana"]
      assert view |> form("#table-search", q: "nobody") |> render_change() =~ "No row matches."
    end

    test "a URL that somebody changed by hand does not break the page", ctx do
      for query <- [
            "sort=nothing",
            "sort[a]=b",
            "page=x",
            "page[]=1",
            "q[]=a",
            "filters[0][column]=age&filters[0][operator]=gt&filters[0][value]=x",
            "filters[0][column]=ghost&filters[x]=1&filters[1][column]=age",
            "filters=1"
          ] do
        assert {:ok, _view, html} = live(ctx.conn, ctx.path <> "?" <> query)
        assert html =~ "People"
      end

      for open <- ["open[]=1", "open=x", "open=#{Ecto.UUID.generate()}"] do
        assert {:error, {:live_redirect, %{to: to}}} = live(ctx.conn, ctx.path <> "?" <> open)
        assert to == ctx.path
      end
    end

    test "adds, changes and deletes a row", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "?open=new")

      html = view |> form("#row-form-new", row: %{age: "x"}) |> render_submit()
      assert html =~ "Is required"
      assert html =~ "Must be a number"

      html = view |> form("#row-form-new", row: %{name: "Eva", age: "19"}) |> render_submit()
      assert html =~ "Row added."
      assert ["Eva" | _others] = rows(view)
      {:ok, [%{id: id, data: %{"age" => 19}}]} = Tables.list_rows(ctx.table, search: "Eva")

      assert view |> form("#row-form-#{id}", row: %{age: ""}) |> render_submit() =~ "Row saved."
      assert Tables.get_row(ctx.table, id).data == %{"name" => "Eva"}

      view |> element("button[phx-value-action=delete_row]") |> render_click()
      assert view |> element("#confirm-dialog-accept") |> render_click() =~ "Row deleted."
      refute Tables.get_row(ctx.table, id)
      refute_has(view, "[data-role=row-drawer]")
    end

    test "a row that a flow deleted closes the panel", ctx do
      row = row_fixture(ctx.table, %{"name" => "Gone"})
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "?open=#{row.id}")
      Tables.delete_row(ctx.table, row.id)

      html = view |> form("#row-form-#{row.id}", row: %{name: "Still"}) |> render_submit()
      assert html =~ "This row no longer exists."
      refute_has(view, "[data-role=row-drawer]")
    end

    test "shows the rows that flows add while the page is open", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path)
      row_fixture(ctx.table, %{"name" => "New one"})
      send(view.pid, :refresh)
      assert "New one" in rows(view)
    end

    test "pages", ctx do
      {:ok, 60} = Tables.insert_rows(ctx.table, for(n <- 1..60, do: %{"name" => "Row #{n}"}))
      {:ok, view, html} = live(ctx.conn, ctx.path)
      assert html =~ "Page 1 of 2"
      assert length(rows(view)) == 50

      view |> element("a", "Next") |> render_click()
      assert length(rows(view)) == 13
    end

    test "each type of column has its field and its look", ctx do
      columns =
        for type <- Tables.Column.types(),
            do: %{
              name: "a_#{type}",
              type: type,
              options: if(type == "choice", do: ["red"], else: [])
            }

      table = table_fixture(%{project: ctx.project, columns: columns})
      path = String.replace(ctx.path, ctx.table.id, table.id)
      {:ok, view, _html} = live(ctx.conn, path <> "?open=new")

      sent = %{
        a_text: "one",
        a_long_text: "two\nlines",
        a_number: "1.5",
        a_boolean: "true",
        a_date: "2026-12-31",
        a_datetime: "2026-12-31T18:00",
        a_choice: "red",
        a_json: "{"
      }

      assert view |> form("#row-form-new", row: sent) |> render_submit() =~ "Is not valid JSON"

      html = view |> form("#row-form-new", row: %{sent | a_json: ~s({"a": 1})}) |> render_submit()
      assert html =~ "Dec 31, 2026"
      {:ok, [row]} = Tables.list_rows(table)

      assert row.data == %{
               "a_text" => "one",
               "a_long_text" => "two\nlines",
               "a_number" => 1.5,
               "a_boolean" => true,
               "a_date" => "2026-12-31",
               "a_datetime" => "2026-12-31T18:00:00Z",
               "a_choice" => "red",
               "a_json" => %{"a" => 1}
             }

      # What the form shows is what it accepts again
      view |> form("#row-form-#{row.id}") |> render_submit()
      assert Tables.get_row(table, row.id).data == row.data
    end

    test "imports a file, or says what is wrong with it", ctx do
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "?open=import")

      send_file = fn content ->
        view
        |> file_input("#import-form", :csv, [%{name: "people.csv", content: content}])
        |> render_upload("people.csv")

        view |> form("#import-form") |> render_submit()
      end

      assert send_file.("name,age\nEva,x") =~
               "Nothing was imported: line 2: age must be a number."

      assert send_file.("name;age\nEva;19\nIan;20") =~ "2 rows imported."
      assert {:ok, 5} = Tables.count_rows(ctx.table)
    end

    test "exports a file", ctx do
      conn = get(ctx.conn, ctx.path <> "/export")

      assert response(conn, 200) ==
               "name,email,age,plan\r\nAna,,30,free\r\nLeo,,41,paid\r\nBia,,25,paid\r\n"

      assert response_content_type(conn, :csv)
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ ctx.table.slug <> ".csv"

      # The same rows that the screen shows
      {:ok, view, _html} = live(ctx.conn, ctx.path <> "?q=paid&sort=name")

      [href] =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("[data-testid=table-export]")
        |> LazyHTML.attribute("href")

      assert ctx.conn |> get(href) |> response(200) ==
               "name,email,age,plan\r\nBia,,25,paid\r\nLeo,,41,paid\r\n"

      assert ctx.conn |> get(ctx.path <> "/export?sort=gone") |> response(404)
    end

    test "says how to use the table in code", ctx do
      {:ok, _view, html} = live(ctx.conn, ctx.path <> "?open=use")
      assert html =~ "table_find(&quot;#{ctx.table.slug}&quot;"
    end
  end

  describe "columns of files" do
    test "a person adds, sees, changes and takes out the file of a row", ctx do
      table =
        table_fixture(%{
          project: ctx.project,
          columns: [%{name: "proof", type: "file"}, %{name: "name", required: true}]
        })

      {:ok, view, _html} = live(ctx.conn, "#{ctx.path}/#{table.id}?open=new")

      choose = fn form, name ->
        view |> file_input(form, "proof", [%{name: name, content: png()}]) |> render_upload(name)
      end

      choose.("#row-form-new", "one.png")

      # Nothing stays when the row is wrong
      view |> form("#row-form-new", %{row: %{"name" => ""}}) |> render_submit()
      assert Files.list(ctx.project.id) == []

      view |> form("#row-form-new", %{row: %{"name" => "Taxi"}}) |> render_submit()
      {:ok, [row]} = Tables.list_rows(table)
      assert row.data["proof"]["name"] == "one.png"
      assert_has(view, "[data-role=table-row] a[data-role=file]", "one.png")

      # Another change does not lose it
      form = "#row-form-#{row.id}"
      view |> form(form, %{row: %{"name" => "Bus"}}) |> render_change()
      view |> form(form, %{row: %{"name" => "Bus"}}) |> render_submit()

      assert %{"name" => "Bus", "proof" => %{"name" => "one.png"}} =
               Tables.get_row(table, row.id).data

      view |> element("#{form} [title='Remove the file']") |> render_click()
      choose.(form, "two.png")
      view |> form(form, %{row: %{"name" => "Bus"}}) |> render_submit()
      assert Tables.get_row(table, row.id).data["proof"]["name"] == "two.png"
    end
  end
end
