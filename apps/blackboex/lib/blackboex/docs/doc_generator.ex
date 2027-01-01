defmodule Blackboex.Docs.DocGenerator do
  @moduledoc "Writes the documentation of an API in Markdown, with the model of the project."

  alias Blackboex.Apis.Api
  alias Blackboex.Docs.DocPrompts
  alias Blackboex.Docs.OpenApiGenerator
  alias Blackboex.LLM
  alias Blackboex.LLM.Block

  @doc """
  The docs, or a sentence about why there are none. `:source_code` has the code of the API, and the
  other options go to `LLM.stream_text/2` as they are, such as the ones of the integration.
  """
  @spec generate(Api.t(), keyword()) :: {:ok, String.t()} | {:error, String.t()}
  def generate(%Api{} = api, opts \\ []) do
    {own, llm_opts} = Keyword.split(opts, [:source_code, :base_url, :project_tables])
    openapi_spec = OpenApiGenerator.generate(api, own)
    prompt = DocPrompts.build_doc_prompt(api, openapi_spec, own[:source_code])

    llm_opts =
      [project_id: api.project_id, organization_id: api.organization_id, user_id: api.user_id]
      |> Keyword.merge(llm_opts)
      |> Keyword.merge(system: DocPrompts.system_prompt(), operation: "doc_generator")

    case LLM.stream_text(prompt, llm_opts) do
      {:ok, %{content: content}} -> {:ok, content |> without_fence() |> String.trim()}
      {:error, reason} -> {:error, LLM.error_message(reason)}
    end
  end

  # Some models put the whole answer in a block
  defp without_fence(content) do
    with true <- String.trim_leading(content) =~ ~r/\A(`{3,}|~{3,})(markdown|md)\b/,
         {:ok, docs} <-
           Block.extract(content, open: [{"`", ["markdown", "md"]}, {"~", ["markdown", "md"]}]) do
      docs
    else
      _the_docs_are_the_answer -> content
    end
  end
end
