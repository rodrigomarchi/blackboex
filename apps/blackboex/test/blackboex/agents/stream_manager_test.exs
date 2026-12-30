defmodule Blackboex.Agents.StreamManagerTest do
  # Unloads an adapter module, which is global to the VM.
  use ExUnit.Case, async: false

  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Adapters.Playground
  alias Blackboex.Agents.StreamManager
  alias Blackboex.Agents.Topics

  @moduletag :unit

  setup do
    run = %AgentRun{
      id: Ecto.UUID.generate(),
      subject_type: :playground,
      subject_id: Ecto.UUID.generate()
    }

    Topics.subscribe(:playground, run.subject_id)
    %{run: run}
  end

  test "parses the stream when the adapter module was not loaded yet", %{run: %{id: run_id} = run} do
    unload(Playground)

    sink = StreamManager.build_token_sink(run, Playground)

    assert :ok = sink.("```elixir\nx = 1\n```\n")
    assert_received {:agent_delta, %{run_id: ^run_id, kind: :code, delta: "x = 1" <> _}}
  end

  defp unload(module) do
    :code.purge(module)
    :code.delete(module)
    :code.purge(module)
    refute :erlang.module_loaded(module)
  end
end
