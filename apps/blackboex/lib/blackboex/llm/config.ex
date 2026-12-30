defmodule Blackboex.LLM.Config do
  @moduledoc """
  Resolves the LLM client and the request options of a call.

  They come from the active integration of the project. There is no fallback for the whole
  instance: a project without an integration cannot use AI.
  """

  alias Blackboex.LLM.Integrations
  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.LLM.Providers

  # They describe the call, not the request
  @call_keys [:client, :organization_id, :project_id, :user_id, :api_id, :operation]

  # Only for the Mox client in tests, so they do not need an integration
  @mock_options [provider: :mock, model: "mock:model", api_key: "test-mock-key"]

  @type resolution ::
          {:ok, module(), keyword()}
          | {:error, :not_configured | :unknown_provider | :invalid_options}

  @spec client() :: module()
  def client do
    Application.get_env(:blackboex, :llm_client, Blackboex.LLM.ReqLLMClient)
  end

  @doc "Resolves the client and the options (provider, model, address and credentials) of a project."
  @spec client_for_project(Ecto.UUID.t()) :: resolution()
  def client_for_project(project_id) when is_binary(project_id) do
    case Integrations.get_active(project_id) do
      nil -> mock_or_error()
      %Integration{} = integration -> client_for_integration(integration)
    end
  end

  @spec client_for_integration(Integration.t()) :: resolution()
  def client_for_integration(%Integration{} = integration) do
    with {:ok, opts} <- Providers.request_options(integration), do: {:ok, client(), opts}
  end

  @doc "Resolves the client and the options to ask one integration for the meaning of texts."
  @spec client_for_embedding(Ecto.UUID.t(), Ecto.UUID.t() | nil, String.t() | nil) :: resolution()
  def client_for_embedding(project_id, integration_id, model) do
    case integration_id && Integrations.get(project_id, integration_id) do
      nil ->
        {:error, :not_configured}

      integration ->
        with {:ok, opts} <- Providers.embedding_options(integration, model),
             do: {:ok, client(), opts}
    end
  end

  @doc """
  Resolves the client of a call. The first match wins:

    1. `:client`, with the request options that come with it
    2. `:project_id`, through the active integration
  """
  @spec resolve_client(keyword()) :: resolution()
  def resolve_client(opts) when is_list(opts) do
    cond do
      opts[:client] != nil ->
        {:ok, opts[:client], Keyword.drop(opts, @call_keys)}

      is_binary(opts[:project_id]) ->
        client_for_project(opts[:project_id])

      true ->
        mock_or_error()
    end
  end

  defp mock_or_error do
    if client() == Blackboex.LLM.ClientMock,
      do: {:ok, client(), @mock_options},
      else: {:error, :not_configured}
  end
end
