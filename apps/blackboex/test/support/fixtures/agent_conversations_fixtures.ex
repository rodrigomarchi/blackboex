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
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent.Fix
  alias Blackboex.Repo

  @doc """
  Creates an `AgentConversation`. Defaults to an api subject.

  Options: `:api`/`:flow`/`:page`/`:playground` (the subject entity),
  `:subject_type`, `:user`, `:org`, plus any field overrides.
  """
  @spec agent_conversation_fixture(map()) :: AgentConversation.t()
  def agent_conversation_fixture(attrs) do
    {subject_type, subject} = resolve_subject(attrs)

    default =
      %{
        subject_type: subject_type,
        organization_id: subject.organization_id,
        project_id: subject.project_id
      }
      |> put_subject_fk(subject_type, subject.id)

    extra = Map.drop(attrs, [:user, :org, :project, :api, :flow, :page, :playground])

    {:ok, conversation} =
      %AgentConversation{}
      |> AgentConversation.changeset(Map.merge(default, extra))
      |> Repo.insert()

    conversation
  end

  defp resolve_subject(%{subject_type: :flow} = attrs) do
    flow =
      attrs[:flow] ||
        Blackboex.FlowsFixtures.flow_fixture(Map.take(attrs, [:user, :org, :project]))

    {:flow, flow}
  end

  defp resolve_subject(%{subject_type: :page} = attrs) do
    page =
      attrs[:page] ||
        Blackboex.PagesFixtures.page_fixture(Map.take(attrs, [:user, :org, :project]))

    {:page, page}
  end

  defp resolve_subject(%{subject_type: :playground} = attrs) do
    playground =
      attrs[:playground] ||
        Blackboex.PlaygroundsFixtures.playground_fixture(Map.take(attrs, [:user, :org, :project]))

    {:playground, playground}
  end

  defp resolve_subject(attrs) do
    api =
      attrs[:api] || Blackboex.ApisFixtures.api_fixture(Map.take(attrs, [:user, :org, :project]))

    {:api, api}
  end

  defp put_subject_fk(attrs, :api, id), do: Map.put(attrs, :api_id, id)
  defp put_subject_fk(attrs, :flow, id), do: Map.put(attrs, :flow_id, id)
  defp put_subject_fk(attrs, :page, id), do: Map.put(attrs, :page_id, id)
  defp put_subject_fk(attrs, :playground, id), do: Map.put(attrs, :playground_id, id)

  @doc """
  Creates an `AgentRun`. Auto-wires a conversation and a user when not given.
  """
  @spec agent_run_fixture(map()) :: AgentRun.t()
  def agent_run_fixture(attrs \\ %{}) do
    conversation =
      attrs[:conversation] ||
        agent_conversation_fixture(
          Map.take(attrs, [:subject_type, :user, :org, :project, :api, :flow, :page, :playground])
        )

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

    extra =
      Map.drop(attrs, [:conversation, :user, :org, :project, :api, :flow, :page, :playground])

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
        agent_run_fixture(
          Map.take(attrs, [:conversation, :user, :org, :project, :api, :flow, :page, :playground])
        )

    extra =
      Map.drop(attrs, [
        :run,
        :conversation,
        :user,
        :org,
        :project,
        :api,
        :flow,
        :page,
        :playground
      ])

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

  @doc """
  A proposal of the Flow agent that waits for a decision and fixes an execution that failed.

  Options: `:failed` (the execution), `:definition` (what it proposes) and `:user`.
  """
  @spec fix_proposal_fixture(map()) :: Blackboex.ArtifactProposals.ArtifactProposal.t()
  def fix_proposal_fixture(%{failed: failed, definition: definition, user: user}) do
    flow = Blackboex.Flows.get_flow(failed.organization_id, failed.flow_id)

    run =
      agent_run_fixture(%{
        subject_type: :flow,
        flow: flow,
        user: user,
        run_type: :edit,
        status: :completed,
        trigger_message: Fix.message(failed),
        input: %{"failed_execution_id" => failed.id}
      })

    {:ok, %{proposal_id: id}} =
      ArtifactProposals.propose_for_run(flow, run, %{"definition" => definition})

    ArtifactProposals.get_proposal(flow.organization_id, id)
  end
end
