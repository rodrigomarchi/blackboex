defmodule Blackboex.Playgrounds.Api do
  @moduledoc """
  Convenience wrappers to invoke project APIs and flows from playground code.

  Uses `Blackboex.Playgrounds.Http` internally, so all SSRF protections,
  rate limits, and timeouts apply.

  The base URL is configured via:

      config :blackboex, Blackboex.Playgrounds.Http, base_url: "http://localhost:4010"

  Override in production via `PLAYGROUND_BASE_URL` env var in `runtime.exs`.

  ## Usage in playground code

      alias Blackboex.Playgrounds.Api

      # Call a flow by its public reference
      {:ok, result} =
        Api.call_flow("org-id", "project-id", "my-flow", %{"name" => "Alice"})

      # Call a project API
      {:ok, result} = Api.call_api("my-org", "my-project", "my-api", %{"key" => "val"}, "api-key-here")
  """

  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Playgrounds.Http

  @doc """
  Runs a flow of the same project and gives its result.
  """
  @spec call_flow(String.t(), String.t(), String.t(), map()) ::
          {:ok, map()} | {:error, String.t()}
  def call_flow(org_id, project_id, flow_slug, input \\ %{})
      when is_binary(org_id) and is_binary(project_id) and is_binary(flow_slug) do
    url = "#{Http.base_url()}/webhooks/flows/#{org_id}/#{project_id}/#{flow_slug}"

    headers = [{"content-type", "application/json"} | key(org_id, project_id, flow_slug)]

    post(url, input, headers)
  end

  @spec call_api(String.t(), String.t(), String.t(), map(), String.t()) ::
          {:ok, map()} | {:error, String.t()}
  def call_api(org_slug, project_slug, api_slug, params \\ %{}, api_key)
      when is_binary(org_slug) and is_binary(project_slug) and is_binary(api_slug) and
             is_binary(api_key) do
    url = "#{Http.base_url()}/api/#{org_slug}/#{project_slug}/#{api_slug}"

    headers = [
      {"content-type", "application/json"},
      {"authorization", "Bearer #{api_key}"}
    ]

    post(url, params, headers)
  end

  defp post(url, body, headers) do
    case Http.post(url, Jason.encode!(body), headers) do
      {:ok, %{status: status, body: answer}} when status in 200..299 ->
        {:ok, decode_body(answer)}

      {:ok, %{status: status, body: answer}} ->
        {:error, answer |> decode_body() |> extract_error(status)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # `Playgrounds.Executor` says which project the code runs in
  defp key(org_id, project_id, flow_slug) do
    with ^project_id <- Process.get(:playground_project_id),
         %Flow{} = flow <- Flows.get_flow_by_public_ref(org_id, project_id, flow_slug),
         do: [{"authorization", "Bearer #{flow.webhook_secret}"}],
         else: (_other_project -> [])
  end

  defp decode_body(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> decoded
      {:error, _} -> %{"raw" => body}
    end
  end

  defp extract_error(%{"error" => error}, _status) when is_binary(error), do: error
  defp extract_error(decoded, status), do: "HTTP #{status}: #{inspect(decoded)}"
end
