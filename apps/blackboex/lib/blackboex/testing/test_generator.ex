defmodule Blackboex.Testing.TestGenerator do
  @moduledoc """
  Generates ExUnit test code for an API using the LLM.
  Includes retry loop: if generated code doesn't compile, errors
  are sent back to the LLM for correction (up to 3 retries).
  """

  require Logger

  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.Docs.OpenApiGenerator
  alias Blackboex.LLM
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.Testing.{TestPrompts, TestRunner}

  @max_retries 3
  @validation_timeout 5_000

  @doc "Generate tests for raw source code with a template type string."
  @spec generate_tests_for_code(String.t(), String.t(), keyword()) ::
          {:ok, %{code: String.t(), usage: map()}}
          | {:error,
             :generation_failed | :compile_error | :no_code_found | SpendingLimitError.t()}
  def generate_tests_for_code(source_code, template_type, opts \\ [])
      when is_binary(source_code) and is_binary(template_type) do
    api = %Api{
      id: Ecto.UUID.generate(),
      project_id: Keyword.get(opts, :project_id),
      name: "GeneratedAPI",
      slug: "generated-api",
      description: "Auto-generated API for test generation",
      template_type: template_type,
      method: "POST",
      requires_auth: false,
      organization_id: Keyword.get(opts, :organization_id),
      user_id: Keyword.get(opts, :user_id)
    }

    generate_tests(api, Keyword.put(opts, :source_code, source_code))
  end

  @doc "Generate tests for an API struct using the LLM."
  @spec generate_tests(Api.t(), keyword()) ::
          {:ok, %{code: String.t(), usage: map()}}
          | {:error,
             :generation_failed
             | :compile_error
             | :no_code_found
             | :not_configured
             | SpendingLimitError.t()}
  def generate_tests(%Api{} = api, opts \\ []) do
    openapi_spec = OpenApiGenerator.generate(api, opts)
    source_code = Keyword.get(opts, :source_code)
    prompt = TestPrompts.build_generation_prompt(api, openapi_spec, source_code)
    system = TestPrompts.system_prompt()
    operation_opts = operation_opts(api, opts, system)

    with {:ok, response, usage} <- call_llm_and_normalize(prompt, opts, operation_opts),
         {:ok, code} <- TestPrompts.parse_response(response) do
      validate_with_retry(code, source_code, system, opts, operation_opts, 0, usage)
    end
  end

  defp call_llm_and_normalize(prompt, opts, operation_opts) do
    case call_llm(prompt, opts, operation_opts) do
      {:ok, response, usage} -> {:ok, response, usage}
      {:error, reason} -> {:error, failure(reason)}
    end
  end

  defp validate_with_retry(_code, _source_code, _system, _opts, _operation_opts, attempt, _usage)
       when attempt >= @max_retries do
    Logger.debug("Test generation failed after #{@max_retries} retry attempts")
    {:error, :compile_error}
  end

  defp validate_with_retry(code, source_code, system, opts, operation_opts, attempt, usage) do
    case validate_generated_test_code(code, source_code) do
      :ok ->
        {:ok, %{code: code, usage: usage}}

      {:error, error_msg} ->
        Logger.info(
          "Test code compile error (attempt #{attempt + 1}/#{@max_retries}): #{error_msg}"
        )

        retry_prompt = TestPrompts.build_retry_prompt(code, error_msg)
        retry_from_llm(retry_prompt, system, opts, operation_opts, attempt, usage)
    end
  end

  # A person can do something about a limit, so its message goes up
  defp failure(%SpendingLimitError{} = error), do: error
  defp failure(_reason), do: :generation_failed

  defp retry_from_llm(retry_prompt, system, opts, operation_opts, attempt, prev_usage) do
    case call_llm(retry_prompt, opts, operation_opts) do
      {:ok, response, usage} ->
        merged = merge_usage(prev_usage, usage)
        handle_retry_response(response, system, opts, operation_opts, attempt, merged)

      {:error, reason} ->
        {:error, failure(reason)}
    end
  end

  defp handle_retry_response(response, system, opts, operation_opts, attempt, usage) do
    case TestPrompts.parse_response(response) do
      {:ok, fixed_code} ->
        source_code = Keyword.get(opts, :source_code)

        validate_with_retry(
          fixed_code,
          source_code,
          system,
          opts,
          operation_opts,
          attempt + 1,
          usage
        )

      {:error, :no_code_found} ->
        {:error, :compile_error}
    end
  end

  defp validate_generated_test_code(code, source_code) do
    with {:ok, test_ast} <- validate_syntax(code),
         :ok <- validate_handler_call_boundaries(test_ast, source_code) do
      validate_runner_compilation(code, source_code)
    end
  end

  defp validate_syntax(code) do
    UserCode.parse(code)
  end

  defp validate_handler_call_boundaries(_test_ast, source_code)
       when source_code in [nil, ""],
       do: :ok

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

  defp validate_runner_compilation(_code, source_code)
       when source_code in [nil, ""],
       do: :ok

  defp validate_runner_compilation(code, source_code) do
    case TestRunner.run(code, handler_code: source_code, timeout: @validation_timeout) do
      {:ok, _results} -> :ok
      {:error, :compile_error, message} -> {:error, message}
      {:error, :timeout} -> {:error, "Generated tests timed out during validation"}
      {:error, :memory_exceeded} -> {:error, "Generated tests exceeded memory during validation"}
    end
  end

  defp call_llm(prompt, opts, operation_opts) do
    token_callback = Keyword.get(opts, :token_callback)

    if token_callback do
      call_llm_streaming(prompt, token_callback, operation_opts)
    else
      case LLM.generate_text(prompt, operation_opts) do
        {:ok, %{content: content} = response} ->
          {:ok, content, usage_from_operation(response)}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp call_llm_streaming(prompt, token_callback, operation_opts) do
    operation_opts = Keyword.put(operation_opts, :token_callback, token_callback)

    case LLM.stream_text(prompt, operation_opts) do
      {:ok, %{content: content} = response} ->
        {:ok, content, usage_from_operation(response)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp merge_usage(prev, new) do
    %{
      input_tokens: Map.get(prev, :input_tokens, 0) + Map.get(new, :input_tokens, 0),
      output_tokens: Map.get(prev, :output_tokens, 0) + Map.get(new, :output_tokens, 0),
      cost_micros: Map.get(prev, :cost_micros, 0) + Map.get(new, :cost_micros, 0)
    }
  end

  defp operation_opts(%Api{} = api, opts, system) do
    opts
    |> Keyword.take([
      :api_key,
      :base_url,
      :client,
      :model,
      :organization_id,
      :project_id,
      :provider,
      :provider_options,
      :user_id
    ])
    |> Keyword.put_new(:project_id, api.project_id)
    |> Keyword.put_new(:organization_id, api.organization_id)
    |> Keyword.put_new(:user_id, api.user_id)
    |> Keyword.merge(system: system, operation: "test_generator")
  end

  defp usage_from_operation(response) do
    %{
      input_tokens: response.input_tokens,
      output_tokens: response.output_tokens,
      cost_micros: response.cost_micros
    }
  end
end
