defmodule Blackboex.Apis.Creation do
  @moduledoc """
  Sub-context that creates APIs: empty, from a template or from a generation result.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.Files
  alias Blackboex.Apis.Templates
  alias Blackboex.Projects
  alias Blackboex.Repo

  @spec create_api(map()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t() | :forbidden}
  def create_api(attrs) do
    org_id = attrs[:organization_id] || attrs["organization_id"]
    project_id = attrs[:project_id] || attrs["project_id"]

    with :ok <- Projects.ensure_in_org(project_id, org_id) do
      %Api{} |> Api.changeset(attrs) |> Repo.insert()
    end
  end

  @doc """
  Creates an API and seeds it with default skeleton files based on its template_type.

  Creates `/src/handler.ex` with a template-appropriate skeleton and `/test/handler_test.ex` with
  one test that passes.
  """
  @spec create_api_with_files(map()) ::
          {:ok, Api.t()}
          | {:error, Ecto.Changeset.t()}
  def create_api_with_files(attrs) do
    case create_api(attrs) do
      {:ok, api} ->
        template_type = to_string(api.template_type || "computation")
        handler_content = default_handler_content(template_type)

        Files.create_file(api, %{
          path: "/src/handler.ex",
          content: handler_content,
          file_type: "source",
          source: "scaffold"
        })

        Files.create_file(api, %{
          path: "/test/handler_test.ex",
          content: default_test_content(template_type),
          file_type: "test",
          source: "scaffold"
        })

        Files.create_file(api, %{
          path: "/README.md",
          content: "# #{api.name}\n\nSay here what the API receives and what it answers.\n",
          file_type: "doc",
          source: "scaffold"
        })

        {:ok, api}

      error ->
        error
    end
  end

  @doc "Whether the files are only what `create_api_with_files/1` puts in a new API."
  @spec scaffold?(Api.t(), [%{content: String.t()}]) :: boolean()
  def scaffold?(api, files) do
    type = to_string(api.template_type || "computation")
    scaffold = [default_handler_content(type), default_test_content(type)]
    files != [] and Enum.all?(files, &(&1.content in scaffold))
  end

  @doc """
  Creates an API from a pre-built template, populating all artefacts
  (6 source files + 4 Api schema fields) without going through the LLM pipeline.

  Returns `{:ok, api}` with `status: "compiled"` on success.
  Returns `{:error, :template_not_found}` if the template id is unknown.
  """
  @spec create_api_from_template(map(), String.t()) ::
          {:ok, Api.t()}
          | {:error, :template_not_found}
          | {:error, Ecto.Changeset.t()}
  def create_api_from_template(attrs, template_id) do
    case Templates.get(template_id) do
      nil ->
        {:error, :template_not_found}

      template ->
        attrs =
          Map.merge(attrs, %{
            template_id: template_id,
            template_type: "computation",
            status: "compiled",
            method: template.method,
            param_schema: template.param_schema,
            example_request: template.example_request,
            example_response: template.example_response,
            validation_report: template.validation_report
          })

        case create_api(attrs) do
          {:ok, api} ->
            files = template.files

            Files.create_file(api, %{
              path: "/src/handler.ex",
              content: files.handler,
              file_type: "source",
              source: "template"
            })

            Files.create_file(api, %{
              path: "/src/helpers.ex",
              content: files.helpers,
              file_type: "source",
              source: "template"
            })

            Files.create_file(api, %{
              path: "/src/request_schema.ex",
              content: files.request_schema,
              file_type: "source",
              source: "template"
            })

            Files.create_file(api, %{
              path: "/src/response_schema.ex",
              content: files.response_schema,
              file_type: "source",
              source: "template"
            })

            Files.create_file(api, %{
              path: "/test/handler_test.ex",
              content: files.test,
              file_type: "test",
              source: "template"
            })

            Files.create_file(api, %{
              path: "/README.md",
              content: files.readme,
              file_type: "doc",
              source: "template"
            })

            {:ok, api}

          error ->
            error
        end
    end
  end

  # ── Private ─────────────────────────────────────────────────

  defp default_handler_content("crud") do
    """
    @doc "Every item."
    @spec handle_list(map()) :: [map()]
    def handle_list(_params), do: []

    @doc "One item."
    @spec handle_get(String.t(), map()) :: map()
    def handle_get(id, _params), do: %{id: id}

    @doc "A new item."
    @spec handle_create(map()) :: map()
    def handle_create(_params), do: %{created: true}

    @doc "Changes an item."
    @spec handle_update(String.t(), map()) :: map()
    def handle_update(_id, _params), do: %{updated: true}

    @doc "Deletes an item."
    @spec handle_delete(String.t()) :: map()
    def handle_delete(_id), do: %{deleted: true}
    """
  end

  defp default_handler_content("webhook") do
    """
    @doc "What another system sends."
    @spec handle_webhook(map()) :: map()
    def handle_webhook(_payload) do
      %{received: true}
    end
    """
  end

  defp default_handler_content(_computation) do
    """
    @doc "Receives the body of the call and gives the answer."
    @spec handle(map()) :: map()
    def handle(_params) do
      %{result: "ok"}
    end
    """
  end

  defp default_test_content("crud"), do: test_content("handle_list(%{}) == []")

  defp default_test_content("webhook"),
    do: test_content("handle_webhook(%{}) == %{received: true}")

  defp default_test_content(_computation),
    do: test_content(~s|handle(%{}) == %{result: "ok"}|)

  defp test_content(call) do
    """
    defmodule HandlerTest do
      use ExUnit.Case

      test "answers" do
        assert Handler.#{call}
      end
    end
    """
  end
end
