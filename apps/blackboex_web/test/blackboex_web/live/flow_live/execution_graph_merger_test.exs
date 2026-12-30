defmodule BlackboexWeb.FlowLive.ExecutionGraphMergerTest do
  use ExUnit.Case, async: true

  alias BlackboexWeb.FlowLive.ExecutionGraphMerger

  # Helper to build a minimal BlackboexFlow definition
  defp build_definition(nodes, edges) do
    %{
      "version" => "1.0",
      "nodes" => nodes,
      "edges" => edges
    }
  end

  defp node(id, type, x \\ 0, y \\ 0) do
    %{"id" => id, "type" => type, "position" => %{"x" => x, "y" => y}, "data" => %{}}
  end

  defp edge(source, target, source_port \\ 0, target_port \\ 0) do
    id = Enum.join(["e", source, source_port, target, target_port], "_")
    ports = %{"source_port" => source_port, "target_port" => target_port}
    Map.merge(ports, %{"id" => id, "source" => source, "target" => target})
  end

  defp exec_node(node_id, status, output, opts \\ []) do
    %{
      id: node_id,
      status: status,
      duration_ms: Keyword.get(opts, :duration_ms, 100),
      input: Keyword.get(opts, :input),
      output: output,
      error: Keyword.get(opts, :error)
    }
  end

  test "a flow that has no nodes yet, with an old execution" do
    assert %{"nodes" => [], "edges" => []} =
             ExecutionGraphMerger.merge(%{}, [exec_node("n1", "completed", 1)])
  end

  test "an exit that a decision did not take has no data, also when its branch joins later" do
    definition =
      build_definition(
        [node("n1", "condition"), node("n2", "elixir_code"), node("n3", "end")],
        [edge("n1", "n2"), edge("n2", "n3"), edge("n1", "n3", 1)]
      )

    executions = [
      exec_node("n1", "completed", %{"output" => 1, "branch" => 0}),
      exec_node("n2", "completed", %{"output" => 2}),
      exec_node("n3", "completed", %{"output" => 2})
    ]

    merged = ExecutionGraphMerger.merge(definition, executions)
    assert Enum.count(merged["nodes"], &(&1["type"] == "exec_data")) == 2
    assert edge("n1", "n3", 1) in merged["edges"]
  end

  describe "merge/2 with a linear flow (A → B → C)" do
    setup do
      definition =
        build_definition(
          [node("n1", "start"), node("n2", "http_request"), node("n3", "end")],
          [edge("n1", "n2"), edge("n2", "n3")]
        )

      executions = [
        exec_node("n1", "completed", %{"result" => "a"}),
        exec_node("n2", "completed", %{"result" => "b"}),
        exec_node("n3", "completed", %{"result" => "c"})
      ]

      %{definition: definition, executions: executions}
    end

    test "inserts data nodes between each pair of connected executed nodes",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      original_ids = MapSet.new(["n1", "n2", "n3"])
      all_ids = MapSet.new(Enum.map(merged["nodes"], & &1["id"]))
      data_node_ids = MapSet.difference(all_ids, original_ids)

      # A→B and B→C = 2 data nodes inserted
      assert MapSet.size(data_node_ids) == 2
    end

    test "data nodes have type exec_data and carry execution output",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      data_nodes =
        Enum.filter(merged["nodes"], fn n -> n["type"] == "exec_data" end)

      assert length(data_nodes) == 2

      Enum.each(data_nodes, fn dn ->
        assert is_map(dn["data"]["output"])
        assert dn["data"]["status"] in ["completed"]
      end)
    end

    test "edges are rewired through data nodes — no direct original→original edges remain",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      original_ids = MapSet.new(["n1", "n2", "n3"])

      # No edge should have both source and target in original_ids
      Enum.each(merged["edges"], fn e ->
        both_original =
          MapSet.member?(original_ids, e["source"]) and
            MapSet.member?(original_ids, e["target"])

        refute both_original,
               "Edge #{e["source"]} → #{e["target"]} should go through a data node"
      end)
    end

    test "total edge count doubles (each original edge split into two)",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      # Original: 2 edges. After merge: 4 edges (each split into 2)
      assert length(merged["edges"]) == 4
    end

    test "preserves original node positions",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      original_nodes =
        Enum.filter(merged["nodes"], fn n -> n["id"] in ["n1", "n2", "n3"] end)

      Enum.each(original_nodes, fn n ->
        original = Enum.find(def_["nodes"], &(&1["id"] == n["id"]))
        assert n["position"] == original["position"]
      end)
    end
  end

  describe "merge/2 with branching flow (A → B, A → C)" do
    setup do
      definition =
        build_definition(
          [
            node("n1", "start", 0, 100),
            node("n2", "http_request", 200, 0),
            node("n3", "http_request", 200, 200)
          ],
          [edge("n1", "n2", 0, 0), edge("n1", "n3", 0, 0)]
        )

      executions = [
        exec_node("n1", "completed", %{"x" => 1}),
        exec_node("n2", "completed", %{"y" => 2}),
        exec_node("n3", "completed", %{"z" => 3})
      ]

      %{definition: definition, executions: executions}
    end

    test "inserts a data node on each branch",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      data_nodes = Enum.filter(merged["nodes"], fn n -> n["type"] == "exec_data" end)

      # A→B and A→C = 2 data nodes (both from A's output)
      assert length(data_nodes) == 2
    end

    test "each branch has its own data node with source output",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      data_nodes = Enum.filter(merged["nodes"], fn n -> n["type"] == "exec_data" end)

      # Both should carry n1's output since n1 is the source
      Enum.each(data_nodes, fn dn ->
        assert dn["data"]["output"] == %{"x" => 1}
      end)
    end
  end

  describe "merge/2 with real async_job_poller condition flow" do
    setup do
      # Real flow from DB: async_job_poller with two nested conditions.
      # n8 (condition, chose branch 1): 3 branches
      #   n8:0 → n9 → n10         (SKIPPED)
      #   n8:1 → n11 → n12 → n13 → n14  (TAKEN)
      #   n8:2 → n19              (SKIPPED)
      # n14 (condition, chose branch 0): 3 branches
      #   n14:0 → n15 → n16       (TAKEN)
      #   n14:1 → n17 → n18       (SKIPPED)
      #   n14:2 → n20             (SKIPPED)
      definition =
        build_definition(
          [
            node("n1", "start"),
            node("n2", "elixir_code"),
            node("n3", "http_request"),
            node("n4", "elixir_code"),
            node("n5", "delay"),
            node("n6", "http_request"),
            node("n7", "elixir_code"),
            node("n8", "condition"),
            node("n9", "elixir_code"),
            node("n10", "end"),
            node("n11", "delay"),
            node("n12", "http_request"),
            node("n13", "elixir_code"),
            node("n14", "condition"),
            node("n15", "elixir_code"),
            node("n16", "end"),
            node("n17", "elixir_code"),
            node("n18", "fail"),
            node("n19", "fail"),
            node("n20", "fail")
          ],
          [
            edge("n1", "n2"),
            edge("n2", "n3"),
            edge("n3", "n4"),
            edge("n4", "n5"),
            edge("n5", "n6"),
            edge("n6", "n7"),
            edge("n7", "n8"),
            edge("n8", "n9", 0, 0),
            edge("n9", "n10"),
            edge("n8", "n11", 1, 0),
            edge("n11", "n12"),
            edge("n12", "n13"),
            edge("n13", "n14"),
            edge("n8", "n19", 2, 0),
            edge("n14", "n15", 0, 0),
            edge("n15", "n16"),
            edge("n14", "n17", 1, 0),
            edge("n17", "n18"),
            edge("n14", "n20", 2, 0)
          ]
        )

      executions = [
        exec_node("n1", "completed", %{"output" => %{"job_type" => "ml_inference"}}),
        exec_node("n2", "completed", %{"output" => %{"job_id" => "job_8073"}}),
        exec_node("n3", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n4", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n5", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n6", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n7", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n8", "completed", %{"branch" => 1, "value" => %{"status" => 200}}),
        # n8 branch 0: SKIPPED
        exec_node("n9", "skipped", nil),
        exec_node("n10", "skipped", nil),
        # n8 branch 1: TAKEN
        exec_node("n11", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n12", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n13", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n14", "completed", %{"branch" => 0, "value" => %{"status" => 200}}),
        # n14 branch 0: TAKEN
        exec_node("n15", "completed", %{"output" => %{"result_url" => "https://example.com"}}),
        exec_node("n16", "completed", %{"output" => %{"done" => true}}),
        # n14 branch 1: SKIPPED
        exec_node("n17", "skipped", nil),
        exec_node("n18", "skipped", nil),
        # n8 branch 2: SKIPPED
        exec_node("n19", "skipped", nil),
        # n14 branch 2: SKIPPED
        exec_node("n20", "skipped", nil)
      ]

      %{definition: definition, executions: executions}
    end

    test "does NOT insert exec_data nodes on skipped branches",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      data_nodes = Enum.filter(merged["nodes"], fn n -> n["type"] == "exec_data" end)

      # Taken path: n1→n2→n3→n4→n5→n6→n7→n8→n11→n12→n13→n14→n15→n16
      # That's 13 edges on taken path = 13 exec_data nodes
      # Skipped edges: n8→n9, n9→n10, n8→n19, n14→n17, n17→n18, n14→n20
      # Those 6 edges must NOT get exec_data nodes
      assert length(data_nodes) == 13
    end

    test "skipped branch edges remain direct (not split through exec_data)",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      # All skipped edges should remain as direct edges
      skipped_edges = [
        {"n8", "n9"},
        {"n9", "n10"},
        {"n8", "n19"},
        {"n14", "n17"},
        {"n17", "n18"},
        {"n14", "n20"}
      ]

      for {src, tgt} <- skipped_edges do
        direct_edge =
          Enum.find(merged["edges"], fn e ->
            e["source"] == src and e["target"] == tgt
          end)

        assert direct_edge != nil,
               "Skipped edge #{src} → #{tgt} should remain direct, not split"
      end
    end

    test "taken branch edges are split through exec_data nodes",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      # On the taken path, no direct original→original edge should remain
      taken_pairs = [
        {"n1", "n2"},
        {"n7", "n8"},
        {"n8", "n11"},
        {"n13", "n14"},
        {"n14", "n15"},
        {"n15", "n16"}
      ]

      for {src, tgt} <- taken_pairs do
        direct_edge =
          Enum.find(merged["edges"], fn e ->
            e["source"] == src and e["target"] == tgt
          end)

        assert direct_edge == nil,
               "Taken edge #{src} → #{tgt} should be split through exec_data node"
      end
    end
  end

  describe "merge/2 with node that has no output (error node)" do
    setup do
      definition =
        build_definition(
          [node("n1", "start"), node("n2", "http_request"), node("n3", "end")],
          [edge("n1", "n2"), edge("n2", "n3")]
        )

      # When a node fails, downstream nodes don't execute (absent from list)
      executions = [
        exec_node("n1", "completed", %{"ok" => true}),
        exec_node("n2", "failed", nil, error: "timeout")
      ]

      %{definition: definition, executions: executions}
    end

    test "inserts data node for source output on edge to failed node",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs)

      data_nodes = Enum.filter(merged["nodes"], fn n -> n["type"] == "exec_data" end)

      # n1→n2: n1 has output, n2 is executed → data node inserted
      # n2→n3: n3 not executed → no data node
      assert length(data_nodes) == 1
    end

    test "error data node carries the error field when both nodes are executed",
         _context do
      definition =
        build_definition(
          [node("n1", "start"), node("n2", "http_request"), node("n3", "end")],
          [edge("n1", "n2"), edge("n2", "n3")]
        )

      # Scenario where n3 was also tracked (e.g. it started before n2 errored)
      executions = [
        exec_node("n1", "completed", %{"ok" => true}),
        exec_node("n2", "failed", nil, error: "timeout"),
        exec_node("n3", "completed", %{"result" => "ignored"})
      ]

      merged = ExecutionGraphMerger.merge(definition, executions)

      error_dn =
        Enum.find(merged["nodes"], fn n ->
          n["type"] == "exec_data" and n["data"]["error"] != nil
        end)

      assert error_dn != nil
      assert error_dn["data"]["error"] == "timeout"
    end
  end

  describe "merge/2 edge cases" do
    test "empty executions returns definition unchanged" do
      definition =
        build_definition(
          [node("n1", "start"), node("n2", "end")],
          [edge("n1", "n2")]
        )

      merged = ExecutionGraphMerger.merge(definition, [])

      assert merged == definition
    end

    test "single executed node with no outgoing edges to other executed nodes" do
      definition =
        build_definition(
          [node("n1", "start"), node("n2", "end")],
          [edge("n1", "n2")]
        )

      executions = [exec_node("n1", "completed", %{"x" => 1})]

      merged = ExecutionGraphMerger.merge(definition, executions)

      data_nodes = Enum.filter(merged["nodes"], fn n -> n["type"] == "exec_data" end)
      # n2 not executed, so no data node on n1→n2
      assert data_nodes == []
    end

    test "preserves version field" do
      definition = build_definition([node("n1", "start")], [])
      merged = ExecutionGraphMerger.merge(definition, [])
      assert merged["version"] == "1.0"
    end
  end

  describe "merge/3 boundary data nodes (execution input/output)" do
    setup do
      definition =
        build_definition(
          [node("n1", "start"), node("n2", "http_request"), node("n3", "end")],
          [edge("n1", "n2"), edge("n2", "n3")]
        )

      executions = [
        exec_node("n1", "completed", %{"output" => %{"job" => "test"}}),
        exec_node("n2", "completed", %{"output" => %{"status" => 200}}),
        exec_node("n3", "completed", %{"output" => %{"done" => true}})
      ]

      execution_io = %{
        input: %{"event_type" => "payment.succeeded", "amount" => 4999},
        output: %{"action" => "fulfill_order", "status" => "succeeded"}
      }

      %{definition: definition, executions: executions, execution_io: execution_io}
    end

    test "adds input data node before start node",
         %{definition: def_, executions: execs, execution_io: io} do
      merged = ExecutionGraphMerger.merge(def_, execs, io)

      input_dn =
        Enum.find(merged["nodes"], fn n ->
          n["type"] == "exec_data" and n["data"]["source_node"] == "input"
        end)

      assert input_dn != nil
      assert input_dn["data"]["output"] == io.input

      # Edge from input data node to start
      edge_to_start =
        Enum.find(merged["edges"], fn e ->
          e["source"] == input_dn["id"] and e["target"] == "n1"
        end)

      assert edge_to_start != nil
    end

    test "adds output data node after end node",
         %{definition: def_, executions: execs, execution_io: io} do
      merged = ExecutionGraphMerger.merge(def_, execs, io)

      output_dn =
        Enum.find(merged["nodes"], fn n ->
          n["type"] == "exec_data" and n["data"]["source_node"] == "output"
        end)

      assert output_dn != nil
      assert output_dn["data"]["output"] == io.output

      # Edge from end to output data node
      edge_from_end =
        Enum.find(merged["edges"], fn e ->
          e["source"] == "n3" and e["target"] == output_dn["id"]
        end)

      assert edge_from_end != nil
    end

    test "does not add boundary nodes when execution_io is empty",
         %{definition: def_, executions: execs} do
      merged = ExecutionGraphMerger.merge(def_, execs, %{})

      boundary_dns =
        Enum.filter(merged["nodes"], fn n ->
          n["type"] == "exec_data" and n["data"]["source_node"] in ["input", "output"]
        end)

      assert boundary_dns == []
    end
  end
end
