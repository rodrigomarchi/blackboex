defmodule Blackboex.LLM.UsageTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.LLM.Usage

  setup :create_user_and_org

  describe "changeset/2" do
    test "valid with required fields", %{user: user, org: org} do
      attrs = usage_attrs(%{user: user, org: org})
      changeset = Usage.changeset(%Usage{}, attrs)
      assert changeset.valid?
    end

    test "requires provider" do
      changeset = Usage.changeset(%Usage{}, %{})
      refute changeset.valid?
      assert %{provider: ["can't be blank"]} = errors_on(changeset)
    end
  end
end
