defmodule Blackboex.Playgrounds.Api do
  @moduledoc """
  Convenience wrappers to invoke project APIs and flows from playground code.

  Uses `Blackboex.Playgrounds.Http` internally, so all SSRF protections,
  rate limits, and timeouts apply.

  The base URL is configured via:

      config :blackboex, Blackboex.Playgrounds.Http, base_url: "http://localhost:4010"

  Override in production via `PLAYGROUND_BASE_URL` env var in `runtime.exs`.

  Both call only what is in the project of the playground: `Playgrounds.Executor` says which one it is.

  ## Usage in playground code

      alias Blackboex.Playgrounds.Api

      {:ok, result} = Api.call_flow("my-flow", %{"name" => "Alice"})

      {:ok, result} = Api.call_api("my-api", %{"key" => "val"}, env["MY_API_KEY"])
  """

  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Playgrounds.Http
  alias Blackboex.Projects
  alias Blackboex.Projects.Project

  @doc """
  Runs an active flow of the project, by its slug, and gives what the flow answers. It needs no key.
  A flow that does not wait, or that stops for a person, gives a map with `"execution_id"` and `"status_url"`.
  """
  @spec call_flow(String.t(), map()) :: {:ok, term()} | {:error, String.t()}
  def call_flow(flow_slug, input \\ %{}) when is_binary(flow_slug) and is_map(input) do
    with {:ok, project} <- project(),
         %Flow{} = flow <-
           Flows.get_flow_by_public_ref(project.organization_id, project.id, flow_slug) do
      url =
        "#{Http.base_url()}/webhooks/flows/#{project.organization_id}/#{project.id}/#{flow.slug}"

      with {:ok, %{"output" => output, "execution_id" => _id}} <-
             post(url, input, flow.webhook_secret),
           do: {:ok, output}
    else
      nil -> {:error, "there is no flow \"#{flow_slug}\" in this project"}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Calls a published API of the project, by its slug. `api_key` is for the ones that require it."
  @spec call_api(String.t(), map(), String.t() | nil) :: {:ok, map()} | {:error, String.t()}
  def call_api(api_slug, params \\ %{}, api_key \\ nil)
      when is_binary(api_slug) and is_map(params) do
    with {:ok, project} <- project() do
      slug = URI.encode(api_slug, &URI.char_unreserved?/1)
      url = "#{Http.base_url()}/api/#{project.organization.slug}/#{project.slug}/#{slug}"
      post(url, params, api_key)
    end
  end

  defp project do
    with id when is_binary(id) <- Process.get(:playground_project_id),
         %Project{} = project <- Projects.get_project_with_organization(id) do
      {:ok, project}
    else
      _none -> {:error, "this code does not run in a project"}
    end
  end

  defp post(url, body, key) do
    authorization = if key, do: [{"authorization", "Bearer #{key}"}], else: []
    headers = [{"content-type", "application/json"} | authorization]

    case Http.post(url, Jason.encode!(body), headers) do
      {:ok, %{status: status, body: answer}} when status in 200..299 ->
        {:ok, decode_body(answer)}

      {:ok, %{status: status, body: answer}} ->
        {:error, answer |> decode_body() |> extract_error(status)}

      {:error, reason} ->
        {:error, reason}
    end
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
