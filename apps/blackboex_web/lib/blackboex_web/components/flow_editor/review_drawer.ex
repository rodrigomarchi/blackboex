defmodule BlackboexWeb.Components.FlowEditor.ReviewDrawer do
  @moduledoc """
  What a person needs to decide about a change that the AI proposes: what the AI did and decided, what
  changes and, when it fixes an execution that failed, how the test with that same input went.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.FlowChanges
  import BlackboexWeb.Components.FlowEditor.Quality, only: [check_list: 1]
  import BlackboexWeb.Components.FlowEditor.StepList
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.Markdown
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.UI.Disclosure
  import BlackboexWeb.Components.UI.SectionHeading

  attr :review, :map, required: true, doc: "from `FlowLive.Debug`, or `nil`"
  attr :running, :boolean, required: true
  attr :expanded, :boolean, default: false

  @spec review_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def review_drawer(%{review: nil} = assigns), do: ~H""

  def review_drawer(assigns) do
    ~H"""
    <.drawer
      title={if @review.fix, do: "Fix with AI", else: "What changes"}
      icon="hero-sparkles"
      icon_class="bg-accent-violet/10 text-accent-violet"
      on_expand="toggle_debug_expand"
      expanded={@expanded}
      on_close="close_review"
      body_class="space-y-6 p-4"
      data-testid="flow-review-drawer"
    >
      <div :if={@review.explanation} data-role="proposal-explanation">
        <.markdown content={@review.explanation} class="chat-markdown text-sm leading-relaxed" />
      </div>

      <section :if={@review.fix} class="space-y-3">
        <.section_heading icon="hero-beaker" icon_class="size-4 text-accent-teal">
          Test
          <:description>With the input of the execution that failed.</:description>
        </.section_heading>
        <.verdict
          verdict={if @running, do: :running, else: @review.fix.verdict}
          test={@review.fix.test}
          names={@review.names}
          running={@running}
        />
        <.step_list :if={@review.steps != []} steps={@review.steps} data-role="fix-test-steps" />
      </section>

      <section :if={@review.examples != []} class="space-y-3" data-role="review-examples">
        <.section_heading icon="hero-clipboard-document-check" icon_class="size-4 text-accent-emerald">
          Examples that passed
          <:description>When you accept, they stay as tests of this flow, in Quality.</:description>
        </.section_heading>
        <.disclosure
          :for={{example, index} <- Enum.with_index(@review.examples)}
          id={"review-example-#{index}"}
          title={example["name"]}
        >
          <p class="text-muted-caption">It receives</p>
          <.data_view data={example["input"]} />
          <div
            :for={{key, answer} <- Enum.sort(example["answers"] || %{})}
            class="space-y-3"
            data-role="example-outside"
          >
            <p class="text-muted-caption">{@review.names[key] || key} answers</p>
            <.data_view data={answer} />
          </div>
          <p class="text-muted-caption">What it must answer</p>
          <.check_list checks={Enum.map(example["checks"], &check/1)} names={@review.names} />
        </.disclosure>
      </section>

      <section class="space-y-3">
        <.section_heading
          icon="hero-arrows-right-left"
          icon_class="size-4 text-accent-amber"
        >
          Changes
        </.section_heading>
        <.changes_summary changes={@review.changes} />
        <.flow_changes id="review-changes" changes={@review.changes} />
      </section>
    </.drawer>
    """
  end

  defp check(%{"kind" => kind, "field" => field, "value" => value}),
    do: %{kind: kind, field: field, value: value, passed: true, reason: nil}

  attr :verdict, :any, required: true
  attr :test, :map, required: true
  attr :names, :map, required: true
  attr :running, :boolean, required: true

  defp verdict(%{verdict: :works} = assigns) do
    ~H"""
    <.outcome tone="success" icon="hero-check" title="The flow works now" data-verdict="works">
      It went to the end with the input that failed.
      <span :if={@test.allowed_nodes == []}>
        Nothing was called outside: the test used the answers that were saved.
      </span>
    </.outcome>
    <.disclosure id={"fix-output-#{@test.id}"} title="What the flow returns">
      <.data_view data={@test.output} />
    </.disclosure>
    """
  end

  defp verdict(%{verdict: :fails} = assigns) do
    ~H"""
    <.outcome tone="error" icon="hero-x-mark" title="It still fails" data-verdict="fails">
      <p>{@test.error}</p>
      <p>Reject it and ask again in the chat, or change the steps yourself.</p>
    </.outcome>
    """
  end

  defp verdict(%{verdict: {:stopped, stop}} = assigns) do
    assigns = assign(assigns, stop: stop, name: assigns.names[stop.node_id] || stop.node_id)

    ~H"""
    <.outcome
      tone={if @stop.fixed?, do: "success", else: "warning"}
      icon={if @stop.fixed?, do: "hero-check", else: "hero-hand-raised"}
      title={if @stop.fixed?, do: "The step that failed works now", else: "The test needs you"}
      data-verdict="stopped"
    >
      <p :if={@stop.allowable?}>
        The test stopped before <strong class="text-foreground">{@name}</strong>. It acts outside
        the flow and has no saved answer, so it only runs if you allow it. What it does is real.
      </p>
      <p :if={!@stop.allowable?}>
        The test stops at <strong class="text-foreground">{@name}</strong>, which waits for someone.
      </p>
      <:actions>
        <.button
          :if={@stop.allowable?}
          variant="outline"
          size="compact"
          phx-click="allow_call"
          disabled={@running}
          data-testid="flow-fix-allow"
        >
          <.icon name="hero-globe-alt" class="mr-1.5 size-3.5 text-accent-orange" />
          Allow the call and continue
        </.button>
      </:actions>
    </.outcome>
    """
  end

  defp verdict(%{verdict: :running} = assigns) do
    ~H"""
    <.outcome icon="hero-arrow-path" busy title="Testing..." data-verdict="running" />
    """
  end

  defp verdict(%{verdict: :not_tested} = assigns) do
    ~H"""
    <.outcome icon="hero-beaker" title="Not tested yet" data-verdict="not_tested">
      Nobody tested the change as it is now.
      <:actions>
        <.button
          variant="outline"
          size="compact"
          phx-click="test_fix"
          disabled={@running}
          data-testid="flow-fix-test"
        >
          <.icon name="hero-play" class="mr-1.5 size-3.5 text-accent-emerald" /> Test it
        </.button>
      </:actions>
    </.outcome>
    """
  end
end
