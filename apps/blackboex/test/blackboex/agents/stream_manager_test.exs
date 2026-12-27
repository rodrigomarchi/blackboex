defmodule Blackboex.Agents.StreamManagerTest do
  # Unloads an adapter module, which is global to the VM.
  use ExUnit.Case, async: false

  alias Blackboex.Agents.Adapters.Playground
  alias Blackboex.Agents.StreamManager
  alias Blackboex.Agents.Topics

  @moduletag :unit

  setup do
    run_id = Ecto.UUID.generate()
    Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))
    %{run_id: run_id}
  end

  test "parses the stream when the adapter module was not loaded yet", %{run_id: run_id} do
    unload(Playground)

    sink = StreamManager.build_token_sink(run_id, Playground)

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
