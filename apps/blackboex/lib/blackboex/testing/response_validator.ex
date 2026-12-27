defmodule Blackboex.Testing.ResponseValidator do
  @moduledoc """
  Checks that an API response has a 2xx status and a JSON body.
  """

  @type violation :: %{type: atom(), message: String.t(), path: String.t() | nil}

  @spec validate(map()) :: [violation()]
  def validate(response) do
    validate_status(response.status) ++ validate_body(response.body)
  end

  defp validate_status(status) when status >= 200 and status < 300, do: []

  defp validate_status(status) do
    [%{type: :unexpected_status, message: "Expected 2xx status, got #{status}", path: nil}]
  end

  defp validate_body(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, _} ->
        []

      {:error, _} ->
        [%{type: :invalid_json, message: "Response body is not valid JSON", path: nil}]
    end
  end

  defp validate_body(_body), do: []
end
