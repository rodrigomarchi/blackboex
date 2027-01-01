defmodule Blackboex.Agents.Adapter do
  @moduledoc """
  Contract every concrete agent implements; the generic `Blackboex.Agents.Engine`
  drives everything else (validation, persistence, streaming, lifecycle, PubSub).

  An adapter isolates ONLY what genuinely differs per family:

    * which subject it serves and its timeout,
    * authorization,
    * how to resolve the live subject struct from a persisted run,
    * how to derive the run_type + variant `input` payload from a request,
    * how to run the LLM pipeline (reusing the existing per-family pipeline),
    * how to persist the produced artifact,
    * (optional) stateful streaming-chunk parsing (fence state machines).
  """

  alias Blackboex.AgentConversations.AgentRun

  @type subject :: struct()
  @type scope :: map()
  @type run :: AgentRun.t()
  # Receives raw LLM tokens; the StreamManager turns them into :agent_delta msgs.
  @type token_sink :: (String.t() -> :ok)
  @type result :: %{required(:summary) => String.t(), optional(any()) => any()}
  @type stream_message :: %{kind: atom(), delta: String.t()}

  # A reviewable plan an adapter produces for a `:plan` run. `markdown` is the
  # editable body shown to the user; `steps` become ordered PlanTasks.
  @type plan_step :: %{
          required(:title) => String.t(),
          optional(:acceptance_criteria) => [String.t()]
        }
  @type plan_result :: %{
          required(:title) => String.t(),
          required(:markdown) => String.t(),
          required(:summary) => String.t(),
          optional(:steps) => [plan_step()],
          optional(any()) => any()
        }

  @callback subject_type() :: :api | :flow | :page | :playground
  @callback timeout_ms() :: pos_integer()
  @callback authorize(action :: atom(), scope(), subject()) :: :ok | {:error, term()}
  @callback load_subject(run()) :: subject() | nil
  @callback build_run_args(subject(), message :: String.t(), opts :: keyword()) ::
              %{run_type: atom(), input: map()}
  # `opts` has:
  #   * `:request` - what the model must do. Use it, and not the `trigger_message` of the run: it
  #     also has the plan that a person approved
  #   * `:history` - the turns before this one, oldest first
  #   * `:on_usage` - give it to every call to the model, or its cost is not in the run
  #   * `:on_partial` - takes a result that is already good, for when the run stops before its end
  # An error is a sentence for the person, or a failure of `Blackboex.LLM`.
  @callback run_pipeline(run(), token_sink(), opts :: keyword()) ::
              {:ok, result()} | {:error, term()}
  @callback apply_result(run(), result()) :: {:ok, term()} | {:error, term()}

  # Optional stateful stream parsing. When `parse_stream_chunk/2` is exported the
  # StreamManager drives it (init via `initial_stream_state/0`, drain via
  # `flush_stream/1`); otherwise tokens pass through as `kind: :content`.
  @callback initial_stream_state() :: term()
  @callback parse_stream_chunk(state :: term(), chunk :: String.t()) ::
              {[stream_message()], term()}
  @callback flush_stream(state :: term()) :: {[stream_message()], term()}

  # Optional side effect on terminal failure (after the run is marked failed and
  # the `:agent_run_failed` broadcast fired). The API adapter uses it to flip the
  # owning `Api.generation_status` to "failed"; families with no such subject
  # state simply don't implement it.
  @callback on_failure(run(), reason :: String.t()) :: :ok

  # Optional side effect when a person cancels the run: nothing failed, and nothing works.
  @callback on_cancel(run()) :: :ok

  # ── Optional planning seam ───────────────────────────────────────────────
  #
  # A family opts into "plan before implement" by exporting `plan_pipeline/3`
  # (and, optionally, `supports_planning?/0` to gate it dynamically). For a
  # `:plan` run the generic ChainRunner calls `plan_pipeline/3` INSTEAD of
  # `run_pipeline/3`, then persists the returned plan as a polymorphic
  # `Blackboex.Plans.Plan` (subject = this run's subject) — the adapter never
  # touches the artifact during planning. On approval the runtime enqueues a
  # normal execute run carrying `input["approved_plan_id"]`, and `opts[:request]`
  # has the text of the plan.
  @callback supports_planning?() :: boolean()
  @callback plan_pipeline(run(), token_sink(), opts :: keyword()) ::
              {:ok, plan_result()} | {:error, term()}

  @optional_callbacks [
    initial_stream_state: 0,
    parse_stream_chunk: 2,
    flush_stream: 1,
    on_failure: 2,
    on_cancel: 1,
    supports_planning?: 0,
    plan_pipeline: 3
  ]
end
