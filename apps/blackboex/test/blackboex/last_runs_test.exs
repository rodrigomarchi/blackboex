defmodule Blackboex.LastRunsTest do
  @moduledoc "What the lists show about the use of each thing."
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Accounts.Scope
  alias Blackboex.FlowExecutions
  alias Blackboex.Organizations
  alias Blackboex.Playgrounds
  alias Blackboex.Projects

  setup [:create_user_and_org, :create_project]

  defp mine(ctx, more \\ %{}),
    do: Map.merge(%{user: ctx.user, org: ctx.org, project: ctx.project}, more)

  test "the last runs of each flow, the oldest first, without the tests", ctx do
    [flow, other, unused] = for _ <- 1..3, do: flow_fixture(mine(ctx))

    for status <- ~w(completed failed completed) do
      %{flow: flow}
      |> flow_execution_fixture()
      |> Ecto.Changeset.change(status: status)
      |> Repo.update!()
    end

    flow_execution_fixture(%{flow: other})

    %{flow: flow}
    |> flow_execution_fixture()
    |> Ecto.Changeset.change(kind: "node")
    |> Repo.update!()

    runs = FlowExecutions.last_runs([flow, unused], 2)
    assert Map.keys(runs) == [flow.id]
    assert Enum.map(runs[flow.id], & &1.status) == ~w(failed completed)
  end

  test "the last run of each playground, and not what AI kept", ctx do
    [playground, unused] = for _ <- 1..2, do: playground_fixture(mine(ctx))

    for {status, number} <- [{"success", 1}, {"error", 2}, {"ai_snapshot", 3}],
        do: execution_fixture(%{playground: playground, status: status, run_number: number})

    assert %{status: "error"} = Playgrounds.last_runs([playground, unused])[playground.id]
    assert map_size(Playgrounds.last_runs([playground, unused])) == 1
  end

  test "what each project has", ctx do
    {:ok, %{project: empty}} = Projects.create_project(ctx.org, ctx.user, %{name: "Empty"})
    flow = active_flow_fixture(mine(ctx))
    page_fixture(mine(ctx))
    page_fixture(mine(ctx))
    form_fixture(%{flow: flow})
    chat_fixture(%{flow: flow})
    table_fixture(%{project: ctx.project})

    %{flow: flow}
    |> flow_execution_fixture()
    |> Ecto.Changeset.change(status: "failed")
    |> Repo.update!()

    contents = Projects.contents([ctx.project, empty])

    assert %{pages: 2, forms: 1, chats: 1, tables: 1, failed: 1} = contents[ctx.project.id]
    refute Map.has_key?(contents[ctx.project.id], :playgrounds)
    refute Map.has_key?(contents, empty.id)
  end

  test "the scope of a person in each project, with the role there", ctx do
    {:ok, %{project: other}} = Projects.create_project(ctx.org, ctx.user, %{name: "Other"})
    member = user_fixture()
    org_member_fixture(%{org: ctx.org, user: member})
    project_membership_fixture(%{project: ctx.project, user: member, role: :editor})

    scope =
      member
      |> Scope.for_user()
      |> Scope.with_organization(ctx.org, Organizations.get_user_membership(ctx.org, member))

    scopes = Projects.enter_all(scope, [ctx.project, other])
    assert Scope.project_role(scopes[ctx.project.id]) == :editor
    assert Scope.project_role(scopes[other.id]) == nil
  end
end
