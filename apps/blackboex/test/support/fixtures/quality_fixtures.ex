defmodule Blackboex.QualityFixtures do
  @moduledoc "Test helpers for the cases of quality of a flow."

  alias Blackboex.Quality
  alias Blackboex.Quality.TestCase

  @doc "A case of a flow. By default, any answer that is not `nothing` is good."
  @spec quality_case_fixture(map()) :: TestCase.t()
  def quality_case_fixture(%{flow: flow} = attrs) do
    defaults = %{name: "A case", input: %{}, checks: [%{kind: "has_not", value: "nothing"}]}

    {:ok, test_case} =
      Quality.create_case(flow, Map.merge(defaults, Map.delete(attrs, :flow)), nil)

    test_case
  end
end
