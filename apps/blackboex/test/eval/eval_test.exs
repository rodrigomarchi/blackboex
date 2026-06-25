defmodule Blackboex.EvalTest do
  @moduledoc """
  Runs every `Blackboex.Eval` case as an individual ExUnit test, turning the
  eval harness into a permanent regression gate. Deterministic (no live LLM, no
  DB), so it runs in the normal suite; filter with `mix test --only eval`.
  """

  use ExUnit.Case, async: false

  @moduletag :eval

  alias Blackboex.Eval

  test "the eval harness has cases in every category" do
    categories = Eval.cases() |> Enum.map(& &1.category) |> Enum.uniq() |> Enum.sort()
    assert categories == [:cache, :golden, :injection, :security]
  end

  for eval_case <- Eval.cases() do
    @eval_id eval_case.id

    test "[#{eval_case.category}] #{eval_case.id} — #{eval_case.description}" do
      result = Eval.run_case_by_id(@eval_id)
      assert result.status == :pass, result.detail
    end
  end
end
