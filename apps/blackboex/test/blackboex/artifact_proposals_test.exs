defmodule Blackboex.ArtifactProposalsTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.AgentConversations
  alias Blackboex.Apis
  alias Blackboex.Apis.Registry
  alias Blackboex.ArtifactProposals
  alias Blackboex.ArtifactProposals.ArtifactProposal
  alias Blackboex.Flows
  alias Blackboex.Pages
  alias Blackboex.Playgrounds
  alias Blackboex.Quality

  setup :create_user_and_org

  describe "create_proposal/2" do
    test "creates a pending polymorphic proposal without mutating the subject", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, content: "# Old"})
      run = run_fixture(:page, page, ctx.user)

      assert {:ok, %ArtifactProposal{} = proposal} =
               ArtifactProposals.create_proposal(page, %{
                 run_id: run.id,
                 created_by_id: ctx.user.id,
                 summary: "Rewrite page",
                 payload: %{"content" => "# New"}
               })

      assert proposal.subject_type == :page
      assert proposal.subject_id == page.id
      assert proposal.page_id == page.id
      assert proposal.organization_id == page.organization_id
      assert proposal.project_id == page.project_id
      assert proposal.status == "pending"
      assert proposal.payload == %{"content" => "# New"}

      assert Pages.get_page(page.project_id, page.id).content == "# Old"
      assert [^proposal] = ArtifactProposals.list_pending_proposals(page)
      assert ArtifactProposals.get_proposal(ctx.org.id, proposal.id).id == proposal.id
      assert ArtifactProposals.get_proposal_by_run(ctx.org.id, run.id).id == proposal.id
    end

    test "rejects a run from another subject", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      other_page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      run = run_fixture(:page, other_page, ctx.user)

      assert {:error, :run_scope_mismatch} =
               ArtifactProposals.create_proposal(page, %{
                 run_id: run.id,
                 created_by_id: ctx.user.id,
                 summary: "Wrong run",
                 payload: %{"content" => "new"}
               })
    end

    test "accepts decoded string-keyed API payloads", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      run = run_fixture(:api, api, ctx.user)

      assert {:ok, %ArtifactProposal{} = proposal} =
               ArtifactProposals.create_proposal(api, %{
                 "run_id" => run.id,
                 "created_by_id" => ctx.user.id,
                 "summary" => "String keyed",
                 "payload" => %{
                   "files" => [
                     %{
                       "path" => "/src/handler.ex",
                       "content" => "def handle(_), do: %{string_keys: true}",
                       "file_type" => "source"
                     }
                   ]
                 }
               })

      assert proposal.run_id == run.id
      assert proposal.created_by_id == ctx.user.id
      assert [%{"path" => "/src/handler.ex"}] = proposal.payload["files"]
    end
  end

  describe "update_proposal_payload/4" do
    test "updates the pending draft payload before acceptance", ctx do
      playground =
        playground_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, code: "old()"})

      proposal = proposal_fixture(:playground, playground, ctx.user, %{"code" => "draft()"})

      assert {:ok, updated} =
               ArtifactProposals.update_proposal_payload(
                 ctx.org.id,
                 proposal.id,
                 %{"code" => "edited()"},
                 %{user_id: ctx.user.id}
               )

      assert updated.payload == %{"code" => "edited()"}
      assert Playgrounds.get_playground(ctx.project.id, playground.id).code == "old()"
    end

    test "does not update terminal proposals", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, content: "old"})
      proposal = proposal_fixture(:page, page, ctx.user, %{"content" => "new"})

      assert {:ok, _} =
               ArtifactProposals.reject_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert {:error, {:terminal_state, "rejected"}} =
               ArtifactProposals.update_proposal_payload(
                 ctx.org.id,
                 proposal.id,
                 %{"content" => "edited"},
                 %{user_id: ctx.user.id}
               )
    end
  end

  describe "accept_proposal/3" do
    test "applies API file proposals and creates a chat_edit version", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      assert {:ok, _files} =
               Apis.upsert_files(api, [
                 %{
                   path: "/src/handler.ex",
                   content: "def handle(_), do: %{old: true}",
                   file_type: "source"
                 }
               ])

      proposal =
        proposal_fixture(:api, api, ctx.user, %{
          "files" => [
            %{
              "path" => "/src/handler.ex",
              "content" => "def handle(_), do: %{new: true}",
              "file_type" => "source"
            }
          ],
          "api_attrs" => %{"documentation_md" => "# Docs", "method" => "GET"}
        })

      assert {:ok, %{proposal: accepted, version: version, files: files}} =
               ArtifactProposals.accept_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert accepted.status == "accepted"
      assert version.source == "chat_edit"
      assert Enum.map(files, & &1.path) == ["/src/handler.ex"]

      assert [%{content: "def handle(_), do: %{new: true}"}] =
               Apis.get_source_for_compilation(api.id)

      api = Apis.get_api(ctx.org.id, api.id)
      assert api.documentation_md == "# Docs"
      assert api.method == "POST"

      assert [
               %{
                 event_type: :status_change,
                 content: "proposal_accepted",
                 metadata: %{
                   "proposal_id" => proposal_id,
                   "version_id" => version_id,
                   "status" => "accepted",
                   "subject_type" => "api",
                   "subject_id" => subject_id,
                   "project_id" => project_id,
                   "organization_id" => organization_id,
                   "user_id" => user_id
                 }
               }
             ] = AgentConversations.list_events(proposal.run_id)

      assert proposal_id == proposal.id
      assert version_id == version.id
      assert subject_id == api.id
      assert project_id == api.project_id
      assert organization_id == ctx.org.id
      assert user_id == ctx.user.id
    end

    test "the version of an API keeps what was asked, whole", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      file = %{
        "path" => "/src/handler.ex",
        "content" => "def handle(_), do: %{}",
        "file_type" => "source"
      }

      request = String.duplicate("Round the price. ", 100)

      run =
        agent_run_fixture(%{
          subject_type: :api,
          api: api,
          user: ctx.user,
          run_type: :edit,
          trigger_message: request
        })

      {:ok, %{id: id}} =
        ArtifactProposals.create_proposal(api, %{
          run_id: run.id,
          created_by_id: ctx.user.id,
          summary: String.duplicate("Done. ", 200),
          payload: %{"files" => [file]}
        })

      assert {:ok, %{version: version}} =
               ArtifactProposals.accept_proposal(ctx.org.id, id, %{user_id: ctx.user.id})

      assert version.prompt == request
    end

    test "accepting a draft API proposal compiles and registers the runtime", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, status: "draft"})

      on_exit(fn -> Registry.unregister(api.id) end)

      proposal =
        proposal_fixture(:api, api, ctx.user, %{
          "files" => [
            %{
              "path" => "/src/handler.ex",
              "file_type" => "source",
              "content" => """
              def handle(%{"n" => n}) when is_integer(n) and n >= 0 do
                %{factorial: factorial(n)}
              end

              def handle(_params), do: %{error: "invalid input"}

              defp factorial(0), do: 1
              defp factorial(n), do: n * factorial(n - 1)
              """
            }
          ],
          "api_attrs" => %{"documentation_md" => "# Factorial"}
        })

      assert {:ok, %{api: accepted_api}} =
               ArtifactProposals.accept_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert accepted_api.status == "compiled"
      assert accepted_api.documentation_md == "# Factorial"

      assert {:ok, module, _metadata} = Registry.lookup(api.id)

      conn =
        Plug.Test.conn(:post, "/", Jason.encode!(%{"n" => 5}))
        |> Plug.Conn.put_req_header("content-type", "application/json")

      result = module.call(conn, module.init([]))

      assert result.status == 200
      assert Jason.decode!(result.resp_body) == %{"factorial" => 120}
    end

    test "applies page content only when accepted", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, content: "old"})
      proposal = proposal_fixture(:page, page, ctx.user, %{"content" => "new"})

      assert {:ok, %{proposal: accepted, page: updated}} =
               ArtifactProposals.accept_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert accepted.status == "accepted"
      assert updated.content == "new"
      assert Pages.get_page(ctx.project.id, page.id).content == "new"
    end

    test "applies playground code and creates an AI snapshot when accepted", ctx do
      playground =
        playground_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project, code: "old"})

      proposal = proposal_fixture(:playground, playground, ctx.user, %{"code" => "new"})

      assert {:ok, %{proposal: accepted, playground: updated, snapshot: snapshot}} =
               ArtifactProposals.accept_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert accepted.status == "accepted"
      assert updated.code == "new"
      assert snapshot.status == "ai_snapshot"
      assert snapshot.code_snapshot == "old"
    end

    test "applies flow definition only when accepted", ctx do
      old_definition = %{"version" => "1.0", "nodes" => [], "edges" => []}

      new_definition = %{
        "version" => "1.0",
        "nodes" => [
          %{
            "id" => "n1",
            "type" => "start",
            "position" => %{"x" => 50, "y" => 50},
            "data" => %{"payload_schema" => []}
          }
        ],
        "edges" => []
      }

      flow =
        flow_fixture(%{
          user: ctx.user,
          org: ctx.org,
          project: ctx.project,
          definition: old_definition
        })

      proposal = proposal_fixture(:flow, flow, ctx.user, %{"definition" => new_definition})

      assert {:ok, %{proposal: accepted, flow: updated}} =
               ArtifactProposals.accept_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert accepted.status == "accepted"
      assert updated.definition == new_definition
      assert Flows.get_flow(ctx.org.id, flow.id).definition == new_definition
    end

    test "the examples of a flow stay as tests of its quality, only when accepted", ctx do
      attrs = %{user: ctx.user, org: ctx.org, project: ctx.project}
      [flow, other] = [flow_fixture(attrs), flow_fixture(attrs)]

      payload = %{
        "definition" => linear_definition(),
        "examples" => [
          %{
            "name" => "two",
            "input" => %{"n" => 2},
            "answers" => %{},
            "checks" => [%{"kind" => "equals", "field" => "total", "value" => "4"}]
          }
        ]
      }

      refused = proposal_fixture(:flow, other, ctx.user, payload)
      {:ok, _} = ArtifactProposals.reject_proposal(ctx.org.id, refused.id)
      assert Quality.list_cases(other) == []

      accepted = proposal_fixture(:flow, flow, ctx.user, payload)
      assert {:ok, %{tests: 1}} = ArtifactProposals.accept_proposal(ctx.org.id, accepted.id)
      assert [%{name: "two", created_by_id: user_id}] = Quality.list_cases(flow)
      assert user_id == ctx.user.id
    end

    test "refuses cross-org acceptance", ctx do
      page = page_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      proposal = proposal_fixture(:page, page, ctx.user, %{"content" => "new"})
      other_org = org_fixture(%{user: ctx.user})

      assert {:error, :forbidden} =
               ArtifactProposals.accept_proposal(other_org.id, proposal.id, %{
                 user_id: ctx.user.id
               })
    end

    test "refuses terminal proposals", ctx do
      api = api_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})

      proposal =
        proposal_fixture(:api, api, ctx.user, api_payload("def handle(_), do: %{ok: true}"))

      assert {:ok, %{proposal: accepted}} =
               ArtifactProposals.accept_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert {:error, {:terminal_state, "accepted"}} =
               ArtifactProposals.accept_proposal(ctx.org.id, accepted.id, %{user_id: ctx.user.id})

      assert {:error, {:terminal_state, "accepted"}} =
               ArtifactProposals.reject_proposal(ctx.org.id, accepted.id, %{user_id: ctx.user.id})
    end
  end

  describe "reject_proposal/3" do
    test "marks the proposal rejected and leaves the subject unchanged", ctx do
      flow = flow_fixture(%{user: ctx.user, org: ctx.org, project: ctx.project})
      original = flow.definition
      proposal = proposal_fixture(:flow, flow, ctx.user, %{"definition" => %{"nodes" => []}})

      assert {:ok, rejected} =
               ArtifactProposals.reject_proposal(ctx.org.id, proposal.id, %{user_id: ctx.user.id})

      assert rejected.status == "rejected"
      assert Flows.get_flow(ctx.org.id, flow.id).definition == original

      assert [
               %{
                 event_type: :status_change,
                 content: "proposal_rejected",
                 metadata: %{
                   "proposal_id" => proposal_id,
                   "status" => "rejected",
                   "subject_type" => "flow",
                   "subject_id" => subject_id,
                   "project_id" => project_id,
                   "organization_id" => organization_id,
                   "user_id" => user_id
                 }
               }
             ] = AgentConversations.list_events(proposal.run_id)

      assert proposal_id == proposal.id
      assert subject_id == flow.id
      assert project_id == flow.project_id
      assert organization_id == ctx.org.id
      assert user_id == ctx.user.id
    end
  end

  defp api_payload(content) do
    %{
      "files" => [
        %{
          "path" => "/src/handler.ex",
          "content" => content,
          "file_type" => "source"
        }
      ]
    }
  end

  defp proposal_fixture(type, subject, user, payload) do
    run = run_fixture(type, subject, user)

    {:ok, proposal} =
      ArtifactProposals.create_proposal(subject, %{
        run_id: run.id,
        created_by_id: user.id,
        summary: "Generated #{type} proposal",
        payload: payload
      })

    proposal
  end

  defp run_fixture(:api, api, user) do
    conversation = agent_conversation_fixture(%{subject_type: :api, api: api})
    agent_run_fixture(%{conversation: conversation, user: user, run_type: :edit})
  end

  defp run_fixture(:flow, flow, user) do
    conversation = agent_conversation_fixture(%{subject_type: :flow, flow: flow})
    agent_run_fixture(%{conversation: conversation, user: user, run_type: :edit})
  end

  defp run_fixture(:page, page, user) do
    conversation = agent_conversation_fixture(%{subject_type: :page, page: page})
    agent_run_fixture(%{conversation: conversation, user: user, run_type: :edit})
  end

  defp run_fixture(:playground, playground, user) do
    conversation =
      agent_conversation_fixture(%{subject_type: :playground, playground: playground})

    agent_run_fixture(%{conversation: conversation, user: user, run_type: :edit})
  end
end
