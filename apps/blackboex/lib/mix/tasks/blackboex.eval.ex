defmodule Mix.Tasks.Blackboex.Eval do
  @shortdoc "Runs the deterministic agent eval harness (golden + adversarial cases)"

  @moduledoc """
  Runs `Blackboex.Eval` and prints a scored report.

      mix blackboex.eval

  Exits with status 1 if any case fails, so it can gate CI. The harness is
  deterministic (no live LLM, no database) — it grades the prompt builders and
  the `CodeGen` pipeline against injection, security, and golden cases.
  """

  use Mix.Task

  @requirements ["app.start"]

  @impl Mix.Task
  @spec run([String.t()]) :: :ok
  def run(_args) do
    report = Blackboex.Eval.run()
    Blackboex.Eval.print_report(report)

    if report.failed > 0 do
      exit({:shutdown, 1})
    end

    :ok
  end
end
