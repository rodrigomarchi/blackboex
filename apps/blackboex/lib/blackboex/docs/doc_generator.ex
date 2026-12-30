defmodule Blackboex.Docs.DocGenerator do
  @moduledoc """
  Generates Markdown documentation for an API using the LLM.
  Supports both batch and streaming modes.
  """

  require Logger

  alias Blackboex.Apis.Api
  alias Blackboex.Docs.DocPrompts
  alias Blackboex.Docs.OpenApiGenerator
  alias Blackboex.LLM

  @spec generate(Api.t(), keyword()) ::
          {:ok, %{doc: String.t(), usage: map()}}
          | {:error, :generation_failed | :not_configured}
  def generate(%Api{} = api, opts \\ []) do
    openapi_spec = OpenApiGenerator.generate(api, opts)
    source_code = Keyword.get(opts, :source_code)
    prompt = DocPrompts.build_doc_prompt(api, openapi_spec, source_code)
    system = DocPrompts.system_prompt()
    token_callback = Keyword.get(opts, :token_callback)

    operation_opts = operation_opts(api, opts, system)

    if token_callback do
      generate_streaming(prompt, token_callback, operation_opts)
    else
      generate_batch(prompt, operation_opts)
    end
  end

  defp generate_batch(prompt, operation_opts) do
    case LLM.generate_text(prompt, operation_opts) do
      {:ok, %{content: content} = response} ->
        {:ok, %{doc: String.trim(content), usage: usage_from_operation(response)}}

      {:error, reason} ->
        Logger.debug("Doc generation failed: #{inspect(reason)}")
        {:error, :generation_failed}
    end
  end

  defp generate_streaming(prompt, token_callback, operation_opts) do
    operation_opts = Keyword.put(operation_opts, :token_callback, token_callback)

    case LLM.stream_text(prompt, operation_opts) do
      {:ok, %{content: content} = response} ->
        {:ok, %{doc: String.trim(content), usage: usage_from_operation(response)}}

      {:error, reason} ->
        Logger.debug("Doc generation streaming failed: #{inspect(reason)}")
        {:error, :generation_failed}
    end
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
    |> Keyword.merge(system: system, operation: "doc_generator")
  end

  defp usage_from_operation(response) do
    %{
      input_tokens: response.input_tokens,
      output_tokens: response.output_tokens,
      cost_micros: response.cost_micros
    }
  end
end
