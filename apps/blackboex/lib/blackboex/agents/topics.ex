defmodule Blackboex.Agents.Topics do
  @moduledoc """
  Single source of the unified agent PubSub vocabulary (plano §2.2.e), replacing
  the four divergent per-family topic/message conventions.

  Topics:

    * `agent:run:<run_id>` — streaming deltas + terminal events of one run.
    * `agent:subject:<subject_type>:<subject_id>` — subject-level lifecycle
      (the LiveView subscribes here before any run exists).

  Messages (the canonical tuples — emit exactly these):

      {:agent_run_started,   %{run_id, subject_type, subject_id, run_type}}  # subject topic
      {:agent_delta,         %{run_id, kind, delta}}                          # run topic; kind: :content|:code|:definition|:tool
      {:agent_run_completed, %{run_id, result}}                              # run topic
      {:agent_run_failed,    %{run_id, reason}}                              # run topic
  """

  @pubsub Blackboex.PubSub

  @spec run_topic(Ecto.UUID.t()) :: String.t()
  def run_topic(run_id), do: "agent:run:#{run_id}"

  @spec subject_topic(atom() | String.t(), Ecto.UUID.t()) :: String.t()
  def subject_topic(subject_type, subject_id), do: "agent:subject:#{subject_type}:#{subject_id}"

  @spec broadcast_run(Ecto.UUID.t(), tuple()) :: :ok | {:error, term()}
  def broadcast_run(run_id, message),
    do: Phoenix.PubSub.broadcast(@pubsub, run_topic(run_id), message)

  @spec broadcast_subject(atom() | String.t(), Ecto.UUID.t(), tuple()) :: :ok | {:error, term()}
  def broadcast_subject(subject_type, subject_id, message) do
    Phoenix.PubSub.broadcast(@pubsub, subject_topic(subject_type, subject_id), message)
  end
end
