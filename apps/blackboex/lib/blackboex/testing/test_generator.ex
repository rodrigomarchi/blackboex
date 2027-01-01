defmodule Blackboex.Testing.TestGenerator do
  @moduledoc """
  Writes the ExUnit tests of an API with the model of the project.

  The tests must compile and run together with the code. When they do not, the model hears why and
  corrects them. Tests that run and fail are good here: whoever asked decides what to do.
  """

  require Logger

  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.LLM
  alias Blackboex.LLM.Block
  alias Blackboex.Testing.TestPrompts
  alias Blackboex.Testing.TestRunner

  @corrections 3
  @validation_timeout 5_000
  @own_options [:source_files, :current_tests, :project_tables]

  @doc """
  The code of the tests, or a sentence about why there is none.

  Options: `:source_files` of the API, `:current_tests` as text, and `:project_tables` with the
  tables that the code can use. The others go to `LLM.stream_text/2` as they are, such as the ones
  of the integration.
  """
  @spec generate(Api.t(), keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def generate(%Api{} = api, opts \\ []) do
    {own, llm_opts} = Keyword.split(opts, @own_options)
    files = own[:source_files] || []
    source_code = if files != [], do: Enum.map_join(files, "\n\n", & &1.content)
    prompt = TestPrompts.build_generation_prompt(api, source_code, own[:current_tests])

    llm_opts =
      [project_id: api.project_id, organization_id: api.organization_id, user_id: api.user_id]
      |> Keyword.merge(llm_opts)
      |> Keyword.merge(system: TestPrompts.system_prompt(), operation: "test_generator")

    first = (own[:project_tables] || "") <> prompt
    ask(first, first, files, llm_opts, @corrections)
  end

  defp ask(prompt, first, files, llm_opts, corrections) do
    with {:ok, %{content: answer}} <- LLM.stream_text(prompt, llm_opts) do
      case read(answer, files) do
        {:ok, code} ->
          {:ok, code}

        {:error, code, problem} when corrections > 0 ->
          Logger.info("The tests need a correction: #{problem}")
          again = TestPrompts.build_retry_prompt(first, code, problem)
          ask(again, first, files, llm_opts, corrections - 1)

        {:error, _code, problem} ->
          {:error, "The AI did not write tests that run: #{problem}"}
      end
    else
      {:error, reason} -> {:error, LLM.error_message(reason)}
    end
  end

  defp read(answer, files) do
    case Block.code(answer) do
      {:ok, code} ->
        with {:error, problem} <- validate(code, files), do: {:error, code, problem}

      {:error, :no_block} ->
        {:error, nil, "There is no ```elixir block with the tests."}

      {:error, :open_block} ->
        {:error, nil, "The ```elixir block does not end."}
    end
  end

  defp validate(code, []), do: with({:ok, _ast} <- UserCode.parse(code), do: {:ok, code})

  defp validate(code, files) do
    source_code = Enum.map_join(files, "\n\n", & &1.content)

    with {:ok, test_ast} <- UserCode.parse(code),
         :ok <- validate_handler_call_boundaries(test_ast, source_code),
         :ok <- validate_run(code, files),
         do: {:ok, code}
  end

  # Tests that take too long are a problem of the code or of the tests, and a fix can find which
  defp validate_run(code, files) do
    tests = [%{path: "/test/handler_test.ex", content: code}]

    case TestRunner.run_files(tests, files, timeout: @validation_timeout) do
      {:error, :compile_error, message} -> {:error, message}
      _they_run -> :ok
    end
  end

  defp validate_handler_call_boundaries(test_ast, source_code) do
    %{public: public_functions, private: private_functions} = handler_function_index(source_code)
    local_calls = local_function_calls(test_ast)

    public_errors =
      public_functions
      |> Enum.filter(&MapSet.member?(local_calls, &1))
      |> Enum.map(fn {name, arity} ->
        "Call Handler.#{name}/#{arity} as Handler.#{name}(...), not #{name}(...)."
      end)

    private_errors =
      private_functions
      |> Enum.filter(&MapSet.member?(local_calls, &1))
      |> Enum.map(fn {name, arity} ->
        "Do not call private handler helper #{name}/#{arity}; test it through public Handler functions."
      end)

    case public_errors ++ private_errors do
      [] -> :ok
      errors -> {:error, Enum.join(errors, "\n")}
    end
  end

  defp handler_function_index(source_code) do
    case UserCode.parse(source_code) do
      {:ok, ast} ->
        {_ast, index} =
          Macro.prewalk(ast, %{public: MapSet.new(), private: MapSet.new()}, fn
            {:def, _meta, [signature | _]} = node, acc ->
              {node, put_handler_function(acc, :public, signature)}

            {:defp, _meta, [signature | _]} = node, acc ->
              {node, put_handler_function(acc, :private, signature)}

            node, acc ->
              {node, acc}
          end)

        index

      {:error, _reason} ->
        %{public: MapSet.new(), private: MapSet.new()}
    end
  end

  defp put_handler_function(acc, visibility, signature) do
    case function_signature(signature) do
      {name, arity} -> Map.update!(acc, visibility, &MapSet.put(&1, {name, arity}))
      nil -> acc
    end
  end

  defp function_signature({:when, _meta, [signature | _guards]}),
    do: function_signature(signature)

  defp function_signature({name, _meta, args}) when is_atom(name) and is_list(args),
    do: {name, length(args)}

  defp function_signature(_signature), do: nil

  defp local_function_calls(ast) do
    {_ast, calls} =
      Macro.prewalk(ast, MapSet.new(), fn
        {name, _meta, args} = node, acc when is_atom(name) and is_list(args) ->
          {node, MapSet.put(acc, {name, length(args)})}

        node, acc ->
          {node, acc}
      end)

    calls
  end
end
