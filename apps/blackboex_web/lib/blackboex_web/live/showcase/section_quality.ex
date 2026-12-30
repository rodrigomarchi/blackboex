defmodule BlackboexWeb.Showcase.Sections.Quality do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.Quality
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.quality_score run={run} runs={runs} changes={Quality.changes(run, before)} path={path} />
  """

  @code_1 ~S"""
  <.quality_status status={:passed} />
  <.quality_change change={:worse} />
  <.check_icons kinds={["has", "ran", "ai"]} />
  """

  @code_2 ~S"""
  <.check_list checks={result.checks} names={%{"n2" => "Refund"}} />
  """

  @code_3 ~S"""
  <.check_fields index={0} check={check} steps={[{"Refund", "n2"}]} />
  <.add_check />
  """

  @checks [
    %{kind: "has", field: "reply", value: "sorry", passed: true, reason: nil},
    %{kind: "at_most", field: "discount", value: "10", passed: false, reason: "It is 25"},
    %{kind: "ran", field: nil, value: "n2", passed: true, reason: nil},
    %{
      kind: "ai",
      field: nil,
      value: "It does not promise a date",
      passed: false,
      reason: "It says that the order arrives on Friday"
    }
  ]

  @fields [
    %{"kind" => "has", "field" => "reply", "value" => "sorry"},
    %{"kind" => "ran", "field" => "", "value" => "n2"},
    %{"kind" => "ai", "field" => "", "value" => "It does not promise a date"}
  ]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    runs =
      for {passed, index} <- Enum.with_index([6, 7, 5, 4, 4, 2]) do
        %{
          id: "run-#{index}",
          version: 12 - index,
          passed: passed,
          total: 8,
          status: :completed,
          cost_micros: 4_200,
          inserted_at: ~U[2026-05-04 09:30:00Z]
        }
      end

    results = List.duplicate(%{status: :passed}, 6) ++ [%{status: :failed}, %{status: :error}]

    assigns =
      assign(assigns,
        code_0: @code_0,
        code_1: @code_1,
        code_2: @code_2,
        code_3: @code_3,
        runs: runs,
        run: Map.put(hd(runs), :results, results),
        checks: @checks,
        fields: Enum.with_index(@fields)
      )

    ~H"""
    <.section_header
      title="Quality"
      description="How good the answers of a flow are: the score, what changed, and what each check found."
      module="BlackboexWeb.Components.FlowEditor.Quality"
    />
    <div class="space-y-10">
      <.showcase_block title="Score of a run, and the runs before" code={@code_0}>
        <.quality_score run={@run} runs={@runs} changes={%{"a" => :better, "b" => :worse}} path="#" />
      </.showcase_block>
      <.showcase_block title="How a case went" code={@code_1}>
        <div class="flex flex-wrap items-center gap-4">
          <.quality_status :for={status <- ~w(passed failed error waiting nothing)a} status={status} />
          <.quality_change :for={change <- ~w(better worse new)a} change={change} />
          <.check_icons kinds={~w(has has_not equals at_least at_most ran not_ran ai)} />
        </div>
      </.showcase_block>
      <.showcase_block title="What each check found" code={@code_2}>
        <.check_list checks={@checks} names={%{"n2" => "Refund"}} />
      </.showcase_block>
      <.showcase_block title="Write the checks" code={@code_3}>
        <form phx-change="noop" id="showcase-checks" class="space-y-3">
          <.panel variant="divided" padding="none">
            <.check_fields
              :for={{check, index} <- @fields}
              index={index}
              check={check}
              steps={[{"Refund", "n2"}]}
              error={index == 2 && "Write a value."}
            />
          </.panel>
          <.add_check />
        </form>
      </.showcase_block>
    </div>
    """
  end
end
