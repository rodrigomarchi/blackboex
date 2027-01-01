defmodule Blackboex.FlowExecutor.CheckTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.FlowExecutor.Check

  defp code(definition, code) do
    update_in(definition["nodes"], fn nodes ->
      Enum.map(nodes, fn
        %{"type" => "elixir_code"} = node -> put_in(node["data"]["code"], code)
        node -> node
      end)
    end)
  end

  @step [{"elixir_code", %{"code" => "{1, state}"}}]

  test "a flow that can run is fine" do
    assert Check.run(linear_definition(@step)) == :ok
  end

  test "the reason is a sentence that names the step" do
    definition = linear_definition(@step)

    assert {:error, "n2.code: " <> _} = Check.run(code(definition, "File.read(1)"))
    assert {:error, "nothing connects" <> rest} = Check.run(%{definition | "edges" => []})
    assert rest =~ "n2"

    nodes = Enum.reject(definition["nodes"], &(&1["type"] == "start"))
    assert {:error, reason} = Check.run(%{definition | "nodes" => nodes, "edges" => []})
    assert reason == "there is no start step"
  end
end
