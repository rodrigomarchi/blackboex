defmodule Blackboex.FlowAgent.FixTest do
  @moduledoc "Fix with AI: what the model reads, the proposal, its test and what a person sees."
  use Blackboex.DataCase, async: true

  @moduletag :integration
  @moduletag :capture_log

  import Mox

  alias Blackboex.Agents.Adapters.Flow, as: FlowAdapter
  alias Blackboex.ArtifactProposals
  alias Blackboex.FlowAgent
  alias Blackboex.FlowAgent.Fix
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowHttpStub
  alias Blackboex.Flows

  setup [:create_user_and_org, :create_flow]

  defp steps(code, last \\ []) do
    linear_definition(
      [
        {"elixir_code", %{"name" => "Load", "code" => ~s|%{"total" => 5}|}},
        {"elixir_code", %{"name" => "Double", "code" => code}}
      ] ++ last
    )
  end

  defp failed(flow, last \\ []) do
    definition = steps(~s|input["totl"] * 2|, last)
    ended_execution_fixture(%{flow: flow, definition: definition, input: %{"order" => 77}})
  end

  defp scope(user, org), do: %{user: user, organization: org}

  test "the run knows which execution it fixes", %{flow: flow, user: user, org: org} do
    failed = failed(flow)
    assert {:ok, %Oban.Job{args: args}} = FlowAgent.fix(failed, scope(user, org))
    assert args["input"] == %{"failed_execution_id" => failed.id}
    assert args["trigger_message"] =~ ~s|Fix the error in "Double": |

    done = ended_execution_fixture(%{flow: flow, definition: steps("1")})
    assert {:error, :not_failed} = FlowAgent.fix(done, scope(user, org))
  end

  test "a person of another organization cannot ask", %{flow: flow} do
    {other, other_org} = user_and_org_fixture()
    assert {:error, :unauthorized} = FlowAgent.fix(failed(flow), scope(other, other_org))
  end

  test "the model reads the error, the input and what each step returned", %{flow: flow} do
    prompt = flow |> failed() |> Fix.prompt()
    assert prompt =~ ~s|Input of the flow: {"order":77}|
    assert prompt =~ ~s|n2 "Load" (elixir_code): completed, output: {"total":5}|
    assert prompt =~ ~s|n3 "Double" (elixir_code): failed, error: |
  end

  test "a big result does not fill the prompt", %{flow: flow} do
    definition =
      linear_definition([
        {"elixir_code", %{"code" => ~s|String.duplicate("x", 50_000)|}},
        {"elixir_code", %{"code" => ~s|raise "no"|}}
      ])

    prompt = %{flow: flow, definition: definition} |> ended_execution_fixture() |> Fix.prompt()
    assert prompt =~ "… (cut)"
    assert String.length(prompt) < 10_000
  end

  test "the agent proposes a change, already tested, and the flow stays as it is", ctx do
    failed = failed(ctx.flow)
    fixed = steps(~s|input["total"] * 2|)
    test_pid = self()

    stub(Blackboex.LLM.ClientMock, :stream_text, fn prompt, _opts ->
      send(test_pid, {:prompt, prompt})

      {:ok,
       stream_response_fixture("~~~json\n#{Jason.encode!(fixed)}\n~~~\nSummary: Fix the name.", %{
         input_tokens: 1,
         output_tokens: 1
       })}
    end)

    run =
      agent_run_fixture(%{
        subject_type: :flow,
        flow: ctx.flow,
        user: ctx.user,
        run_type: :edit,
        trigger_message: Fix.message(failed),
        input: %{"failed_execution_id" => failed.id}
      })

    assert {:ok, %{kind: :edit} = result} =
             FlowAdapter.run_pipeline(run, fn _token -> :ok end, request: run.trigger_message)

    assert_received {:prompt, prompt}

    assert inspect(prompt, limit: :infinity, printable_limit: :infinity) =~
             "This is what happened"

    assert {:ok, %{proposal_id: id}} = FlowAdapter.apply_result(run, result)
    proposal = ArtifactProposals.get_proposal(ctx.org.id, id)

    assert %{verdict: :works, test: %{output: 10}, failed: %{id: failed_id}} =
             Fix.review(proposal)

    assert failed_id == failed.id
    refute Flows.get_flow(ctx.org.id, ctx.flow.id).definition == fixed

    {:ok, _} = ArtifactProposals.accept_proposal(ctx.org.id, id, %{user_id: ctx.user.id})
    assert [%{origin: "ai", summary: "Fix the error in" <> _} | _] = Flows.list_versions(ctx.flow)
  end

  describe "review/1" do
    defp proposal(failed, definition, user),
      do: fix_proposal_fixture(%{failed: failed, definition: definition, user: user})

    test "a fix that still fails", %{flow: flow, user: user} do
      failed = failed(flow)
      definition = steps(~s|raise "still"|)
      {:ok, _test} = Fix.test(failed, definition)

      assert %{verdict: :fails, test: %{error: error}} =
               Fix.review(proposal(failed, definition, user))

      assert error =~ "still"
    end

    test "an edit of the proposal makes it untested", %{flow: flow, user: user, org: org} do
      failed = failed(flow)
      definition = steps("1")
      {:ok, _test} = Fix.test(failed, definition)
      proposal = proposal(failed, definition, user)
      assert %{verdict: :works} = Fix.review(proposal)

      {:ok, edited} =
        ArtifactProposals.update_proposal_payload(org.id, proposal.id, %{
          "definition" => steps("2")
        })

      assert %{verdict: :not_tested, test: nil} = Fix.review(edited)
    end

    test "says where the test stopped and that the failed step now works", ctx do
      Req.Test.stub(FlowHttpStub, &Plug.Conn.send_resp(&1, 200, "ok"))
      call = [{"http_request", %{"method" => "POST", "url" => "http://api.test/mail"}}]
      failed = failed(ctx.flow, call)
      definition = steps("1", call)
      {:ok, test} = Fix.test(failed, definition)
      proposal = proposal(failed, definition, ctx.user)

      assert %{verdict: {:stopped, %{node_id: "n4", allowable?: true, fixed?: true}}} =
               Fix.review(proposal)

      assert {:ok, _} = FlowExecutor.allow_call(test, "n4")
      assert %{verdict: :works} = Fix.review(proposal)
    end

    test "nobody can allow a step that asks a person", %{flow: flow, user: user} do
      ask = [{"approval", %{"title" => "Ok?"}}]
      failed = failed(flow, ask)
      definition = steps("1", ask)
      {:ok, _test} = Fix.test(failed, definition)

      assert %{verdict: {:stopped, %{allowable?: false}}} =
               Fix.review(proposal(failed, definition, user))
    end

    test "a proposal that fixes no execution has no test", %{flow: flow, user: user} do
      run = agent_run_fixture(%{subject_type: :flow, flow: flow, user: user, run_type: :edit})

      {:ok, %{proposal_id: id}} =
        ArtifactProposals.propose_for_run(flow, run, %{"definition" => steps("1")})

      assert Fix.review(ArtifactProposals.get_proposal(flow.organization_id, id)) == nil
    end
  end
end
