defmodule Blackboex.LLM.Integrations.Trial do
  @moduledoc """
  Small requests that show whether an integration can do what Blackboex asks of a model.

  A model can write text and still not call tools or fill fields, and only the steps of a flow that
  need it would fail. So each ability is tried, and the person sees the one that does not work.
  """

  alias Blackboex.LLM.Config
  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.LLM.Operation

  @abilities [:text, :stream, :tools, :fields]
  @word "Reply with the word ok."
  @schema %{
    "type" => "object",
    "properties" => %{"word" => %{"type" => "string"}},
    "required" => ["word"]
  }

  @type ability :: :text | :stream | :tools | :fields
  @type result :: {ability(), :ok | {:error, term()}}

  @doc """
  The result of each ability. Without an answer to the first one there is nothing else to try.
  Nothing is tried twice: a person is waiting, and can press the button again.
  """
  @spec run(Integration.t(), integer()) :: [result()]
  def run(%Integration{} = integration, user_id) do
    case Config.client_for_integration(integration) do
      {:ok, client, options} -> try_all(options(integration, client, options, user_id))
      {:error, reason} -> [text: {:error, reason}]
    end
  end

  defp options(integration, client, options, user_id) do
    Keyword.merge(options,
      client: client,
      max_retries: 0,
      operation: "llm_integration_test",
      organization_id: integration.organization_id,
      project_id: integration.project_id,
      user_id: user_id
    )
  end

  defp try_all(options) do
    [first | rest] = @abilities

    case try_one(first, options) do
      :ok -> [{first, :ok} | Enum.map(rest, &{&1, try_one(&1, options)})]
      error -> [{first, error}]
    end
  end

  defp try_one(:text, options), do: @word |> Operation.generate_text(options) |> check(:content)
  defp try_one(:stream, options), do: @word |> Operation.stream_text(options) |> check(:content)

  defp try_one(:tools, options) do
    "Call the tool `say` with the word ok."
    |> Operation.generate_text([tools: [tool()]] ++ options)
    |> check(:message)
  end

  defp try_one(:fields, options) do
    [ReqLLM.Context.user("Answer with the word ok.")]
    |> Operation.generate_object(@schema, options)
    |> check(:object)
  end

  defp tool do
    ReqLLM.Tool.new!(
      name: "say",
      description: "Says a word",
      parameter_schema: @schema,
      callback: fn _arguments -> {:ok, "ok"} end
    )
  end

  defp check({:error, reason}, _key), do: {:error, reason}
  defp check({:ok, %{content: text}}, :content) when text != "", do: :ok
  defp check({:ok, %{message: %{tool_calls: [_ | _]}}}, :message), do: :ok
  defp check({:ok, %{object: %{"word" => _word}}}, :object), do: :ok
  defp check({:ok, _other}, _key), do: {:error, :no_answer}
end
