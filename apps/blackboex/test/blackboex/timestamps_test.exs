defmodule Blackboex.TimestampsTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Projects
  alias Blackboex.Projects.Project

  @moduletag :unit

  # With whole seconds, rows of the same second have no order and lists change by chance
  test "every schema keeps microseconds" do
    {:ok, modules} = :application.get_key(:blackboex, :modules)

    imprecise =
      for module <- modules,
          Code.ensure_loaded?(module) and function_exported?(module, :__schema__, 1),
          module.__schema__(:source) != nil,
          field <- module.__schema__(:fields),
          module.__schema__(:type, field) in [
            :naive_datetime,
            :naive_datetime_usec,
            :utc_datetime
          ],
          do: {module, field}

    assert imprecise == []
  end

  test "every column keeps microseconds" do
    %{rows: rows} =
      Repo.query!("""
      SELECT table_name, column_name FROM information_schema.columns
      WHERE table_schema = 'public' AND data_type LIKE 'timestamp%'
        AND datetime_precision < 6 AND table_name <> 'schema_migrations'
      """)

    assert rows == []
  end

  test "the default project is always the same, also when two have the same time" do
    {user, org} = user_and_org_fixture()
    for _ <- 1..5, do: project_fixture(%{user: user, org: org})
    Repo.update_all(Project, set: [inserted_at: ~U[2026-01-01 00:00:00.000000Z]])

    first = Project |> Repo.all() |> Enum.filter(&(&1.organization_id == org.id))
    assert Projects.get_default_project(org.id).id == first |> Enum.map(& &1.id) |> Enum.min()
  end
end
