defmodule Blackboex.ProjectEnvVarsUsesTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.ProjectEnvVars

  setup [:create_user_and_org, :create_project]

  test "names_in/1 finds each way to read one" do
    code = ~S|{{env.ONE}} {{ env.TWO }} env("THREE") env["FOUR"] env["ONE"] environment("NO")|
    assert ProjectEnvVars.names_in(%{"a" => [code, 1, nil]}) == ~w(ONE TWO THREE FOUR)
  end

  test "uses/1 says who reads each one", %{user: user, org: org, project: project} do
    attrs = %{user: user, org: org, project: project}
    flow = flow_fixture(attrs)

    set_definition!(
      flow,
      linear_definition([{"http_request", %{"url" => "{{env.HOST}}", "method" => "GET"}}])
    )

    playground = playground_fixture(Map.put(attrs, :code, ~s|env["HOST"]|))

    assert %{"HOST" => uses} = ProjectEnvVars.uses(project.id)

    assert Enum.sort(Enum.map(uses, &{&1.kind, &1.thing.id})) == [
             flows: flow.id,
             playgrounds: playground.id
           ]
  end
end
