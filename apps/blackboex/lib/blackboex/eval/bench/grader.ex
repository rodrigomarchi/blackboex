defmodule Blackboex.Eval.Bench.Grader do
  @moduledoc """
  Runs what the AI built and says which hidden checks it does not pass. Nothing outside is called:
  a flow runs as a case of quality, and the code of an API in the sandbox of its tests.
  """

  alias Blackboex.Eval.Bench.Job
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows.Flow
  alias Blackboex.Playgrounds.Executor
  alias Blackboex.Testing.TestRunner

  @doc "The problems, and no problem when it is right. `subject` is the scratch flow of a job of flows."
  @spec problems(Job.t(), term(), Flow.t() | term()) :: [String.t()]
  def problems(%Job{kind: :flow} = job, definition, %Flow{} = flow) do
    flow = %{flow | definition: definition}

    Enum.flat_map(job.checks, &flow_problems(flow, &1)) ++
      for(id <- job.keeps, step(job.before, id) != step(definition, id), do: "#{id} changed")
  end

  def problems(%Job{kind: :api, checks: checks}, source, _api) do
    tests =
      Enum.map_join(checks, "\n", fn {name, body} -> "test #{inspect(name)} do\n#{body}\nend" end)

    code = """
    defmodule HiddenTest do
      use ExUnit.Case
      defp call(params), do: params |> Handler.handle() |> Jason.encode!() |> Jason.decode!()
      #{tests}
    end
    """

    case TestRunner.run_files([%{path: "/test/hidden_test.ex", content: code}], source) do
      {:ok, results} ->
        for %{status: status} = test when status != "passed" <- results,
            do: "#{test.name}: #{test.error}"

      error ->
        ["the hidden tests did not run: #{inspect(error)}"]
    end
  end

  def problems(%Job{kind: :playground, checks: checks}, code, _playground) do
    case Executor.execute(code) do
      {:ok, output} -> for text <- checks, not String.contains?(output, text), do: "no #{text}"
      {:error, reason} -> ["it failed: #{reason}"]
    end
  end

  # The place on the canvas does not change what a step does, and a new step can need a variable
  # of its own in the start
  defp step(definition, id) do
    node = Enum.find(definition["nodes"], &(&1["id"] == id))
    node && {node["type"], Map.delete(node["data"], "state_schema")}
  end

  defp flow_problems(flow, check) do
    answers =
      for %{key: key, type: type} <- FlowExecutor.outside(flow),
          Map.has_key?(check[:outside] || %{}, type),
          into: %{},
          do: {key, check.outside[type]}

    {:ok, execution} =
      FlowExecutions.create_execution(flow, check.input, %{kind: "case", answers: answers})

    problem = execution.id |> FlowExecutor.execute() |> compare(check)
    if problem, do: ["#{Jason.encode!(check.input)}: #{problem}"], else: []
  end

  defp compare({:error, _failed}, %{fails: true}), do: nil
  defp compare({:error, %{error: error}}, _check), do: "it failed: #{error}"
  defp compare({:ok, %{output: output}}, %{fails: true}), do: "it did not fail: #{show(output)}"

  defp compare({:ok, %{output: output}}, %{text: text}),
    do: if(show(output) =~ text, do: nil, else: "no #{text} in #{show(output)}")

  defp compare({:ok, %{output: output}}, %{without: text}),
    do: if(show(output) =~ text, do: "#{text} in #{show(output)}")

  defp compare({:ok, %{output: output}}, %{output: expected}) do
    if is_map(output) and Enum.all?(expected, fn {key, value} -> same?(output[key], value) end),
      do: nil,
      else: "#{show(output)} is not #{show(expected)}"
  end

  defp compare(stopped, _check), do: "it stopped: #{inspect(stopped)}"

  defp same?(one, other) when is_number(one) and is_number(other), do: abs(one - other) < 0.001
  defp same?(one, other), do: one == other

  defp show(value), do: Jason.encode!(value)
end
