defmodule Blackboex.Apis.InvocationTest do
  use Blackboex.DataCase, async: false

  @moduletag :integration

  alias Blackboex.Apis
  alias Blackboex.Apis.InvocationLog

  defp api(content) do
    api = api_fixture()
    api_file_fixture(%{api: api, content: content})
    api
  end

  test "answers what a client gets, and records the call" do
    api = api("def handle(%{\"n\" => n}), do: %{double: n * 2}")

    assert {:ok, %{status: 200, body: %{"double" => 6}}} =
             Apis.call(api, "POST", [], %{"n" => 3})

    assert %{status_code: 200, method: "POST"} = Repo.get_by(InvocationLog, api_id: api.id)
  end

  test "an error in the code is an answer, not a crash" do
    api = api("def handle(_params), do: raise(\"broken\")")
    assert {:ok, %{status: 500, body: %{"error" => _error}}} = Apis.call(api, "POST", [], %{})
  end

  test "the code reads and changes the tables of its project" do
    api =
      api("""
      def handle(%{"name" => name}) do
        case table_insert("people", %{name: name}) do
          {:ok, row} ->
            {:ok, _row} = table_update("people", row["id"], %{age: 30})
            [first] = table_find("people", %{age: 30}, sort: "name")
            %{same: table_get("people", row["id"]) == first, name: first["name"]}

          {:error, errors} ->
            %{errors: errors}
        end
      end

      def handle(%{"clean" => id}) do
        {:ok, _row} = table_delete("people", id)
        %{left: length(table_find("people"))}
      end

      def handle(_params), do: table_find("nothing")
      """)

    project = Repo.get!(Blackboex.Projects.Project, api.project_id)
    columns = [%{name: "name", required: true}, %{name: "age", type: "number"}]
    table = table_fixture(%{project: project, name: "People", columns: columns})
    call = fn params -> elem(Apis.call(api, "POST", [], params), 1).body end

    assert call.(%{"name" => "Ana"}) == %{"same" => true, "name" => "Ana"}
    assert call.(%{"name" => ""}) == %{"errors" => %{"name" => "is required"}}
    {:ok, [row]} = Blackboex.Tables.list_rows(table)
    assert call.(%{"clean" => row.id}) == %{"left" => 0}
    assert call.(%{})["detail"] =~ "no table \"nothing\""

    # A table of another project is not there, even with the same name
    table_fixture(%{name: "Nothing"})
    assert call.(%{})["detail"] =~ "no table \"nothing\""
  end

  test "code that does not compile" do
    assert {:error, :compilation_failed} = Apis.call(api("def handle("), "POST", [], %{})
  end
end
