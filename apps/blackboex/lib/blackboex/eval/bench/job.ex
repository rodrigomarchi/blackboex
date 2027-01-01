defmodule Blackboex.Eval.Bench.Job do
  @moduledoc """
  One request to the AI that builds, and the checks that its result must pass.

  The model never sees `checks`. The request says the names of the fields, so a check never fails
  for a choice that the request left open.

  - a flow has maps: `:input`, `:outside` (what each type of step answers) and what to expect:
    `:output` (the fields that the answer must have), `:text` or `:fails`
  - an API has the body of tests, which use `call/1`
  - a playground has the texts that it must print

  `before` is what exists, for a change. `keeps` are the steps of a flow that must not change.
  """

  @enforce_keys [:id, :kind, :request, :checks]
  defstruct [:id, :kind, :request, :checks, :before, keeps: []]

  @type kind :: :flow | :api | :playground
  @type t :: %__MODULE__{
          id: String.t(),
          kind: kind(),
          request: String.t(),
          checks: [map() | {String.t(), String.t()} | String.t()],
          before: term(),
          keeps: [String.t()]
        }
end
