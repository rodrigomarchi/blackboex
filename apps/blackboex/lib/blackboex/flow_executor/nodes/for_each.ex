defmodule Blackboex.FlowExecutor.Nodes.ForEach do
  @moduledoc "For-each node — iterates over a collection, processing each item with code."
  @behaviour Blackboex.FlowExecutor.Node
  alias Blackboex.Duration
  alias Blackboex.FlowExecutor.CodeEvaluator
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Nodes.Helpers

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, any()}
  def run(arguments, _context, options) do
    %{input: input, state: state} = arguments

    source_expression = Keyword.fetch!(options, :source_expression)
    body_code = Keyword.fetch!(options, :body_code)
    item_variable = Keyword.get(options, :item_variable, "item")
    accumulator = Keyword.get(options, :accumulator, "results")
    batch_size = Keyword.get(options, :batch_size, 10)
    timeout_ms = Keyword.get(options, :timeout_ms, 5_000)

    with {:ok, items} <- eval_source(source_expression, input, state),
         :ok <- validate_list(items),
         {:ok, results} <-
           process_items(items, body_code, item_variable, state, batch_size, timeout_ms) do
      new_state = Map.put(state, accumulator, results)
      {:ok, %{output: results, state: new_state}}
    end
  end

  @spec eval_source(String.t(), any(), map()) :: {:ok, any()} | {:error, String.t()}
  defp eval_source(expression, input, state) do
    {:ok, CodeEvaluator.eval!(expression, input: input, state: state)}
  rescue
    e -> {:error, "The list failed: #{Exception.message(e)}"}
  end

  @spec validate_list(any()) :: :ok | {:error, String.t()}
  defp validate_list(items) when is_list(items), do: :ok

  defp validate_list(other),
    do: {:error, "The step needs a list, and it got #{Helpers.shown(other)}"}

  @spec process_items(list(), String.t(), String.t(), map(), pos_integer(), pos_integer()) ::
          {:ok, list()} | {:error, String.t()}
  defp process_items(items, body_code, item_variable, state, batch_size, timeout_ms) do
    with {:ok, ast} <- validate_body(body_code) do
      item_name = binding_name(item_variable)

      items
      |> Enum.with_index()
      |> Task.async_stream(
        fn {item, index} ->
          eval_body(ast, [{item_name, item}, {:state, state}, {:index, index}])
        end,
        max_concurrency: batch_size,
        timeout: timeout_ms,
        on_timeout: :kill_task
      )
      |> Enum.with_index(1)
      |> Enum.reduce_while({:ok, []}, &collect_result(&1, &2, timeout_ms))
      |> in_order()
    end
  end

  @spec validate_body(String.t()) :: {:ok, Macro.t()} | {:error, String.t()}
  defp validate_body(code) do
    with {:error, reasons} <- CodeEvaluator.validate(code),
         do: {:error, "The code of each item is not valid: #{Enum.join(reasons, "; ")}"}
  end

  @spec eval_body(Macro.t(), keyword()) :: {:ok, any()} | {:error, String.t()}
  defp eval_body(ast, bindings) do
    {:ok, CodeEvaluator.eval_ast(ast, bindings)}
  rescue
    e -> {:error, Exception.message(e)}
  end

  # The results come in the order of the items, so the count says which one failed
  @spec collect_result(
          {{:ok, {:ok, any()} | {:error, String.t()}} | {:exit, any()}, pos_integer()},
          {:ok, list()},
          pos_integer()
        ) :: {:cont, {:ok, list()}} | {:halt, {:error, String.t()}}
  defp collect_result({{:ok, {:ok, result}}, _count}, {:ok, done}, _timeout_ms),
    do: {:cont, {:ok, [result | done]}}

  defp collect_result({{:ok, {:error, reason}}, count}, _done, _timeout_ms),
    do: {:halt, {:error, "Item #{count} failed: #{reason}"}}

  defp collect_result({{:exit, :timeout}, count}, _done, timeout_ms) do
    limit = Duration.words(timeout_ms)
    {:halt, {:error, "Item #{count} stopped after #{limit}, the time limit of each item"}}
  end

  defp collect_result({{:exit, reason}, count}, _done, _timeout_ms),
    do: {:halt, {:error, "Item #{count} failed: #{inspect(reason)}"}}

  @spec in_order({:ok, list()} | {:error, String.t()}) :: {:ok, list()} | {:error, String.t()}
  defp in_order({:ok, results}), do: {:ok, Enum.reverse(results)}
  defp in_order(error), do: error

  # When the code reads the item by this name, parsing the code already created the atom
  @spec binding_name(String.t()) :: atom()
  defp binding_name(name) do
    String.to_existing_atom(name)
  rescue
    ArgumentError -> :item
  end
end
