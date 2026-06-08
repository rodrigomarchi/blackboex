defmodule Blackboex.ProjectAgent do
  @moduledoc """
  Public facade for the Project Agent: opens a `ProjectConversation` +
  `ProjectRun`, enqueues the `KickoffWorker` (which calls the `Planner`
  and persists a draft `Plan`), and exposes the approval entry point that
  enqueues the `PlanRunnerWorker` to execute the approved plan.

  External callers (web, workers) MUST use this facade — never reach into
  `Blackboex.ProjectAgent.{Planner, KickoffWorker, PlanRunnerWorker,
  BroadcastAdapter, ProjectIndex}` directly.
  """

  alias Blackboex.Accounts.{Scope, User}
  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.{AgentConversation, AgentRun}
  alias Blackboex.Organizations
  alias Blackboex.Plans
  alias Blackboex.Plans.Plan
  alias Blackboex.ProjectAgent.KickoffWorker
  alias Blackboex.ProjectAgent.PlanRunnerWorker
  alias Blackboex.Projects
  alias Blackboex.Projects.Project
  alias Blackboex.Repo

  @max_message_chars 10_000

  @doc """
  Opens a (or reuses the) `ProjectConversation` for the project, creates
  a new `ProjectRun` (`run_type: "plan"`), and enqueues the
  `KickoffWorker` which will call the planner.

  Returns `{:ok, conversation, run}` on success.
  """
  @spec start_planning(Project.t(), User.t() | Scope.t() | map(), term()) ::
          {:ok, AgentConversation.t(), AgentRun.t()}
          | {:error,
             :invalid_message
             | :empty_message
             | :message_too_long
             | :forbidden
             | :agent_busy
             | term()}
  def start_planning(%Project{} = project, caller, user_message) do
    with {:ok, message} <- normalize_message(user_message),
         {:ok, user, org, membership} <- normalize_caller(project, caller),
         :ok <- authorize_project_access(org, membership, project, user) do
      project
      |> create_run_and_enqueue(user, message)
      |> unwrap_start_transaction()
    end
  end

  @doc """
  Creates a draft continuation plan for a partial/failed parent plan and
  enqueues the continuation `KickoffWorker` in the same transaction.
  """
  @spec start_continuation(Project.t(), User.t() | Scope.t() | map(), Plan.t()) ::
          {:ok, Plan.t()}
          | {:error,
             :forbidden
             | :agent_busy
             | :parent_still_active
             | term()}
  def start_continuation(%Project{} = project, caller, %Plan{} = parent_plan) do
    with {:ok, user, org, membership} <- normalize_caller(project, caller),
         :ok <- authorize_project_access(org, membership, project, user),
         :ok <- ensure_plan_belongs_to_project(parent_plan, project) do
      project
      |> create_continuation_and_enqueue(user, parent_plan)
      |> unwrap_plan_transaction()
    end
  end

  @doc """
  Approves a `:draft` `Plan` (re-validating its possibly user-edited
  markdown body via `Plans.approve_plan/3`) and enqueues the
  `PlanRunnerWorker` to start executing it.

  Returns `{:ok, approved_plan}` on success or the same error tuples as
  `Plans.approve_plan/3` (notably `{:error, :concurrent_active_plan}`,
  `{:error, :already_terminal}`, `{:error, {:invalid_markdown_edit,
  violations}}`).
  """
  @spec approve_and_run(Plan.t(), User.t(), %{markdown_body: String.t()}) ::
          {:ok, Plan.t()} | {:error, term()}
  def approve_and_run(%Plan{} = plan, %User{} = user, %{markdown_body: _} = attrs) do
    with {:ok, project} <- fetch_plan_project(plan),
         {:ok, ^user, org, membership} <- normalize_caller(project, user),
         :ok <- authorize_project_access(org, membership, project, user) do
      plan
      |> approve_and_enqueue_runner(user, attrs)
      |> unwrap_plan_transaction()
    end
  end

  defp normalize_message(message) when is_binary(message) do
    case String.trim(message) do
      "" -> {:error, :empty_message}
      trimmed when byte_size(trimmed) > @max_message_chars -> {:error, :message_too_long}
      trimmed -> {:ok, trimmed}
    end
  end

  defp normalize_message(_message), do: {:error, :invalid_message}

  defp normalize_caller(project, %User{} = user) do
    with %{} = org <- Organizations.get_organization(project.organization_id),
         %{} = membership <- Organizations.get_user_membership(org, user) do
      {:ok, user, org, membership}
    else
      _ -> {:error, :forbidden}
    end
  end

  defp normalize_caller(
         %Project{organization_id: organization_id},
         %Scope{user: %User{} = user, organization: %{id: organization_id} = org} = scope
       ) do
    membership = scope.membership || Organizations.get_user_membership(org, user)
    {:ok, user, org, membership}
  end

  defp normalize_caller(
         %Project{organization_id: organization_id},
         %{user: %User{} = user, organization: %{id: organization_id} = org} = scope
       ) do
    membership = Map.get(scope, :membership) || Organizations.get_user_membership(org, user)
    {:ok, user, org, membership}
  end

  defp normalize_caller(_project, _caller), do: {:error, :forbidden}

  defp authorize_project_access(org, membership, project, user) do
    if Projects.user_has_project_access?(org, membership, project, user) do
      :ok
    else
      {:error, :forbidden}
    end
  end

  defp ensure_plan_belongs_to_project(%Plan{project_id: project_id}, %Project{id: project_id}),
    do: :ok

  defp ensure_plan_belongs_to_project(%Plan{}, %Project{}), do: {:error, :forbidden}

  defp fetch_plan_project(%Plan{project_id: project_id}) do
    case Repo.get(Project, project_id) do
      nil -> {:error, :forbidden}
      project -> {:ok, project}
    end
  end

  defp create_run_and_enqueue(project, user, user_message) do
    Repo.transaction(fn ->
      with {:ok, conversation} <-
             AgentConversations.get_or_create_active_conversation(%{
               type: :project,
               id: project.id,
               organization_id: project.organization_id,
               project_id: project.id
             }),
           {:ok, run} <-
             AgentConversations.create_run(%{
               conversation_id: conversation.id,
               subject_type: :project,
               subject_id: project.id,
               project_id: project.id,
               organization_id: project.organization_id,
               user_id: user.id,
               run_type: :plan,
               status: :pending,
               trigger_message: user_message
             }),
           {:ok, _job} <- enqueue_kickoff(project, user, user_message, run) do
        {conversation, run}
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp unwrap_start_transaction({:ok, {conversation, run}}), do: {:ok, conversation, run}
  defp unwrap_start_transaction({:error, reason}), do: {:error, reason}

  defp create_continuation_and_enqueue(project, user, parent_plan) do
    Repo.transaction(fn ->
      with {:ok, draft} <- Plans.start_continuation(parent_plan, user),
           {:ok, _job} <- enqueue_continuation_kickoff(project, user, parent_plan, draft) do
        draft
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp unwrap_plan_transaction({:ok, %Plan{} = plan}), do: {:ok, plan}
  defp unwrap_plan_transaction({:error, reason}), do: {:error, reason}

  defp approve_and_enqueue_runner(plan, user, attrs) do
    Repo.transaction(fn ->
      with {:ok, approved} <- Plans.approve_plan(plan, user, attrs),
           {:ok, _job} <- enqueue_plan_runner(approved) do
        approved
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @spec enqueue_plan_runner(Plan.t()) :: {:ok, Oban.Job.t()} | {:error, Ecto.Changeset.t()}
  defp enqueue_plan_runner(%Plan{} = approved) do
    %{"plan_id" => approved.id}
    |> PlanRunnerWorker.new()
    |> Oban.insert()
  end

  @spec enqueue_kickoff(Project.t(), User.t(), String.t(), AgentRun.t()) ::
          {:ok, Oban.Job.t()} | {:error, :agent_busy | Ecto.Changeset.t()}
  defp enqueue_kickoff(project, user, user_message, run) do
    %{
      "project_id" => project.id,
      "organization_id" => project.organization_id,
      "user_id" => user.id,
      "user_message" => user_message,
      "run_id" => run.id
    }
    |> KickoffWorker.new()
    |> Oban.insert()
    |> normalize_insert_result()
  end

  @spec enqueue_continuation_kickoff(Project.t(), User.t(), Plan.t(), Plan.t()) ::
          {:ok, Oban.Job.t()} | {:error, :agent_busy | Ecto.Changeset.t()}
  defp enqueue_continuation_kickoff(project, user, parent_plan, draft) do
    %{
      "project_id" => project.id,
      "organization_id" => project.organization_id,
      "user_id" => user.id,
      "user_message" => parent_plan.user_message,
      "continuation" => true,
      "parent_plan_id" => parent_plan.id,
      "plan_id" => draft.id
    }
    |> KickoffWorker.new()
    |> Oban.insert()
    |> normalize_insert_result()
  end

  defp normalize_insert_result({:ok, %Oban.Job{conflict?: true}}), do: {:error, :agent_busy}
  defp normalize_insert_result(other), do: other
end
