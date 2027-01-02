defmodule Blackboex.LLM.SpendingTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  import Mox

  alias Blackboex.Flows
  alias Blackboex.LLM
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.LLM.Usage
  alias Blackboex.Projects

  setup [:create_user_and_org, :create_flow]

  setup %{project: project} do
    {:ok, project} = Projects.update_project(project, %{ai_limit_micros: "10"})
    %{project: project}
  end

  defp spend(ctx, micros, attrs \\ %{}) do
    %{organization_id: ctx.org.id, project_id: ctx.project.id, cost_micros: micros}
    |> Map.merge(attrs)
    |> llm_usage_fixture()
  end

  defp ask(ctx, attrs \\ []) do
    LLM.stream_text(
      "hello",
      [
        client: ClientMock,
        model: "m",
        provider: :anthropic,
        organization_id: ctx.org.id,
        project_id: ctx.project.id
      ] ++ attrs
    )
  end

  defp answers(cost) do
    stub(ClientMock, :stream_text, fn _prompt, _opts ->
      {:ok, %{content: "ok", usage: %{input_tokens: 1, output_tokens: 1, total_cost: cost}}}
    end)
  end

  defp last_month, do: DateTime.utc_now() |> DateTime.add(-32, :day)

  describe "the limit of a project" do
    test "the call that passes it ends, and the next one does not start", ctx do
      spend(ctx, 9_990_000)
      answers(0.5)

      assert {:ok, %{cost_micros: 500_000}} = ask(ctx)
      assert {:error, %SpendingLimitError{scope: :project} = error} = ask(ctx)

      assert Exception.message(error) ==
               "This project reached its limit of AI spending for the month ($10.00)."

      # Nothing went to the provider, so there is nothing new to pay
      assert Repo.aggregate(Usage, :count) == 2
    end

    test "counts only the calls of this month and of this project", ctx do
      spend(ctx, 50_000_000, %{inserted_at: last_month()})
      other = project_fixture(%{user: ctx.user, org: ctx.org})
      spend(ctx, 50_000_000, %{project_id: other.id})
      answers(0.0)

      assert {:ok, _result} = ask(ctx)
    end

    test "works again when somebody raises it, or removes it", ctx do
      spend(ctx, 12_000_000)
      answers(0.0)
      assert {:error, %SpendingLimitError{}} = ask(ctx)

      {:ok, project} = Projects.update_project(ctx.project, %{ai_limit_micros: "20"})
      assert {:ok, _result} = ask(ctx)

      {:ok, _project} = Projects.update_project(project, %{ai_limit_micros: ""})
      assert {:ok, _result} = ask(ctx)
    end

    test "stops every kind of call", ctx do
      spend(ctx, 10_000_000)

      options = [
        model: "m",
        provider: :anthropic,
        client: ClientMock,
        organization_id: ctx.org.id,
        project_id: ctx.project.id
      ]

      assert {:error, %SpendingLimitError{}} = LLM.stream_text("hello", options)
      assert {:error, %SpendingLimitError{}} = LLM.generate_object([], [], options)

      integration = llm_integration_fixture(%{project: ctx.project, provider: "openai"})

      assert {:error, %SpendingLimitError{}} =
               LLM.embed(["a"],
                 integration_id: integration.id,
                 model: "m",
                 project_id: ctx.project.id
               )
    end
  end

  describe "the limit of a flow" do
    test "stops only that flow", ctx do
      {:ok, _flow} = Flows.set_ai_limit(ctx.flow, "1")
      spend(ctx, 1_000_000, %{flow_id: ctx.flow.id})
      answers(0.0)

      assert {:error, %SpendingLimitError{scope: :flow, limit: 1_000_000}} =
               ask(ctx, flow_id: ctx.flow.id)

      assert {:ok, _result} = ask(ctx)
    end

    test "a wrong amount is not saved", ctx do
      assert {:error, changeset} = Flows.set_ai_limit(ctx.flow, "a lot")
      assert %{ai_limit_micros: ["must be an amount in dollars" <> _rest]} = errors_on(changeset)
    end
  end

  describe "spending_status/1 and spending_warnings/2" do
    test "warns from 80 percent on", ctx do
      assert %{level: :ok, percent: 0, spent: 0} = LLM.spending_status(ctx.project)
      assert LLM.spending_warnings(ctx.project) == []

      spend(ctx, 8_000_000, %{flow_id: ctx.flow.id})
      assert [%{scope: :project, level: :near, percent: 80}] = LLM.spending_warnings(ctx.project)

      {:ok, flow} = Flows.set_ai_limit(ctx.flow, "2")

      assert [%{scope: :project}, %{scope: :flow, level: :reached, percent: 400}] =
               LLM.spending_warnings(ctx.project, flow)
    end

    test "without a limit there is nothing to warn about", ctx do
      {:ok, project} = Projects.update_project(ctx.project, %{ai_limit_micros: ""})
      spend(ctx, 900_000_000)

      assert LLM.spending_status(project) == nil
      assert LLM.spending_warnings(project, ctx.flow) == []
    end
  end

  describe "spending_report/2" do
    setup ctx do
      %{chat: chat_fixture(%{flow: set_definition!(ctx.flow, linear_definition())})}
    end

    test "says where the money went, the most expensive first", ctx do
      quiet = flow_fixture(%{user: ctx.user, org: ctx.org, name: "Quiet"})
      {:ok, _flow} = Flows.set_ai_limit(quiet, "3")

      spend(ctx, 200_000, %{flow_id: ctx.flow.id, interface_id: ctx.chat.id, model: "big"})
      spend(ctx, 100_000, %{flow_id: ctx.flow.id, model: "small"})
      spend(ctx, 500_000, %{operation: "page_agent", model: "small"})
      spend(ctx, 0, %{operation: "page_agent", model: "local"})

      for error <- ["interrupted", "invalid_api_key"] do
        lost = %{operation: "page_agent", model: "local", input_tokens: 0, output_tokens: 0}
        spend(ctx, 0, Map.put(lost, :error, error))
      end

      report = LLM.spending_report([ctx.project.id], Date.utc_today())

      assert %{calls: 6, cost: 800_000, tokens: 600, unpriced: 1, cut: 1} = report.total
      assert [%{id: flow_id, cost: 300_000, calls: 2}, %{name: "Quiet", cost: 0}] = report.flows
      assert flow_id == ctx.flow.id
      assert %{status: %{limit: 3_000_000, level: :ok}} = List.last(report.flows)
      assert [%{kind: "chat", cost: 200_000}] = report.interfaces
      assert [%{key: "page_agent", cost: 500_000, calls: 4}] = report.operations
      assert Enum.map(report.models, & &1.key) == ["small", "big", "local"]
      assert [%{cost: 800_000, status: %{percent: 8}}] = report.projects
    end

    test "has every day of the month", ctx do
      spend(ctx, 70_000)
      today = Date.utc_today()
      report = LLM.spending_report([ctx.project.id], today)

      assert length(report.days) == Date.days_in_month(today)
      assert Enum.find(report.days, &(&1.day == today)).cost == 70_000
      assert report.days |> Enum.map(& &1.cost) |> Enum.sum() == 70_000
    end

    test "an old month has its numbers and no forecast", ctx do
      spend(ctx, 40_000, %{inserted_at: last_month()})
      report = LLM.spending_report([ctx.project.id], DateTime.to_date(last_month()))

      assert report.total.cost == 40_000
      assert report.forecast == nil
    end

    test "what a deleted flow spent stays in the project", ctx do
      spend(ctx, 60_000, %{flow_id: ctx.flow.id, operation: "flow_ai"})
      {:ok, _flow} = Flows.delete_flow(ctx.flow)
      report = LLM.spending_report([ctx.project.id], Date.utc_today())

      assert [%{key: "flow_ai", cost: 60_000}] = report.operations
      assert report.total.cost == 60_000
    end
  end
end
