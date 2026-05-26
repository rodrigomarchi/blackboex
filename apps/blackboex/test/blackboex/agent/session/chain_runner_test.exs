defmodule Blackboex.Agent.Session.ChainRunnerTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.Agent.Session
  alias Blackboex.Agent.Session.ChainRunner
  alias Blackboex.Apis
  alias Blackboex.Conversations

  setup do
    {user, org} = user_and_org_fixture()
    project = Blackboex.Projects.get_default_project(org.id)
    api = api_fixture(%{user: user, org: org, project: project})
    conversation = conversation_fixture(api.id, org.id, project.id)

    run =
      run_fixture(%{
        conversation_id: conversation.id,
        api_id: api.id,
        user_id: user.id,
        organization_id: org.id,
        project_id: project.id,
        run_type: "edit",
        trigger_message: "Return version 2"
      })

    {:ok, run} = Conversations.update_run_metrics(run, %{started_at: DateTime.utc_now()})

    %{api: api, conversation: conversation, org: org, project: project, run: run, user: user}
  end

  describe "handle_chain_success/2 for edit runs" do
    test "falls back to code and test_code when edit result has no files list",
         %{
           api: api,
           conversation: conversation,
           org: org,
           run: run,
           user: user
         } do
      original_code = "def handle(_params), do: %{version: 1}"
      proposed_code = "def handle(_params), do: %{version: 2}"
      proposed_test = "defmodule HandlerTest do\n  use ExUnit.Case\nend"

      api_file_fixture(%{
        api: api,
        path: "/src/handler.ex",
        content: original_code,
        file_type: "source",
        created_by_id: user.id
      })

      state = %Session{
        run_id: run.id,
        api_id: api.id,
        conversation_id: conversation.id,
        run_type: "edit",
        trigger_message: "Return version 2",
        user_id: user.id,
        organization_id: org.id
      }

      result = %{
        code: proposed_code,
        test_code: proposed_test,
        summary: "Return version 2",
        usage: %{}
      }

      assert :ok = ChainRunner.handle_chain_success(state, result)

      assert Apis.get_file(api.id, "/src/handler.ex").content == original_code
      assert Apis.list_versions(api.id) == []

      proposal = Apis.get_edit_proposal_by_run(org.id, run.id)
      assert proposal.status == "pending"

      assert [
               %{"path" => "/src/handler.ex", "content" => ^proposed_code},
               %{"path" => "/test/handler_test.ex", "content" => ^proposed_test}
             ] = proposal.files
    end

    test "creates a pending proposal without changing live files or creating chat_edit version",
         %{
           api: api,
           conversation: conversation,
           org: org,
           run: run,
           user: user
         } do
      original_code = "def handle(_params), do: %{version: 1}"
      proposed_code = "def handle(_params), do: %{version: 2}"
      proposed_test = "defmodule HandlerTest do\n  use ExUnit.Case\nend"

      api_file_fixture(%{
        api: api,
        path: "/src/handler.ex",
        content: original_code,
        file_type: "source",
        created_by_id: user.id
      })

      state = %Session{
        run_id: run.id,
        api_id: api.id,
        conversation_id: conversation.id,
        run_type: "edit",
        trigger_message: "Return version 2",
        user_id: user.id,
        organization_id: org.id
      }

      result = %{
        code: proposed_code,
        test_code: proposed_test,
        files: [
          %{path: "/src/handler.ex", content: proposed_code, file_type: "source"}
        ],
        test_files: [
          %{path: "/test/handler_test.ex", content: proposed_test, file_type: "test"}
        ],
        documentation_md: "## Updated docs",
        summary: "Return version 2",
        usage: %{input_tokens: 12, output_tokens: 34, cost_cents: 9}
      }

      assert :ok = ChainRunner.handle_chain_success(state, result)

      assert Apis.get_file(api.id, "/src/handler.ex").content == original_code
      assert Apis.get_file(api.id, "/test/handler_test.ex") == nil
      assert Apis.list_versions(api.id) == []

      reloaded_run = Conversations.get_run!(run.id)
      assert reloaded_run.input_tokens == 12
      assert reloaded_run.output_tokens == 34
      assert reloaded_run.cost_cents == 9

      conversation = Conversations.get_conversation(conversation.id)
      assert conversation.total_cost_cents == 9

      proposal = Apis.get_edit_proposal_by_run(org.id, run.id)
      assert proposal.status == "pending"
      assert proposal.summary == "Return version 2"
      assert proposal.created_by_id == user.id

      assert [
               %{"path" => "/src/handler.ex", "content" => ^proposed_code},
               %{"path" => "/test/handler_test.ex", "content" => ^proposed_test},
               %{"path" => "/README.md", "content" => "## Updated docs"}
             ] = proposal.files
    end

    test "does not create an edit proposal after the run is cancelled",
         %{
           api: api,
           conversation: conversation,
           org: org,
           run: run,
           user: user
         } do
      original_code = "def handle(_params), do: %{version: 1}"
      proposed_code = "def handle(_params), do: %{version: 2}"

      api_file_fixture(%{
        api: api,
        path: "/src/handler.ex",
        content: original_code,
        file_type: "source",
        created_by_id: user.id
      })

      {:ok, _cancelled} = Conversations.cancel_run(run)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{run.id}")

      state = %Session{
        run_id: run.id,
        api_id: api.id,
        conversation_id: conversation.id,
        run_type: "edit",
        trigger_message: "Return version 2",
        user_id: user.id,
        organization_id: org.id
      }

      result = %{
        code: proposed_code,
        files: [%{path: "/src/handler.ex", content: proposed_code, file_type: "source"}],
        summary: "Return version 2",
        usage: %{}
      }

      assert :ok = ChainRunner.handle_chain_success(state, result)

      assert Conversations.get_run!(run.id).status == "cancelled"
      assert Apis.get_file(api.id, "/src/handler.ex").content == original_code
      assert Apis.get_edit_proposal_by_run(org.id, run.id) == nil
      refute_receive {:agent_completed, _}, 50
      refute_receive {:agent_failed, _}, 50
    end

    test "does not copy the live API validation report into an edit proposal", %{
      api: api,
      conversation: conversation,
      org: org,
      run: run,
      user: user
    } do
      {:ok, _api} =
        Apis.update_api(api, %{
          validation_report: %{
            "overall" => "pass",
            "compilation" => "pass",
            "source" => "current_live_api"
          }
        })

      state = %Session{
        run_id: run.id,
        api_id: api.id,
        conversation_id: conversation.id,
        run_type: "edit",
        trigger_message: "Return version 2",
        user_id: user.id,
        organization_id: org.id
      }

      result = %{
        code: "def handle(_params), do: %{version: 2}",
        summary: "Return version 2",
        usage: %{}
      }

      assert :ok = ChainRunner.handle_chain_success(state, result)

      proposal = Apis.get_edit_proposal_by_run(org.id, run.id)
      assert proposal.validation_metadata == %{"run_status" => "completed"}
    end

    test "marks run failed instead of broadcasting completion when proposal persistence fails",
         %{
           api: api,
           conversation: conversation,
           org: org,
           run: run,
           user: user
         } do
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{run.id}")

      state = %Session{
        run_id: run.id,
        api_id: api.id,
        conversation_id: conversation.id,
        run_type: "edit",
        trigger_message: "Return version 2",
        user_id: user.id,
        organization_id: org.id
      }

      result = %{
        files: [%{path: "/src/handler.ex", file_type: "source"}],
        summary: "Malformed proposal",
        usage: %{}
      }

      assert :ok = ChainRunner.handle_chain_success(state, result)

      updated_run = Conversations.get_run!(run.id)
      assert updated_run.status == "failed"
      assert updated_run.error_summary == "Failed to save edit proposal. Please try again."
      assert Apis.get_edit_proposal_by_run(org.id, run.id) == nil
      assert Apis.list_versions(api.id) == []
      assert Apis.get_file(api.id, "/src/handler.ex") == nil

      assert_receive {:agent_failed,
                      %{
                        error: "Failed to save edit proposal. Please try again.",
                        run_id: run_id
                      }}

      assert run_id == run.id
      refute_receive {:agent_completed, _}, 50
    end
  end
end
