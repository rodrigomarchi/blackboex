# AGENTS.md — Tables Context

Data of a project that people, flows, agents and APIs share. Facade: `Blackboex.Tables`
(`tables.ex`).

| Module | Role |
|--------|------|
| `DataTable` | Table `data_tables`: `name`, `slug`, `description` and `columns`. The `slug` is the name in code and never changes |
| `Column` | Embedded: `id`, `name`, `type`, `required`, `unique`, `options`. Turns a value into what the column keeps |
| `Row` | Table `data_rows`: `data` has the values by the name of the column, without the empty ones |
| `TableQueries` | Queries, with the ones that read inside the JSON |
| `Rows` | Reads and writes rows. The only place that writes one |
| `Structure` | Changes the columns together with the rows |
| `Csv` | Reads and writes files. `Blackboex.Csv` writes the lines |
| `Prompt` | The tables as the agents read them |

Types: `text`, `long_text`, `number`, `boolean`, `date`, `datetime` (always UTC), `choice`, `file`, `json`.
A `file` keeps the reference of a file of the project (`Blackboex.Files`). `Rows` refuses one of
another project, and records who has each file. A row whose file was deleted keeps the reference, and still changes. A CSV has only its name.

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list(project_id)`, `row_counts(project_id)` | `[DataTable.t()]`, `%{id => count}` | An empty table is not in the counts |
| `newest_rows(tables, count)` | `%{id => [Row.t()]}` | For a preview of each one |
| `get(project_id, id)`, `get_by_slug(project_id, slug)` | `DataTable.t() \| nil` | Never returns a table of another project |
| `change(table, attrs)` | `Ecto.Changeset.t()` | For a form |
| `create(project, attrs)`, `update(table, attrs)`, `delete(table)` | `{:ok, table} \| {:error, changeset}` | `update` also converts the rows |
| `describe(tables)` | `String.t()` | For the prompt of an agent |
| `list_rows(table, opts)`, `count_rows(table, opts)` | `{:ok, _} \| {:error, errors}` | `:filters`, `:search`, `:sort`, `:limit` (100, at most 1000), `:offset` |
| `get_row(table, id)` | `Row.t() \| nil` | |
| `insert_row(table, data, id: id)` | `{:ok, row} \| {:error, errors}` | With an `:id` that exists it returns that row |
| `insert_rows(table, list)` | `{:ok, count} \| {:error, {position, errors}}` | All or none |
| `update_row(table, id, changes)`, `delete_row(table, id)` | `{:ok, row} \| {:error, :not_found \| errors}` | An empty value clears the column |
| `cast_value(column, value)` | `{:ok, value} \| {:error, message}` | What a column of this type keeps |
| `row_map(row)` | `map` | The row with `id`, `inserted_at` and `updated_at`, as flows, agents and APIs see it |
| `written(value)` | `term` | The same row without those three, to show it to a person. Another value stays as it is |
| `column_name(text)` | `String.t()` | From "Size (cm)" to `size_cm` |
| `export_query(table, opts)` | `{:ok, query} \| {:error, errors}` | The rows to export, with the options of `list_rows/2` without a limit |
| `export_csv(table, query, acc, fun)` | `acc` | An export never has all the rows in memory |
| `import_csv(table, content)` | `{:ok, count} \| {:error, message}` | Accepts the names as people see them. The error says the line of the spreadsheet |
| `operators()` | `[String.t()]` | Of a filter |

`errors` is `%{"column" => "message"}`, or `"base"` for the whole request. The messages are for
people.

## Rules

- A filter is `%{"column" => _, "operator" => _, "value" => _}`. A row matches when all of them do.
- A write locks the table: `FOR SHARE`, or `FOR UPDATE` when a column does not accept repeated
  values. So the columns never change in the middle of a write.
- A change of columns converts every row in one transaction. If a row does not fit, nothing
  changes and the error says how many do not.
- A row has at most 256 KB, and a table 50 columns.
- Who may write is checked in the web layer (`AuthorizeEvents`, `table_*`).

## Who uses it

- Flows: the `table` node (`FlowExecutor.Nodes.Table`), and tables as tools of the `ai` node.
- APIs and playgrounds: `table_find/3`, `table_get/2`, `table_insert/2`, `table_update/3` and `table_delete/2`, by
  slug (`CodeGen.HandlerTables`). In the tests of an API every table starts empty.
- People: `TableLive`.

**Test fixtures:** `table_fixture/1`, `row_fixture/2` and the named setup `:create_table`
(`TablesFixtures`).
