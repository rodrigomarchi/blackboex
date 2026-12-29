defmodule Blackboex.Apis.VirtualFile do
  @moduledoc """
  Generates virtual (derived, read-only) file entries from Api fields.

  Virtual files appear in the file tree alongside real ApiFile records
  but are not stored in the database. They are generated on-the-fly
  from data already present on the Api schema.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.Docs.OpenApiGenerator

  @spec build(Api.t()) :: [map()]
  def build(%Api{} = api) do
    List.flatten([
      openapi(api),
      json_file("virtual-param-schema", "/docs/param_schema.json", api.param_schema),
      json_file("virtual-example-request", "/docs/examples/request.json", api.example_request),
      json_file("virtual-example-response", "/docs/examples/response.json", api.example_response),
      json_file(
        "virtual-validation-report",
        "/docs/validation_report.json",
        api.validation_report
      )
    ])
  end

  defp openapi(api) do
    content = api |> OpenApiGenerator.generate() |> OpenApiGenerator.to_json()
    file("virtual-openapi", "/docs/openapi.json", content)
  end

  defp json_file(id, path, data) when is_map(data) and map_size(data) > 0,
    do: [file(id, path, Jason.encode!(data, pretty: true))]

  defp json_file(_id, _path, _data), do: []

  defp file(id, path, content),
    do: %{id: id, path: path, content: content, file_type: "generated", read_only: true}
end
