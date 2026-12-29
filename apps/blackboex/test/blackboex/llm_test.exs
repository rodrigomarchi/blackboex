defmodule Blackboex.LLMTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.LLM

  setup :create_user_and_org

  describe "record_usage/1" do
    test "records LLM usage", %{user: user, org: org} do
      assert {:ok, usage} =
               LLM.record_usage(usage_attrs(%{user: user, org: org}))

      assert usage.provider == "anthropic"
      assert usage.input_tokens == 100
      assert usage.operation == "code_generation"
    end

    test "returns error with missing required fields" do
      assert {:error, changeset} = LLM.record_usage(%{})
      refute changeset.valid?
    end
  end
end
