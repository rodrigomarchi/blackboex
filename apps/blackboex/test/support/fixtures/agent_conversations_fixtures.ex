defmodule Blackboex.AgentConversationsFixtures do
  @moduledoc """
  Test helpers for the unified `agent_*` schemas.

  `agent_conversation_fixture/1` defaults to an **api** subject (auto-creating the
  api via `ApisFixtures`); pass `:subject_type` + the matching entity to build a
  conversation for another family. Conversations/runs are inserted via their
  changesets; events use `AgentConversations.next_sequence/1` (same pattern as the
  per-family event fixtures).
  """

  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.AgentConversation
  alias Blackboex.AgentConversations.AgentEvent
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Repo

  @doc """
  Creates an `AgentConversation`. Defaults to an api subject.

  Options: `:api`/`:flow`/`:page`/`:playground`/`:project` (the subject entity),
  `:subject_type`, `:user`, `:org`, plus any field overrides. Pass
  `subject_type: :project` (with an optional `:project`) to build a
  project-subject conversation.
  """
  @spec agent_conversation_fixture(map()) :: AgentConversation.t()
  def agent_conversation_fixture(%{subject_type: :project} = attrs) do
    project =
      attrs[:project] ||
        Blackboex.ProjectsFixtures.project_fixture(Map.take(attrs, [:user, :org]))

    default = %{
      subject_type: :project,
      organization_id: project.organization_id,
      project_id: project.id
    }

    extra = Map.drop(attrs, [:user, :org, :project])

    {:ok, conversation} =
      %AgentConversation{}
      |> AgentConversation.changeset(Map.merge(default, extra))
      |> Repo.insert()

    conversation
  end

  def agent_conversation_fixture(attrs) do
    api =
      attrs[:api] || Blackboex.ApisFixtures.api_fixture(Map.take(attrs, [:user, :org, :project]))

    default = %{
      subject_type: :api,
      organization_id: api.organization_id,
      project_id: api.project_id,
      api_id: api.id
    }

    extra = Map.drop(attrs, [:user, :org, :project, :api])

    {:ok, conversation} =
      %AgentConversation{}
      |> AgentConversation.changeset(Map.merge(default, extra))
      |> Repo.insert()

    conversation
  end

  @doc """
  Creates an `AgentRun`. Auto-wires a conversation and a user when not given.
  """
  @spec agent_run_fixture(map()) :: AgentRun.t()
  def agent_run_fixture(attrs \\ %{}) do
    conversation =
      attrs[:conversation] ||
        agent_conversation_fixture(Map.take(attrs, [:subject_type, :user, :org, :project, :api]))

    user = attrs[:user] || Blackboex.AccountsFixtures.user_fixture()

    default = %{
      conversation_id: conversation.id,
      subject_type: conversation.subject_type,
      subject_id: conversation.subject_id,
      organization_id: conversation.organization_id,
      project_id: conversation.project_id,
      user_id: user.id,
      run_type: :generation,
      status: :pending
    }

    extra = Map.drop(attrs, [:conversation, :user, :org, :project, :api])

    {:ok, run} =
      %AgentRun{}
      |> AgentRun.changeset(Map.merge(default, extra))
      |> Repo.insert()

    run
  end

  @doc """
  Creates an `AgentEvent` for a run. Auto-assigns the next sequence unless given.
  """
  @spec agent_event_fixture(map()) :: AgentEvent.t()
  def agent_event_fixture(attrs \\ %{}) do
    run =
      attrs[:run] ||
        agent_run_fixture(Map.take(attrs, [:conversation, :user, :org, :project, :api]))

    extra = Map.drop(attrs, [:run, :conversation, :user, :org, :project, :api])
    sequence = Map.get(extra, :sequence, AgentConversations.next_sequence(run.id))

    default = %{
      run_id: run.id,
      conversation_id: run.conversation_id,
      sequence: sequence,
      event_type: :user_message,
      content: "hello"
    }

    {:ok, event} =
      %AgentEvent{}
      |> AgentEvent.changeset(Map.merge(default, Map.put(extra, :sequence, sequence)))
      |> Repo.insert()

    event
  end
end
