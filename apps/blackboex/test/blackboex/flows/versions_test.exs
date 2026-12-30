defmodule Blackboex.Flows.VersionsTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.Flows

  setup [:create_user_and_org, :create_flow]

  defp code(code), do: linear_definition([{"elixir_code", %{"code" => code}}])
  defp numbers(flow), do: Enum.map(Flows.list_versions(flow), & &1.number)

  test "a flow without steps has no version, and one with steps starts with the first", ctx do
    assert Flows.list_versions(ctx.flow) == []

    flow = flow_from_template_fixture(%{user: ctx.user, org: ctx.org})
    assert [%{number: 1, origin: "created"} = version] = Flows.list_versions(flow)
    assert version.definition == flow.definition
    assert version.created_by_id == ctx.user.id
  end

  test "each change is a version, with who made it", %{flow: flow, user: user} do
    {:ok, flow} = Flows.update_definition(flow, code("1"), %{user_id: user.id})
    {:ok, flow} = Flows.update_definition(flow, code("2"), %{origin: "ai", summary: "Use two"})

    assert [second, first] = Flows.list_versions(flow)
    assert %{number: 2, origin: "ai", summary: "Use two", created_by: nil} = second
    assert %{number: 1, origin: "edited", created_by: %{id: id}} = first
    assert id == user.id
  end

  test "a save that changes nothing, or only the name, is not a version", %{flow: flow} do
    flow = set_definition!(flow, code("1"))
    {:ok, flow} = Flows.update_definition(flow, code("1"))
    {:ok, flow} = Flows.update_flow(flow, %{name: "Another name"})
    assert numbers(flow) == [1]
  end

  test "an invalid definition is not a version", %{flow: flow} do
    assert {:error, _changeset} = Flows.update_definition(flow, %{"version" => "1.0"})
    assert numbers(flow) == []
  end

  test "going back is a new version and deletes nothing", %{flow: flow, user: user} do
    flow = flow |> set_definition!(code("1")) |> set_definition!(code("2"))

    assert {:ok, restored} = Flows.restore_version(flow, 1, user.id)
    assert restored.definition == code("1")

    assert [%{number: 3, origin: "restored", summary: "Back to version 1"} | _] =
             Flows.list_versions(flow)

    assert numbers(flow) == [3, 2, 1]
    assert {:error, :not_found} = Flows.restore_version(flow, 9, user.id)
  end

  test "changes at the same time get different numbers", %{flow: flow} do
    1..6
    |> Task.async_stream(&Flows.update_definition(flow, code("#{&1}")), max_concurrency: 6)
    |> Enum.each(fn {:ok, result} -> assert {:ok, _flow} = result end)

    assert numbers(flow) == Enum.to_list(6..1//-1)
  end

  test "knows which version a definition is", %{flow: flow} do
    flow = flow |> set_definition!(code("1")) |> set_definition!(code("2"))
    assert Flows.version_number(flow, code("1")) == 1
    assert Flows.version_number(flow, code("3")) == nil
    assert Flows.version_number(flow, nil) == nil
  end
end
