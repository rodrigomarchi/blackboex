defmodule Blackboex.Apis.ApiEditProposalTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.AgentConversations
  alias Blackboex.Apis
  alias Blackboex.Apis.ApiEditProposal

  setup do
    {user, org} = user_and_org_fixture()
    project = Blackboex.Projects.get_default_project(org.id)
    api = api_fixture(%{user: user, org: org, project: project})

    conversation =
      agent_conversation_fixture(%{
        subject_type: :api,
        api: api,
        organization_id: org.id,
        project_id: project.id
      })

    run =
      agent_run_fixture(%{
        conversation: conversation,
        subject_type: :api,
        subject_id: api.id,
        user_id: user.id,
        organization_id: org.id,
        project_id: project.id,
        run_type: :edit,
        trigger_message: "Change the response"
      })

    %{api: api, conversation: conversation, org: org, project: project, run: run, user: user}
  end

  describe "edit proposals" do
    test "accepting a pending proposal updates files and creates one chat_edit version", %{
      api: api,
      org: org,
      run: run,
      user: user
    } do
      api_file_fixture(%{
        api: api,
        path: "/src/handler.ex",
        content: "def handle(_), do: %{version: 1}",
        file_type: "source",
        created_by_id: user.id
      })

      assert {:ok, %ApiEditProposal{status: "pending"} = proposal} =
               Apis.create_edit_proposal(api, %{
                 run_id: run.id,
                 created_by_id: user.id,
                 summary: "Return version 2",
                 files: [
                   %{
                     path: "/src/handler.ex",
                     content: "def handle(_), do: %{version: 2}",
                     file_type: "source"
                   }
                 ],
                 validation_metadata: %{"compilation" => "pass"}
               })

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 1}"

      assert {:ok, %{proposal: accepted, version: version, files: files}} =
               Apis.accept_edit_proposal(org.id, proposal.id, %{user_id: user.id})

      assert accepted.status == "accepted"
      assert version.source == "chat_edit"
      assert version.created_by_id == user.id
      assert Enum.map(files, & &1.path) == ["/src/handler.ex"]

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 2}"

      assert [%{source: "chat_edit"}] = Apis.list_versions(api.id)

      proposal_id = proposal.id
      version_id = version.id
      api_id = api.id
      project_id = api.project_id
      organization_id = org.id
      user_id = user.id

      assert [
               %{
                 event_type: :status_change,
                 content: "proposal_accepted",
                 metadata: %{
                   "proposal_id" => ^proposal_id,
                   "version_id" => ^version_id,
                   "status" => "accepted",
                   "api_id" => ^api_id,
                   "project_id" => ^project_id,
                   "organization_id" => ^organization_id,
                   "user_id" => ^user_id
                 }
               }
             ] = AgentConversations.list_events(run.id)
    end

    test "rejecting a pending proposal leaves files and versions unchanged", %{
      api: api,
      org: org,
      run: run,
      user: user
    } do
      api_file_fixture(%{
        api: api,
        path: "/src/handler.ex",
        content: "def handle(_), do: %{version: 1}",
        file_type: "source",
        created_by_id: user.id
      })

      assert {:ok, proposal} =
               Apis.create_edit_proposal(api, %{
                 run_id: run.id,
                 created_by_id: user.id,
                 summary: "Return version 2",
                 files: [
                   %{
                     path: "/src/handler.ex",
                     content: "def handle(_), do: %{version: 2}",
                     file_type: "source"
                   }
                 ]
               })

      assert {:ok, rejected} =
               Apis.reject_edit_proposal(org.id, proposal.id, %{user_id: user.id})

      assert rejected.status == "rejected"

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 1}"

      assert Apis.list_versions(api.id) == []

      proposal_id = proposal.id
      api_id = api.id
      project_id = api.project_id
      organization_id = org.id
      user_id = user.id

      assert [
               %{
                 event_type: :status_change,
                 content: "proposal_rejected",
                 metadata: %{
                   "proposal_id" => ^proposal_id,
                   "status" => "rejected",
                   "api_id" => ^api_id,
                   "project_id" => ^project_id,
                   "organization_id" => ^organization_id,
                   "user_id" => ^user_id
                 }
               }
             ] = AgentConversations.list_events(run.id)
    end

    test "accepting or rejecting a proposal from another organization is forbidden", %{
      api: api,
      run: run,
      user: user
    } do
      {_other_user, other_org} = user_and_org_fixture()

      assert {:ok, proposal} =
               Apis.create_edit_proposal(api, %{
                 run_id: run.id,
                 created_by_id: user.id,
                 summary: "Cross-org attempt",
                 files: [
                   %{
                     path: "/src/handler.ex",
                     content: "def handle(_), do: %{forbidden: true}",
                     file_type: "source"
                   }
                 ]
               })

      assert {:error, :forbidden} = Apis.accept_edit_proposal(other_org.id, proposal.id)
      assert {:error, :forbidden} = Apis.reject_edit_proposal(other_org.id, proposal.id)
    end

    test "accepting or rejecting a terminal proposal returns a terminal-state error", %{
      api: api,
      org: org,
      run: run,
      user: user
    } do
      assert {:ok, proposal} =
               Apis.create_edit_proposal(api, %{
                 run_id: run.id,
                 created_by_id: user.id,
                 summary: "Already terminal",
                 files: [
                   %{
                     path: "/src/handler.ex",
                     content: "def handle(_), do: %{terminal: true}",
                     file_type: "source"
                   }
                 ]
               })

      assert {:ok, %{proposal: accepted}} =
               Apis.accept_edit_proposal(org.id, proposal.id, %{user_id: user.id})

      assert {:error, {:terminal_state, "accepted"}} =
               Apis.accept_edit_proposal(org.id, accepted.id, %{user_id: user.id})

      assert {:error, {:terminal_state, "accepted"}} =
               Apis.reject_edit_proposal(org.id, accepted.id, %{user_id: user.id})
    end

    test "creating a proposal rejects a run from another API", %{
      api: api,
      org: org,
      project: project,
      user: user
    } do
      other_api = api_fixture(%{user: user, org: org, project: project})

      other_conversation =
        agent_conversation_fixture(%{
          subject_type: :api,
          api: other_api,
          organization_id: org.id,
          project_id: project.id
        })

      other_run =
        agent_run_fixture(%{
          conversation: other_conversation,
          subject_type: :api,
          subject_id: other_api.id,
          user_id: user.id,
          organization_id: org.id,
          project_id: project.id,
          run_type: :edit
        })

      assert {:error, :run_scope_mismatch} =
               Apis.create_edit_proposal(api, %{
                 run_id: other_run.id,
                 created_by_id: user.id,
                 summary: "Wrong run",
                 files: [
                   %{
                     path: "/src/handler.ex",
                     content: "def handle(_), do: %{wrong: true}",
                     file_type: "source"
                   }
                 ]
               })
    end

    test "accepting a proposal only applies safe API metadata attributes", %{
      api: api,
      org: org,
      run: run,
      user: user
    } do
      assert {:ok, proposal} =
               Apis.create_edit_proposal(api, %{
                 run_id: run.id,
                 created_by_id: user.id,
                 summary: "Update docs",
                 api_attrs: %{
                   "documentation_md" => "## Updated docs",
                   "status" => "published",
                   "visibility" => "public",
                   "requires_auth" => true
                 },
                 files: [
                   %{
                     path: "/src/handler.ex",
                     content: "def handle(_), do: %{safe: true}",
                     file_type: "source"
                   }
                 ]
               })

      assert {:ok, %{proposal: %{status: "accepted"}}} =
               Apis.accept_edit_proposal(org.id, proposal.id, %{user_id: user.id})

      updated_api = Apis.get_api(org.id, api.id)
      assert updated_api.documentation_md == "## Updated docs"
      assert updated_api.status == "draft"
      assert updated_api.visibility == "private"
      assert updated_api.requires_auth == false
    end

    test "creating a proposal accepts string-keyed attrs from decoded payloads", %{
      api: api,
      run: run,
      user: user
    } do
      assert {:ok, %ApiEditProposal{} = proposal} =
               Apis.create_edit_proposal(api, %{
                 "run_id" => run.id,
                 "created_by_id" => user.id,
                 "summary" => "String keyed",
                 "files" => [
                   %{
                     "path" => "/src/handler.ex",
                     "content" => "def handle(_), do: %{string_keys: true}",
                     "file_type" => "source"
                   }
                 ]
               })

      assert proposal.run_id == run.id
      assert proposal.created_by_id == user.id
      assert [%{"path" => "/src/handler.ex"}] = proposal.files
    end
  end
end
