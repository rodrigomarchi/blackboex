defmodule Blackboex.NewestTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Knowledge
  alias Blackboex.Tables

  setup [:create_user_and_org, :create_project]

  test "the newest rows of each table, without the others", ctx do
    [people, orders, empty] =
      for name <- ~w(People Orders Empty), do: table_fixture(%{project: ctx.project, name: name})

    for name <- ~w(Ana Bia Caio), do: row_fixture(people, %{"name" => name})
    row_fixture(orders, %{"name" => "One"})

    rows = Tables.newest_rows([people, empty], 2)
    assert Map.keys(rows) == [people.id]
    assert Enum.map(rows[people.id], & &1.data["name"]) == ~w(Caio Bia)
    assert Tables.newest_rows([], 2) == %{}
  end

  test "the documents that changed last, with their files", ctx do
    collection = collection_fixture(%{project: ctx.project})
    other = collection_fixture(%{project: ctx.project})
    for name <- ~w(One Two Three), do: {:ok, _} = Knowledge.add_text(collection, name, "Text")
    {:ok, _} = Knowledge.add_text(other, "Other", "Text")

    documents = Knowledge.newest_documents([collection], 2)
    assert Map.keys(documents) == [collection.id]
    assert [%{name: "Three", file: nil}, %{name: "Two", file: nil}] = documents[collection.id]
  end
end
