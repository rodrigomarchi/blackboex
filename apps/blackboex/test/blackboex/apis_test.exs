defmodule Blackboex.ApisTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit

  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.Apis.ApiFileRevision
  alias Blackboex.Apis.ApiVersion

  setup :create_user_and_org

  # ---------------------------------------------------------------------------
  # create_api/1
  # ---------------------------------------------------------------------------

  describe "create_api/1 ownership" do
    test "rejects cross-org project (T6 IDOR)", %{user: user, org: org_a} do
      org_b = Blackboex.OrganizationsFixtures.org_fixture(%{user: user})
      project_b = Blackboex.ProjectsFixtures.project_fixture(%{user: user, org: org_b})

      assert {:error, :forbidden} =
               Apis.create_api(%{
                 name: "Hack",
                 organization_id: org_a.id,
                 project_id: project_b.id,
                 user_id: user.id
               })
    end
  end

  describe "create_api/1" do
    test "creates API in draft status", %{user: user, org: org} do
      attrs = %{
        name: "My API",
        description: "A test API",
        template_type: "computation",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, %Api{} = api} = Apis.create_api(attrs)
      assert api.name == "My API"
      assert api.status == "draft"
      assert api.slug =~ ~r/^my-api-[a-z0-9]{6}$/
      assert api.organization_id == org.id
      assert api.user_id == user.id
    end

    test "returns error with invalid attrs" do
      assert {:error, %Ecto.Changeset{}} = Apis.create_api(%{})
    end

    test "rejects invalid template_type", %{user: user, org: org} do
      assert {:error, changeset} =
               Apis.create_api(%{
                 name: "Bad Template",
                 template_type: "invalid",
                 organization_id: org.id,
                 project_id: Blackboex.Projects.get_default_project(org.id).id,
                 user_id: user.id
               })

      assert errors_on(changeset).template_type
    end

    test "rejects invalid method", %{user: user, org: org} do
      assert {:error, changeset} =
               Apis.create_api(%{
                 name: "Bad Method",
                 method: "SEARCH",
                 organization_id: org.id,
                 project_id: Blackboex.Projects.get_default_project(org.id).id,
                 user_id: user.id
               })

      assert errors_on(changeset).method
    end

    test "rejects invalid status", %{user: user, org: org} do
      assert {:error, changeset} =
               Apis.create_api(%{
                 name: "Bad Status",
                 status: "pending",
                 organization_id: org.id,
                 project_id: Blackboex.Projects.get_default_project(org.id).id,
                 user_id: user.id
               })

      assert errors_on(changeset).status
    end

    test "slug is generated from name", %{user: user, org: org} do
      {:ok, api} =
        Apis.create_api(%{
          name: "Hello World API",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      assert api.slug =~ ~r/^hello-world-api-[a-z0-9]{6}$/
    end
  end

  # ---------------------------------------------------------------------------
  # get_api/2
  # ---------------------------------------------------------------------------

  describe "get_api/2" do
    test "returns API by id within org", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert %Api{id: id} = Apis.get_api(org.id, api.id)
      assert id == api.id
    end

    test "returns nil for non-existent API", %{org: org} do
      assert Apis.get_api(org.id, Ecto.UUID.generate()) == nil
    end

    test "returns nil for API in different org", %{org: org} do
      other_user = user_fixture()

      {:ok, %{organization: other_org}} =
        Blackboex.Organizations.create_organization(other_user, %{
          name: "Other Org #{System.unique_integer([:positive])}"
        })

      api = api_fixture(%{user: other_user, org: other_org})

      assert Apis.get_api(org.id, api.id) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # update_api/2
  # ---------------------------------------------------------------------------

  describe "update_api/2" do
    test "updates API fields", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:ok, updated} = Apis.update_api(api, %{name: "Updated API"})
      assert updated.name == "Updated API"
    end

    test "returns error for invalid update", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:error, %Ecto.Changeset{}} = Apis.update_api(api, %{name: ""})
    end

    test "updates status to compiled", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:ok, updated} = Apis.update_api(api, %{status: "compiled"})
      assert updated.status == "compiled"
    end

    test "updates api name after file upsert", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, updated} = Apis.update_api(api, %{name: "Updated Name"})
      assert updated.name == "Updated Name"
    end
  end

  # ---------------------------------------------------------------------------
  # files
  # ---------------------------------------------------------------------------

  describe "files" do
    test "upsert_files normalizes missing content on existing files", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      assert {:ok, [file]} =
               Apis.upsert_files(api, [
                 %{path: "/src/handler.ex", content: "initial", file_type: "source"}
               ])

      assert {:ok, [updated]} =
               Apis.upsert_files(
                 api,
                 [%{path: "/src/handler.ex", file_type: "source"}],
                 %{source: "chat_edit", message: "2 removed"}
               )

      assert updated.content == ""

      assert ["initial", ""] =
               ApiFileRevision
               |> Repo.all_by(api_file_id: file.id)
               |> Enum.sort_by(& &1.revision_number)
               |> Enum.map(& &1.content)
    end
  end

  # ---------------------------------------------------------------------------
  # delete_api/1
  # ---------------------------------------------------------------------------

  describe "delete_api/1" do
    test "deletes a draft API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:ok, %Api{}} = Apis.delete_api(api)
      assert Apis.get_api(org.id, api.id) == nil
    end

    @tag :capture_log
    test "deletes a compiled API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "compiled"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, %Api{}} = Apis.delete_api(api)
      assert Apis.get_api(org.id, api.id) == nil
    end

    @tag :capture_log
    test "deletes a published API (unregisters from registry)", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "published"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, %Api{}} = Apis.delete_api(api)
      assert Apis.get_api(org.id, api.id) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # publishing fields
  # ---------------------------------------------------------------------------

  describe "publishing fields" do
    test "is private and needs a key by default", %{user: user, org: org} do
      {:ok, api} =
        Apis.create_api(%{
          name: "My API",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      assert api.visibility == "private"
      assert api.requires_auth == true
    end

    test "accepts visibility and requires_auth in changeset", %{user: user, org: org} do
      {:ok, api} =
        Apis.create_api(%{
          name: "Public API",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id,
          visibility: "public",
          requires_auth: false
        })

      assert api.visibility == "public"
      assert api.requires_auth == false
    end

    test "rejects invalid visibility", %{user: user, org: org} do
      assert {:error, changeset} =
               Apis.create_api(%{
                 name: "Bad API",
                 organization_id: org.id,
                 project_id: Blackboex.Projects.get_default_project(org.id).id,
                 user_id: user.id,
                 visibility: "unlisted"
               })

      assert errors_on(changeset).visibility
    end
  end

  # ---------------------------------------------------------------------------
  # publish/2
  # ---------------------------------------------------------------------------

  describe "publish/2" do
    @tag :capture_log
    test "publishes a compiled API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "compiled"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, published} = Apis.publish(api, org)
      assert published.status == "published"
    end

    @tag :capture_log
    test "rejects publishing a draft API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:error, :not_compiled} = Apis.publish(api, org)
    end

    @tag :capture_log
    test "rejects publishing an already published API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "published"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:error, :not_compiled} = Apis.publish(api, org)
    end

    @tag :capture_log
    test "rejects publishing API with wrong organization", %{user: user, org: org} do
      other_user = user_fixture()

      {:ok, %{organization: other_org}} =
        Blackboex.Organizations.create_organization(other_user, %{
          name: "Other Org #{System.unique_integer([:positive])}"
        })

      api = api_fixture(%{user: user, org: org, status: "compiled"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:error, :org_mismatch} = Apis.publish(api, other_org)
    end

    @tag :capture_log
    test "publish then unpublish cycle works", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "compiled"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, published} = Apis.publish(api, org)
      assert published.status == "published"

      assert {:ok, unpublished} = Apis.unpublish(published)
      assert unpublished.status == "compiled"

      assert {:error, :not_published} = Apis.unpublish(unpublished)
    end
  end

  # ---------------------------------------------------------------------------
  # unpublish/1
  # ---------------------------------------------------------------------------

  describe "unpublish/1" do
    @tag :capture_log
    test "unpublishes a published API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "published"})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, unpublished} = Apis.unpublish(api)
      assert unpublished.status == "compiled"
    end

    @tag :capture_log
    test "rejects unpublishing a non-published API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:error, :not_published} = Apis.unpublish(api)
    end

    @tag :capture_log
    test "rejects unpublishing a compiled (non-published) API", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "compiled"})
      assert {:error, :not_published} = Apis.unpublish(api)
    end
  end

  # ---------------------------------------------------------------------------
  # create_version/2
  # ---------------------------------------------------------------------------

  describe "create_version/2" do
    test "creates first version with version_number 1", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      assert {:ok, %ApiVersion{} = v} =
               Apis.create_version(api, %{
                 source: "manual_edit"
               })

      assert v.version_number == 1
      assert v.source == "manual_edit"
      assert v.api_id == api.id
    end

    test "increments version_number on subsequent saves", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      {:ok, v1} = Apis.create_version(api, %{source: "manual_edit"})

      # reload api
      api = Apis.get_api(org.id, api.id)

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: %{ok: true}", file_type: "source"}
      ])

      {:ok, v2} = Apis.create_version(api, %{source: "generation"})

      assert v1.version_number == 1
      assert v2.version_number == 2
    end

    test "second version has a diff_summary", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "old code", file_type: "source"}
      ])

      {:ok, _v1} = Apis.create_version(api, %{source: "manual_edit"})
      api = Apis.get_api(org.id, api.id)

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "new code completely different", file_type: "source"}
      ])

      {:ok, v2} = Apis.create_version(api, %{source: "generation"})

      assert v2.diff_summary != nil
    end

    test "first version has nil diff_summary (no prior version)", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      {:ok, v1} = Apis.create_version(api, %{source: "manual_edit"})

      assert v1.diff_summary == nil
    end

    test "stores file snapshots in version", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: p", file_type: "source"}
      ])

      {:ok, v} = Apis.create_version(api, %{source: "manual_edit"})

      assert is_list(v.file_snapshots)
    end

    test "file snapshots capture current file content", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(p), do: :updated", file_type: "source"}
      ])

      {:ok, _v} = Apis.create_version(api, %{source: "manual_edit"})

      file = Apis.get_file(api.id, "/src/handler.ex")
      assert file.content == "def handle(p), do: :updated"
    end

    test "returns error for missing required fields", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert {:error, _} = Apis.create_version(api, %{})
    end

    test "returns error for invalid source", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      assert {:error, _} =
               Apis.create_version(api, %{source: "invalid_src"})
    end
  end

  # ---------------------------------------------------------------------------
  # list_versions/1
  # ---------------------------------------------------------------------------

  describe "list_versions/1" do
    test "returns empty list when no versions", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert Apis.list_versions(api.id) == []
    end

    test "returns versions in descending order", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      Apis.upsert_files(api, [%{path: "/src/handler.ex", content: "v1", file_type: "source"}])
      {:ok, _v1} = Apis.create_version(api, %{source: "manual_edit"})
      api = Apis.get_api(org.id, api.id)
      Apis.upsert_files(api, [%{path: "/src/handler.ex", content: "v2", file_type: "source"}])
      {:ok, _v2} = Apis.create_version(api, %{source: "generation"})

      versions = Apis.list_versions(api.id)
      assert length(versions) == 2
      [first | _] = versions
      assert first.version_number == 2
    end
  end

  # ---------------------------------------------------------------------------
  # get_version/2
  # ---------------------------------------------------------------------------

  describe "get_version/2" do
    test "returns version by api_id and version_number", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})

      Apis.upsert_files(api, [%{path: "/src/handler.ex", content: "v1 code", file_type: "source"}])

      {:ok, v1} = Apis.create_version(api, %{source: "manual_edit"})

      assert %ApiVersion{version_number: 1} = Apis.get_version(api.id, 1)
      assert v1.id == Apis.get_version(api.id, 1).id
    end

    test "returns nil for non-existent version", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org})
      assert Apis.get_version(api.id, 99) == nil
    end
  end

  # ---------------------------------------------------------------------------
  # create_api_from_template/2
  # ---------------------------------------------------------------------------

  describe "create_api_from_template/2" do
    test "creates API with status compiled", %{user: user, org: org} do
      attrs = %{
        name: "Shipping API",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, api} = Apis.create_api_from_template(attrs, "shipping-quote")
      assert api.status == "compiled"
    end

    test "saves template_id on the API", %{user: user, org: org} do
      attrs = %{
        name: "Shipping API",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, api} = Apis.create_api_from_template(attrs, "shipping-quote")
      assert api.template_id == "shipping-quote"
    end

    test "generation_status is nil (no LLM pipeline triggered)", %{user: user, org: org} do
      attrs = %{
        name: "Shipping API",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, api} = Apis.create_api_from_template(attrs, "shipping-quote")
      assert api.generation_status == nil
    end

    test "creates 6 files with template content", %{user: user, org: org} do
      attrs = %{
        name: "Shipping API",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, api} = Apis.create_api_from_template(attrs, "shipping-quote")

      files = Apis.list_files(api.id)
      paths = Enum.map(files, & &1.path) |> MapSet.new()

      assert MapSet.member?(paths, "/src/handler.ex")
      assert MapSet.member?(paths, "/src/helpers.ex")
      assert MapSet.member?(paths, "/src/request_schema.ex")
      assert MapSet.member?(paths, "/src/response_schema.ex")
      assert MapSet.member?(paths, "/test/handler_test.ex")
      assert MapSet.member?(paths, "/README.md")
      assert length(files) == 6
    end

    test "fills param_schema, example_request, example_response, validation_report", %{
      user: user,
      org: org
    } do
      attrs = %{
        name: "Shipping API",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, api} = Apis.create_api_from_template(attrs, "shipping-quote")

      assert is_map(api.param_schema) and map_size(api.param_schema) > 0
      assert is_map(api.example_request) and map_size(api.example_request) > 0
      assert is_map(api.example_response) and map_size(api.example_response) > 0
      assert is_map(api.validation_report) and api.validation_report["overall"] == "pass"
    end

    test "sets method from template", %{user: user, org: org} do
      attrs = %{
        name: "Shipping API",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:ok, api} = Apis.create_api_from_template(attrs, "shipping-quote")
      assert api.method == "POST"
    end

    test "returns error for unknown template", %{user: user, org: org} do
      attrs = %{
        name: "Unknown",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      }

      assert {:error, :template_not_found} =
               Apis.create_api_from_template(attrs, "does-not-exist")
    end

    test "returns changeset error for invalid attrs" do
      assert {:error, %Ecto.Changeset{}} = Apis.create_api_from_template(%{}, "shipping-quote")
    end
  end

  # ---------------------------------------------------------------------------
  # published_version/1
  # ---------------------------------------------------------------------------

  describe "published_version/1" do
    test "is the last one, only while the API is published", %{user: user, org: org} do
      api = api_fixture(%{user: user, org: org, status: "compiled"})
      assert Apis.published_version(api) == nil

      {:ok, api} = Apis.publish(api, org)

      assert %ApiVersion{source: "publish", compilation_status: "success", version_label: label} =
               Apis.published_version(api)

      assert label =~ "prod-"

      {:ok, api} = Apis.unpublish(api)
      assert Apis.published_version(api) == nil
    end
  end
end
