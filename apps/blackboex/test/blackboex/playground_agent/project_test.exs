defmodule Blackboex.PlaygroundAgent.ProjectTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.PlaygroundAgent.Project
  alias Blackboex.Playgrounds

  setup [:create_user_and_org, :create_project, :create_playground]

  test "names what the code can call, and never the value of an env var", ctx do
    attrs = Map.take(ctx, [:user, :org, :project])
    flow = active_flow_fixture(Map.put(attrs, :name, "Discounts"))
    draft = flow_fixture(Map.put(attrs, :name, "Not ready"))

    project_env_var_fixture(%{
      organization_id: ctx.org.id,
      project_id: ctx.project.id,
      name: "FREIGHT_KEY",
      value: "very-secret"
    })

    table = table_fixture(%{project: ctx.project, description: "Who buys from us"})

    text = Project.describe(ctx.project.id)
    assert text =~ table.slug
    assert text =~ "What it has: Who buys from us"
    assert text =~ "the newest first"
    assert text =~ flow.slug
    refute text =~ draft.slug
    assert text =~ "FREIGHT_KEY"
    refute text =~ "very-secret"
  end

  test "says what each flow answers, at each of its ends", ctx do
    flow = active_flow_fixture(Map.take(ctx, [:user, :org, :project]))
    assert Project.describe(ctx.project.id) =~ "answers: unknown fields"

    fields = [%{"name" => "price", "type" => "float"}, %{"name" => "days", "type" => "integer"}]
    set_definition!(flow, linear_definition([], end: %{"response_schema" => fields}))
    assert Project.describe(ctx.project.id) =~ "answers: price (float), days (integer)"

    set_definition!(flow, linear_definition([], start: %{"execution_mode" => "async"}))
    assert Project.describe(ctx.project.id) =~ "answers: only execution_id"
  end

  test "the last run counts only for the code that ran", %{playground: playground} do
    assert Project.last_run(playground.id, "1 / 0") == ""
    {:ok, execution} = Playgrounds.create_execution(playground, "1 / 0")
    {:ok, _} = Playgrounds.complete_execution(execution, "bad argument", "error", 1)

    assert Project.last_run(playground.id, "1 / 0") =~ "bad argument"
    assert Project.last_run(playground.id, "1 / 1") == ""
  end
end
