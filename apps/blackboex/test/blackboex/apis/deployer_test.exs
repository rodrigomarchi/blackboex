defmodule Blackboex.Apis.DeployerTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.Apis
  alias Blackboex.Apis.Deployer
  alias Blackboex.Apis.Registry

  @valid_source_code """
  def handle(params) do
    %{status: 200, body: %{result: "ok"}}
  end
  """

  setup do
    {user, org} = user_and_org_fixture()

    {:ok, api} =
      Apis.create_api(%{
        name: "Deploy API",
        status: "published",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    Apis.upsert_files(api, [
      %{path: "/src/handler.ex", content: @valid_source_code, file_type: "source"}
    ])

    Registry.clear()
    on_exit(fn -> Registry.clear() end)

    %{user: user, org: org, api: api}
  end

  describe "deploy/2" do
    test "compiles and registers a published API", %{api: api, org: org} do
      assert {:ok, _api} = Deployer.deploy(api, org)
      assert {:ok, _module, _metadata} = Registry.lookup(api.id)
    end

    test "rejects deploying a non-published API", %{org: org, user: user} do
      {:ok, draft_api} =
        Apis.create_api(%{
          name: "Draft",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      assert {:error, :not_published} = Deployer.deploy(draft_api, org)
    end

    test "fails deployment with invalid source code", %{api: api, org: org} do
      # Overwrite the file with invalid code
      Apis.upsert_files(api, [
        %{
          path: "/src/handler.ex",
          content: "def handle(params do end end end",
          file_type: "source"
        }
      ])

      assert {:error, _} = Deployer.deploy(api, org)
    end
  end
end
