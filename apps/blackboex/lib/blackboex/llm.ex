defmodule Blackboex.LLM do
  @moduledoc """
  The LLM context. Manages LLM client operations, usage tracking, the limits of
  spending, circuit breaking, and rate limiting.
  """

  alias Blackboex.LLM.Config
  alias Blackboex.LLM.Cost
  alias Blackboex.LLM.Integrations
  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.LLM.Providers
  alias Blackboex.LLM.Spending

  # ── Usage ───────────────────────────────────────────────────

  defdelegate record_usage(attrs), to: Blackboex.LLM.Operation

  # ── Spending ────────────────────────────────────────────────

  defdelegate spending_report(project_ids, month), to: Spending, as: :report
  defdelegate spending_status(project_or_flow), to: Spending, as: :status
  defdelegate spending_warnings(project, flow \\ nil), to: Spending, as: :warnings
  defdelegate format_cost(micros), to: Cost, as: :format
  defdelegate cost_to_dollars(micros), to: Cost, as: :to_dollars

  # ── Guarded Operations ───────────────────────────────────────

  @spec generate_text(Blackboex.LLM.ClientBehaviour.prompt(), keyword()) ::
          {:ok, Blackboex.LLM.Operation.operation_result()} | {:error, term()}
  defdelegate generate_text(prompt, opts \\ []), to: Blackboex.LLM.Operation

  @spec stream_text(Blackboex.LLM.ClientBehaviour.prompt(), keyword()) ::
          {:ok, Blackboex.LLM.Operation.operation_result()} | {:error, term()}
  defdelegate stream_text(prompt, opts \\ []), to: Blackboex.LLM.Operation

  @spec generate_object(ReqLLM.Context.prompt(), keyword() | map() | Zoi.Type.t(), keyword()) ::
          {:ok, Blackboex.LLM.Operation.operation_result()} | {:error, term()}
  defdelegate generate_object(messages, schema, opts \\ []), to: Blackboex.LLM.Operation

  @spec embed([String.t()], keyword()) ::
          {:ok, Blackboex.LLM.Operation.embed_result()} | {:error, term()}
  defdelegate embed(texts, opts), to: Blackboex.LLM.Operation

  # ── Providers and integrations ──────────────────────────────

  defdelegate list_providers(), to: Providers, as: :list
  defdelegate get_provider(id), to: Providers, as: :get
  defdelegate list_models(provider), to: Providers, as: :model_choices
  defdelegate embeds?(provider), to: Providers
  defdelegate list_embedding_models(provider), to: Providers, as: :embedding_choices

  defdelegate list_integrations(project_id), to: Integrations, as: :list
  defdelegate get_integration(project_id, id), to: Integrations, as: :get
  defdelegate configured?(project_id), to: Integrations
  defdelegate create_integration(project, attrs), to: Integrations, as: :create
  defdelegate update_integration(integration, attrs), to: Integrations, as: :update
  defdelegate activate_integration(integration), to: Integrations, as: :activate
  defdelegate delete_integration(integration), to: Integrations, as: :delete

  @doc "Sends a short request through an integration, to check its settings."
  @spec test_integration(Integration.t(), integer()) :: :ok | {:error, term()}
  def test_integration(%Integration{} = integration, user_id) do
    with {:ok, client, llm_opts} <- Config.client_for_integration(integration),
         {:ok, _result} <-
           generate_text(
             "Reply with the word ok.",
             Keyword.merge(llm_opts,
               client: client,
               operation: "llm_integration_test",
               organization_id: integration.organization_id,
               project_id: integration.project_id,
               user_id: user_id
             )
           ) do
      :ok
    end
  end

  # ── Circuit Breaker ─────────────────────────────────────────

  @doc "Tells if the provider of a project takes requests now. A project without one says so on the call."
  @spec available?(Ecto.UUID.t()) :: boolean()
  def available?(project_id) do
    case Config.client_for_project(project_id) do
      {:ok, _client, opts} -> allow?({project_id, opts[:integration_id] || opts[:provider]})
      {:error, _reason} -> true
    end
  end

  defdelegate allow?(provider), to: Blackboex.LLM.CircuitBreaker
  defdelegate record_success(provider), to: Blackboex.LLM.CircuitBreaker
  defdelegate record_failure(provider), to: Blackboex.LLM.CircuitBreaker

  # ── Security Config ─────────────────────────────────────────

  defdelegate allowed_modules(), to: Blackboex.LLM.SecurityConfig
  defdelegate prohibited_modules(), to: Blackboex.LLM.SecurityConfig
end
