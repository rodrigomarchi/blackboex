defmodule Blackboex.Agents.SubjectTest do
  use ExUnit.Case, async: true

  @moduletag :unit

  alias Blackboex.Agents.Subject

  @types %{
    subject_type: :string,
    api_id: :string,
    flow_id: :string,
    page_id: :string,
    playground_id: :string
  }

  defp errors(attrs) do
    changeset = Subject.validate(Ecto.Changeset.change({%{}, @types}, attrs))
    Keyword.keys(changeset.errors)
  end

  test "a subject needs its own foreign key, and only that one" do
    for type <- Subject.types() do
      attrs = Subject.put_foreign_key(%{subject_type: type}, type, "id")

      assert errors(attrs) == []
      assert length(errors(%{subject_type: type})) == 1

      other = Enum.find(Subject.types(), &(&1 != type))
      assert length(errors(Subject.put_foreign_key(attrs, other, "id"))) == 1
    end
  end

  test "without a type, other validations report the problem" do
    assert errors(%{api_id: "id"}) == []
  end
end
