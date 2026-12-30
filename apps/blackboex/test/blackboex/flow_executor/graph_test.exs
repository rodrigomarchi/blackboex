defmodule Blackboex.FlowExecutor.GraphTest do
  @moduledoc "How many entries of a step can arrive, from the drawing alone. The runner has the rest."
  use ExUnit.Case, async: true

  import Blackboex.Samples.FlowTemplates.Builder, only: [definition: 2, edges: 1, node: 4]

  alias Blackboex.FlowExecutor
  alias Blackboex.FlowExecutor.Graph

  @moduletag :unit

  # n1 is the start, and `decisions` are conditions
  defp flow(count, links, decisions \\ [], data \\ %{}) do
    nodes =
      for number <- 1..count do
        id = "n#{number}"

        cond do
          number == 1 -> node(id, "start", {0, 0}, %{})
          id in decisions -> node(id, "condition", {0, 0}, data)
          true -> node(id, "elixir_code", {0, 0}, %{})
        end
      end

    definition(nodes, edges(links))
  end

  defp arrives(flow, id), do: FlowExecutor.entries(flow, id).arrives

  describe "how many entries can arrive" do
    test "one, when a decision chooses between them, also some steps before" do
      links = [
        {"n1", "n2"},
        {"n2", "n3"},
        {"n2", 1, "n4"},
        {"n3", "n5"},
        {"n5", "n6"},
        {"n4", "n6"},
        {"n2", 2, "n6"}
      ]

      flow = flow(6, links, ["n2"])
      assert FlowExecutor.entries(flow, "n6") == %{arrives: :one, nodes: ["n5", "n4", "n2"]}
      assert arrives(flow, "n5") == :one
    end

    test "many, when the steps run at the same time" do
      assert arrives(flow(4, [{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", "n4"}]), "n4") ==
               :many
    end

    test "many, when two decisions do not depend on each other" do
      links = [{"n1", "n2"}, {"n1", "n3"}, {"n2", "n4"}, {"n3", 1, "n4"}]
      assert arrives(flow(4, links, ["n2", "n3"]), "n4") == :many
    end

    test "many, when one of three can arrive with another" do
      links = [{"n1", "n2"}, {"n2", "n4"}, {"n2", 1, "n4"}, {"n1", "n3"}, {"n3", "n4"}]
      assert arrives(flow(4, links, ["n2"]), "n4") == :many
    end

    test "one, with a decision after the branches of another one joined" do
      links = [
        {"n1", "n2"},
        {"n2", "n3"},
        {"n2", 1, "n3"},
        {"n3", "n4"},
        {"n3", 1, "n5"},
        {"n4", "n5"}
      ]

      flow = flow(5, links, ["n2", "n3"])
      assert arrives(flow, "n3") == :one
      assert arrives(flow, "n5") == :one
    end

    test "many, when the decision can be skipped, because then all the branches run" do
      links = [{"n1", "n2"}, {"n2", "n3"}, {"n2", 1, "n3"}]
      flow = flow(3, links, ["n2"], %{"skip_condition" => "true"})
      assert arrives(flow, "n3") == :many
    end
  end

  describe "a flow that is not finished" do
    test "has the entries that are there" do
      assert FlowExecutor.entries(flow(3, [{"n2", "n3"}]), "n3") == %{
               arrives: :one,
               nodes: ["n2"]
             }

      assert FlowExecutor.entries(%{}, "n3") == %{arrives: :one, nodes: []}
    end

    test "and one with a cycle, ends" do
      links = [{"n1", "n2"}, {"n2", "n3"}, {"n3", "n2"}]
      assert %{nodes: ["n1", "n3"]} = FlowExecutor.entries(flow(3, links), "n2")
    end
  end

  describe "order/2" do
    test "has each branch after the other, and a join after all of them" do
      flow =
        flow(6, [
          {"n1", "n5"},
          {"n1", "n2"},
          {"n5", "n6"},
          {"n6", "n4"},
          {"n2", "n4"},
          {"n4", "n3"}
        ])

      assert Enum.map(FlowExecutor.walk(flow), & &1["id"]) == ~w(n1 n5 n6 n2 n4 n3)
      assert Graph.order(["a"], %{"a" => ["b", "c"], "b" => ["d"]}) == ~w(a b d c)
    end
  end
end
