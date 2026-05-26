defmodule Blackboex.Testing.TestGenerator do
  @moduledoc """
  Generates ExUnit test code for an API using the LLM.
  Includes retry loop: if generated code doesn't compile, errors
  are sent back to the LLM for correction (up to 3 retries).
  """

  require Logger

  alias Blackboex.Apis.Api
  alias Blackboex.Docs.OpenApiGenerator
  alias Blackboex.LLM
  alias Blackboex.Testing.TestPrompts

  @max_retries 3

  @doc "Generate tests for raw source code with a template type string."
  @spec generate_tests_for_code(String.t(), String.t(), keyword()) ::
          {:ok, %{code: String.t(), usage: map()}}
          | {:error, :generation_failed | :compile_error | :no_code_found}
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
          | {:error, :generation_failed | :compile_error | :no_code_found | :not_configured}
  def generate_tests(%Api{} = api, opts \\ []) do
    openapi_spec = OpenApiGenerator.generate(api, opts)
    source_code = Keyword.get(opts, :source_code)
    prompt = TestPrompts.build_generation_prompt(api, openapi_spec, source_code)
    system = TestPrompts.system_prompt()
    operation_opts = operation_opts(api, opts, system)

    with {:ok, response, usage} <- call_llm_and_normalize(prompt, opts, operation_opts),
         {:ok, code} <- TestPrompts.parse_response(response) do
      validate_with_retry(code, system, opts, operation_opts, 0, usage)
    end
  end

  defp call_llm_and_normalize(prompt, opts, operation_opts) do
    case call_llm(prompt, opts, operation_opts) do
      {:ok, response, usage} -> {:ok, response, usage}
      {:error, _reason} -> {:error, :generation_failed}
    end
  end

  defp validate_with_retry(_code, _system, _opts, _operation_opts, attempt, _usage)
       when attempt >= @max_retries do
    Logger.debug("Test generation failed after #{@max_retries} retry attempts")
    {:error, :compile_error}
  end

  defp validate_with_retry(code, system, opts, operation_opts, attempt, usage) do
    case Code.string_to_quoted(code) do
      {:ok, _ast} ->
        {:ok, %{code: code, usage: usage}}

      {:error, {_meta, message, token}} ->
        error_msg = "#{message}#{token}"

        Logger.info(
          "Test code compile error (attempt #{attempt + 1}/#{@max_retries}): #{error_msg}"
        )

        retry_prompt = TestPrompts.build_retry_prompt(code, error_msg)
        retry_from_llm(retry_prompt, system, opts, operation_opts, attempt, usage)
    end
  end

  defp retry_from_llm(retry_prompt, system, opts, operation_opts, attempt, prev_usage) do
    case call_llm(retry_prompt, opts, operation_opts) do
      {:ok, response, usage} ->
        merged = merge_usage(prev_usage, usage)
        handle_retry_response(response, system, opts, operation_opts, attempt, merged)

      {:error, _reason} ->
        {:error, :generation_failed}
    end
  end

  defp handle_retry_response(response, system, opts, operation_opts, attempt, usage) do
    case TestPrompts.parse_response(response) do
      {:ok, fixed_code} ->
        validate_with_retry(fixed_code, system, opts, operation_opts, attempt + 1, usage)

      {:error, :no_code_found} ->
        {:error, :compile_error}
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
      cost_cents: Map.get(prev, :cost_cents, 0) + Map.get(new, :cost_cents, 0)
    }
  end

  defp operation_opts(%Api{} = api, opts, system) do
    opts
    |> Keyword.take([
      :api_key,
      :client,
      :model,
      :organization_id,
      :plan,
      :project_id,
      :provider,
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
      cost_cents: response.cost_cents
    }
  end
end
