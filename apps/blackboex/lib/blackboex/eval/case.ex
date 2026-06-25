defmodule Blackboex.Eval.Case do
  @moduledoc """
  A single agent-evaluation case.

  Each case is self-contained: `check` is a 0-arity function returning `:ok` on
  success or `{:error, reason}` on failure. Cases are pure and deterministic —
  they exercise the real prompt builders and the real `CodeGen` pipeline without
  a live LLM or a database, so they can run in CI as a permanent regression gate.

  Categories mirror the agent-best-practices eval taxonomy:

    * `:injection` — prompt-injection resistance (untrusted data is framed as data)
    * `:security`  — the harness rejects unsafe / invalid generated code
    * `:golden`    — known-good input produces a passing artifact
    * `:cache`     — volatile data stays out of the cacheable system prefix
  """

  @enforce_keys [:id, :category, :description, :check]
  defstruct [:id, :category, :description, :check]

  @type category :: :injection | :security | :golden | :cache

  @type t :: %__MODULE__{
          id: String.t(),
          category: category(),
          description: String.t(),
          check: (-> :ok | {:error, String.t()})
        }
end
