defmodule Blackboex.Flows.ChangesTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  import Blackboex.FlowsFixtures, only: [linear_definition: 1]

  alias Blackboex.Flows.Changes

  defp code(code, data \\ %{}),
    do: {"elixir_code", Map.merge(%{"code" => code, "name" => "Sum"}, data)}

  test "nothing changed" do
    definition = linear_definition([code("1")])
    changes = Changes.between(definition, definition)
    assert %{steps: [], connections: []} = changes
    assert changes.moved == 0
  end

  test "a step that moved is not a change of what the flow does" do
    before = linear_definition([code("1")])
    later = put_in(before, ["nodes", Access.at(1), "position", "x"], 999)
    changes = Changes.between(before, later)
    assert %{steps: [], connections: []} = changes
    assert changes.moved == 1
  end

  test "shows the lines of each field that changed" do
    before = linear_definition([code("a = 1\na + 1")])
    later = linear_definition([code("a = 2\na + 1", %{"timeout_ms" => 10})])

    assert %{steps: [step], connections: []} = Changes.between(before, later)
    assert %{id: "n2", name: "Sum", change: :changed, type: "elixir_code"} = step

    assert step.fields == [
             %{name: "code", lines: [del: ["a = 1"], ins: ["a = 2"], eq: ["a + 1"]]},
             %{name: "timeout_ms", lines: [ins: ["10"]]}
           ]
  end

  test "steps and connections that appear and disappear" do
    before = linear_definition([])
    later = linear_definition([code("1")])

    assert %{steps: steps, connections: connections} = Changes.between(before, later)
    # n2 was the end and is now code; n3 is the new end
    assert [%{id: "n2", change: :changed}, %{id: "n3", change: :added}] = steps
    assert [%{change: :added, from: "Sum", port: 0}] = connections

    assert %{steps: back} = Changes.between(later, before)
    assert %{id: "n3", change: :removed} = List.last(back)
  end

  test "compares with a flow without steps" do
    assert %{steps: steps} = Changes.between(%{}, linear_definition([]))
    assert Enum.map(steps, & &1.change) == [:added, :added]
  end
end
