defmodule Blackboex.Plans.Plans do
  @moduledoc """
  Sub-context implementing the artifact plan state machine and data access.

  External callers use `Blackboex.Plans` (the facade). Query composition lives in
  `Blackboex.Plans.PlanQueries`.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Plans.Plan
  alias Blackboex.Plans.PlanQueries
  alias Blackboex.Plans.PlanTask
  alias Blackboex.Repo

  @terminal_statuses ~w(done failed)
  @active_statuses ~w(approved running)
  @subject_types [:api, :flow, :page, :playground]
  @uniq_active_idx "plans_one_active_per_subject_idx"

  @typedoc "An artifact subject the plan is for."
  @type subject :: %{
          required(:type) => :api | :flow | :page | :playground,
          required(:id) => Ecto.UUID.t(),
          required(:project_id) => Ecto.UUID.t()
        }

  @type plan_error ::
          :concurrent_active_plan
          | :already_terminal
          | :plan_not_found
          | Ecto.Changeset.t()

  # ── Query helpers ──────────────────────────────────────────────

  @spec list_plans_for_project(Ecto.UUID.t(), keyword()) :: [Plan.t()]
  def list_plans_for_project(project_id, opts \\ []) do
    project_id
    |> PlanQueries.for_project(opts)
    |> Repo.all()
  end

  @spec get_plan!(Ecto.UUID.t()) :: Plan.t()
  def get_plan!(id), do: Repo.get!(Plan, id)

  @spec get_active_plan(subject()) :: Plan.t() | nil
  def get_active_plan(%{type: type, id: id}) when type in @subject_types do
    type
    |> PlanQueries.active_for_subject(id)
    |> Repo.one()
  end

  @spec list_plans_for_conversation(Ecto.UUID.t(), keyword()) :: [Plan.t()]
  def list_plans_for_conversation(conversation_id, opts \\ []) do
    conversation_id
    |> PlanQueries.for_conversation(opts)
    |> Repo.all()
  end

  @spec get_active_plan_for_conversation(Ecto.UUID.t()) :: Plan.t() | nil
  def get_active_plan_for_conversation(conversation_id) do
    conversation_id
    |> PlanQueries.active_for_conversation()
    |> Repo.one()
  end

  @spec list_tasks(Plan.t()) :: [PlanTask.t()]
  def list_tasks(%Plan{id: id}) do
    id
    |> PlanQueries.tasks_for_plan()
    |> Repo.all()
  end

  @spec get_task!(Ecto.UUID.t()) :: PlanTask.t()
  def get_task!(id), do: Repo.get!(PlanTask, id)

  # ── Plan creation ─────────────────────────────────────────────

  @spec create_draft_plan(
          subject(),
          Blackboex.Accounts.User.t() | nil,
          %{
            user_message: String.t(),
            tasks: [map()],
            title: String.t(),
            markdown_body: String.t()
          }
        ) :: {:ok, Plan.t()} | {:error, plan_error()}
  def create_draft_plan(
        %{type: type, id: id, project_id: project_id},
        _user,
        %{tasks: tasks} = attrs
      )
      when type in @subject_types and is_list(tasks) do
    plan_attrs =
      %{
        subject_type: type,
        project_id: project_id,
        status: "draft",
        title: Map.fetch!(attrs, :title),
        user_message: Map.fetch!(attrs, :user_message),
        markdown_body: Map.fetch!(attrs, :markdown_body),
        run_id: Map.get(attrs, :run_id)
      }
      |> put_subject_fk(type, id)

    Repo.transaction(fn ->
      with {:ok, plan} <- insert_plan(plan_attrs),
           {:ok, _} <- insert_tasks(plan, tasks) do
        Repo.preload(plan, :tasks)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp put_subject_fk(attrs, :api, id), do: Map.put(attrs, :api_id, id)
  defp put_subject_fk(attrs, :flow, id), do: Map.put(attrs, :flow_id, id)
  defp put_subject_fk(attrs, :page, id), do: Map.put(attrs, :page_id, id)
  defp put_subject_fk(attrs, :playground, id), do: Map.put(attrs, :playground_id, id)

  defp insert_plan(attrs) do
    %Plan{}
    |> Plan.changeset(attrs)
    |> Repo.insert()
  end

  defp insert_tasks(_plan, []), do: {:ok, []}

  defp insert_tasks(plan, tasks) do
    tasks
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {raw, idx}, {:ok, acc} ->
      attrs =
        raw
        |> Map.new()
        |> Map.put(:plan_id, plan.id)
        |> Map.put_new(:order, idx)

      case %PlanTask{} |> PlanTask.changeset(attrs) |> Repo.insert() do
        {:ok, task} -> {:cont, {:ok, [task | acc]}}
        {:error, cs} -> {:halt, {:error, cs}}
      end
    end)
  end

  @doc """
  Links a draft plan to its anchoring `AgentRun`.
  """
  @spec attach_run(Plan.t(), Ecto.UUID.t()) :: {:ok, Plan.t()} | {:error, Ecto.Changeset.t()}
  def attach_run(%Plan{} = plan, run_id) when is_binary(run_id) do
    plan
    |> Plan.status_changeset(%{status: plan.status, run_id: run_id})
    |> Repo.update()
  end

  @doc """
  Best-effort delete of a **draft** plan by id.
  """
  @spec discard_plan(Ecto.UUID.t()) :: :ok
  def discard_plan(plan_id) when is_binary(plan_id) do
    case Repo.get(Plan, plan_id) do
      %Plan{status: "draft"} = plan ->
        _ = Repo.delete(plan)
        :ok

      _ ->
        :ok
    end
  end

  # ── Approval ──────────────────────────────────────────────────

  @spec approve_plan(Plan.t(), map(), %{markdown_body: String.t()}) ::
          {:ok, Plan.t()} | {:error, plan_error()}
  def approve_plan(%Plan{} = plan, user, %{markdown_body: markdown}) when is_binary(markdown) do
    Repo.transaction(fn ->
      plan.id |> lock_plan() |> approve_locked(user, markdown)
    end)
    |> translate_active_constraint()
  end

  defp approve_locked(nil, _user, _markdown), do: Repo.rollback(:plan_not_found)

  defp approve_locked(%Plan{status: status}, _user, _markdown)
       when status in @terminal_statuses or status in @active_statuses,
       do: Repo.rollback(:already_terminal)

  defp approve_locked(%Plan{status: "draft"} = plan, user, markdown) do
    cs =
      plan
      |> Plan.status_changeset(%{
        status: "approved",
        approved_by_user_id: user_id(user),
        approved_at: DateTime.utc_now()
      })
      |> Ecto.Changeset.put_change(:markdown_body, markdown)

    case Repo.update(cs) do
      {:ok, approved} -> approved
      {:error, cs} -> Repo.rollback(cs)
    end
  end

  defp user_id(%{id: id}), do: id
  defp user_id(_), do: nil

  # When the partial-unique index trips, Ecto's `unique_constraint/3` turns the
  # violation into a changeset error keyed on `:subject_id`. Translate it to the
  # structured tuple callers expect.
  defp translate_active_constraint({:ok, _} = ok), do: ok

  defp translate_active_constraint({:error, %Ecto.Changeset{} = cs}) do
    if active_constraint_error?(cs.errors) do
      {:error, :concurrent_active_plan}
    else
      {:error, cs}
    end
  end

  defp translate_active_constraint(other), do: other

  defp active_constraint_error?(errors) do
    Enum.any?(errors, fn
      {:subject_id, {_msg, opts}} ->
        Keyword.get(opts, :constraint) == :unique and
          Keyword.get(opts, :constraint_name) == @uniq_active_idx

      _ ->
        false
    end)
  end

  defp wrap_constraint_call(fun) do
    fun.()
  rescue
    e in Ecto.ConstraintError ->
      if e.constraint == @uniq_active_idx do
        {:error, :concurrent_active_plan}
      else
        reraise e, __STACKTRACE__
      end
  end

  @spec approve_plan_with_race_guard(Plan.t(), map(), %{markdown_body: String.t()}) ::
          {:ok, Plan.t()} | {:error, plan_error()}
  def approve_plan_with_race_guard(plan, user, attrs) do
    wrap_constraint_call(fn -> approve_plan(plan, user, attrs) end)
  end

  # ── Plan transitions (state machine) ───────────────────────────

  @spec mark_plan_running(Plan.t()) :: {:ok, Plan.t()} | {:error, plan_error()}
  def mark_plan_running(%Plan{status: "approved"} = plan) do
    plan
    |> Plan.status_changeset(%{status: "running"})
    |> Repo.update()
  end

  def mark_plan_running(%Plan{status: "running"} = plan), do: {:ok, plan}

  def mark_plan_running(%Plan{status: status}) when status in @terminal_statuses,
    do: {:error, :already_terminal}

  def mark_plan_running(%Plan{}), do: {:error, :already_terminal}

  @spec mark_plan_done(Plan.t()) :: {:ok, Plan.t()} | {:error, plan_error()}
  def mark_plan_done(%Plan{status: status} = plan) when status in ~w(approved running) do
    plan
    |> Plan.status_changeset(%{status: "done"})
    |> Repo.update()
  end

  def mark_plan_done(%Plan{status: "done"} = plan), do: {:ok, plan}
  def mark_plan_done(%Plan{}), do: {:error, :already_terminal}

  @spec mark_plan_failed(Plan.t(), String.t()) :: {:ok, Plan.t()} | {:error, plan_error()}
  def mark_plan_failed(%Plan{status: status} = plan, reason)
      when status in ~w(approved running) and is_binary(reason) do
    plan
    |> Plan.status_changeset(%{status: "failed", failure_reason: reason})
    |> Repo.update()
  end

  def mark_plan_failed(%Plan{status: "failed"} = plan, _reason), do: {:ok, plan}
  def mark_plan_failed(%Plan{}, _reason), do: {:error, :already_terminal}

  defp lock_plan(plan_id),
    do: Repo.one(from p in Plan, where: p.id == ^plan_id, lock: "FOR UPDATE")
end
