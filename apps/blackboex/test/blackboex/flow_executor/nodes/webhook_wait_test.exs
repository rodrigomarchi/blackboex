defmodule Blackboex.FlowExecutor.Nodes.WebhookWaitTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.FlowExecutor.Nodes.WebhookWait

  test "waits for its event, for as long as its timeout" do
    assert {:wait, %{event_type: "approval", timeout_ms: 5_000}} =
             WebhookWait.run(%{input: 1, state: %{}}, %{},
               event_type: "approval",
               timeout_ms: 5_000
             )
  end
end
