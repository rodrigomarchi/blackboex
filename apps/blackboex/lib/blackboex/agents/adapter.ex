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

  @callback subject_type() :: :api | :flow | :page | :playground | :project
  @callback timeout_ms() :: pos_integer()
  @callback authorize(action :: atom(), scope(), subject()) :: :ok | {:error, term()}
  @callback load_subject(run()) :: subject() | nil
  @callback build_run_args(subject(), message :: String.t(), opts :: keyword()) ::
              %{run_type: atom(), input: map()}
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

  @optional_callbacks [
    initial_stream_state: 0,
    parse_stream_chunk: 2,
    flush_stream: 1,
    on_failure: 2
  ]
end
