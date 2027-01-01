defmodule Blackboex.Agents.Topics do
  @moduledoc """
  The PubSub channel of the agents. Each API, flow, page or playground (the subject) has
  one topic, `agent:subject:<subject_type>:<subject_id>`, and it carries everything about
  all of its runs. A screen subscribes when it opens, before any run exists, so it cannot
  miss the end of a run that is quick.

  Every message has the `run_id`: a screen ignores the runs that it does not follow.

      {:agent_run_started,   %{run_id, subject_type, subject_id, run_type}}
      {:agent_delta,         %{run_id, kind, delta}}    # kind: :content | :code | :definition | :explain
      {:agent_stream_reset,  %{run_id, doing}}          # another step starts; `doing` names it, or is nil
      {:agent_run_completed, %{run_id, result}}
      {:agent_run_failed,    %{run_id, reason}}         # run_id is nil when no run was created

  The API agent also sends its steps (see `Blackboex.Agents.Adapters.Api.PipelineBridge`).
  """

  @pubsub Blackboex.PubSub

  @spec subject_topic(atom() | String.t(), Ecto.UUID.t()) :: String.t()
  def subject_topic(subject_type, subject_id), do: "agent:subject:#{subject_type}:#{subject_id}"

  @spec subscribe(atom(), Ecto.UUID.t()) :: :ok | {:error, term()}
  def subscribe(subject_type, subject_id),
    do: Phoenix.PubSub.subscribe(@pubsub, subject_topic(subject_type, subject_id))

  @doc "Sends a message about a run (or about any map with its subject)."
  @spec broadcast(
          %{:subject_type => atom(), :subject_id => Ecto.UUID.t(), optional(any()) => any()},
          tuple()
        ) ::
          :ok | {:error, term()}
  def broadcast(%{subject_type: type, subject_id: id}, message),
    do: Phoenix.PubSub.broadcast(@pubsub, subject_topic(type, id), message)
end
