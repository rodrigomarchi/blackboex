defmodule Blackboex.Plans do
  @moduledoc """
  Public facade for reviewable plans produced by individual artifact agents.

  Plans are scoped to one artifact (`:api`, `:flow`, `:page`, or `:playground`).
  A plan is drafted by a plan-mode agent run, reviewed by the user, then approved
  into a single execute run for the same artifact.
  """

  alias Blackboex.Plans.Plans

  @type plan_error ::
          :concurrent_active_plan
          | :already_terminal
          | :plan_not_found
          | Ecto.Changeset.t()

  # ── Plan lookups & lists ───────────────────────────────────────

  defdelegate get_plan!(id), to: Plans
  defdelegate get_draft_plan(subject_type, subject_id), to: Plans

  @doc "What the person says in the chat when they approve a plan."
  @spec approval_message(Blackboex.Plans.Plan.t()) :: String.t()
  def approval_message(plan), do: "Build this plan:\n\n#{plan.markdown_body}"

  # ── Plan transitions ──────────────────────────────────────────

  defdelegate create_draft_plan(subject, user, attrs), to: Plans

  @doc "Links a draft plan to its anchoring AgentRun."
  @spec attach_run(Blackboex.Plans.Plan.t(), Ecto.UUID.t()) ::
          {:ok, Blackboex.Plans.Plan.t()} | {:error, Ecto.Changeset.t()}
  defdelegate attach_run(plan, run_id), to: Plans

  @doc "Best-effort delete of a discarded draft plan by id."
  @spec discard_plan(Ecto.UUID.t()) :: :ok
  defdelegate discard_plan(plan_id), to: Plans

  @doc """
  Approves a draft plan and persists the reviewed markdown body.

  Approval is race-guarded by the partial unique index that allows at most one
  active (`approved` or `running`) plan per artifact subject.
  """
  @spec approve_plan(Blackboex.Plans.Plan.t(), map(), %{markdown_body: String.t()}) ::
          {:ok, Blackboex.Plans.Plan.t()} | {:error, plan_error()}
  def approve_plan(plan, user, attrs), do: Plans.approve_plan_with_race_guard(plan, user, attrs)

  defdelegate mark_plan_running(plan), to: Plans
  defdelegate mark_plan_done(plan), to: Plans
  defdelegate mark_plan_failed(plan, reason), to: Plans
end
