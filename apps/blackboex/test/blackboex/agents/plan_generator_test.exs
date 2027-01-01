defmodule Blackboex.Agents.PlanGeneratorTest do
  @moduledoc """
  Unit + per-family coverage of the shared single-artifact plan generator and
  each leaf adapter's `plan_pipeline/3` delegation. The `:agent_plan_client`
  seam stubs the LLM so no network is touched.
  """
  use Blackboex.DataCase, async: false

  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Adapters
  alias Blackboex.Agents.PlanGenerator

  setup do
    on_exit(fn -> Application.delete_env(:blackboex, :agent_plan_client) end)
    :ok
  end

  defp stub_plan(result) do
    Application.put_env(:blackboex, :agent_plan_client, fn _run, _messages -> result end)
  end

  describe "generate/3" do
    test "builds a plan_result with title, rendered markdown, and normalized steps" do
      stub_plan(
        {:ok,
         %{
           title: "Add input validation",
           steps: [
             %{title: " Validate body ", details: ["rejects blanks", "trims"]},
             %{"title" => "Return 422", "details" => ["error body shape"]}
           ],
           assumptions: ["Spaces do not count"]
         }}
      )

      run = %AgentRun{trigger_message: "validate the input"}

      assert {:ok, result} =
               PlanGenerator.generate(run, %{
                 subject_label: "api",
                 user_request: "validate the input"
               })

      assert result.title == "Add input validation"
      assert [%{title: "Validate body"}, %{title: "Return 422"}] = result.steps
      assert result.summary == "Planned 2 steps"

      assert result.markdown == """
             1. **Validate body**
                - rejects blanks
                - trims

             2. **Return 422**
                - error body shape

             Your request did not say this:

             - Spaces do not count
             """
    end

    test "drops steps with blank titles" do
      stub_plan({:ok, %{title: "T", steps: [%{title: ""}, %{title: "Real step"}]}})

      assert {:ok, %{steps: [%{title: "Real step"}], summary: "Planned 1 step"}} =
               PlanGenerator.generate(%AgentRun{trigger_message: "x"}, %{
                 subject_label: "page",
                 user_request: "x"
               })
    end

    test "an emission missing :steps is an error" do
      stub_plan({:ok, %{title: "no steps here"}})

      assert {:error, "The AI did not write a plan" <> _} =
               PlanGenerator.generate(%AgentRun{trigger_message: "x"}, %{
                 subject_label: "flow",
                 user_request: "x"
               })
    end

    test "passes backend errors through" do
      stub_plan({:error, :boom})

      assert {:error, :boom} =
               PlanGenerator.generate(%AgentRun{trigger_message: "x"}, %{
                 subject_label: "api",
                 user_request: "x"
               })
    end
  end

  describe "what the planner knows" do
    setup [:create_user_and_org, :create_project]

    test "the tables of the project, for a flow and for an API", ctx do
      table_fixture(%{project: ctx.project, name: "Orders"})
      test_pid = self()

      Application.put_env(:blackboex, :agent_plan_client, fn _run, messages ->
        send(
          test_pid,
          {:messages, text_of(messages)}
        )

        {:ok, %{title: "T", steps: [%{title: "S"}]}}
      end)

      base = %{user: ctx.user, org: ctx.org, project: ctx.project}

      for {adapter, subject} <- [
            {Adapters.Api, api_fixture(base)},
            {Adapters.Flow, flow_fixture(base)}
          ] do
        run = %AgentRun{
          organization_id: subject.organization_id,
          project_id: subject.project_id,
          subject_id: subject.id,
          subject_type: adapter.subject_type(),
          trigger_message: "save the order",
          input: %{"code_before" => ""}
        }

        assert {:ok, _plan} = adapter.plan_pipeline(run, fn _token -> :ok end, [])
        assert_received {:messages, text}
        assert text =~ "Orders"
      end
    end

    defp text_of(context),
      do: for(message <- context.messages, part <- message.content, into: "", do: part.text)
  end

  describe "every leaf adapter's plan_pipeline/3 delegates to the generator" do
    setup [:create_user_and_org, :create_project]

    test "produces a plan_result for api/flow/page/playground", ctx do
      stub_plan({:ok, %{title: "Adapter plan", steps: [%{title: "do it", details: ["ok"]}]}})

      base = %{user: ctx.user, org: ctx.org, project: ctx.project}

      subjects = [
        {Adapters.Api, api_fixture(base)},
        {Adapters.Flow, flow_fixture(base)},
        {Adapters.Page, page_fixture(base)},
        {Adapters.Playground, playground_fixture(base)}
      ]

      for {adapter, subject} <- subjects do
        assert adapter.supports_planning?()

        run = %AgentRun{
          organization_id: subject.organization_id,
          project_id: subject.project_id,
          subject_id: subject.id,
          subject_type: adapter.subject_type(),
          trigger_message: "make it better",
          input: %{"code_before" => ""}
        }

        assert {:ok, %{title: "Adapter plan", markdown: md, steps: [%{title: "do it"}]}} =
                 adapter.plan_pipeline(run, fn _token -> :ok end, [])

        assert md =~ "**do it**"
      end
    end
  end
end
