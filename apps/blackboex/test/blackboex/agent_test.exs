defmodule Blackboex.AgentTest do
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :unit

  alias Blackboex.Agent
  alias Blackboex.Agent.KickoffWorker

  setup [:create_user_and_org]

  setup %{user: user, org: org, project: project} do
    api = api_fixture(%{user: user, org: org, project: project})
    scope = %{user: user, organization: org}

    %{api: api, scope: scope}
  end

  describe "start_generation/3" do
    test "rejects non-binary messages with a stable error", %{api: api, scope: scope} do
      assert {:error, :invalid_message} = Agent.start_generation(api, scope, nil)
      refute_enqueued(worker: KickoffWorker)
    end

    test "rejects blank messages", %{api: api, scope: scope} do
      assert {:error, :empty_message} = Agent.start_generation(api, scope, " \n\t ")
      refute_enqueued(worker: KickoffWorker)
    end

    test "rejects messages above the shared limit", %{api: api, scope: scope} do
      assert {:error, :message_too_long} =
               Agent.start_generation(api, scope, String.duplicate("a", 10_001))

      refute_enqueued(worker: KickoffWorker)
    end

    test "rejects APIs outside the scope organization", %{user: user, api: api, scope: scope} do
      other_org = org_fixture(%{user: user})
      other_api = api_fixture(%{user: user, org: other_org})

      assert {:error, :unauthorized} = Agent.start_generation(other_api, scope, "generate")

      refute_enqueued(worker: KickoffWorker, args: %{"api_id" => other_api.id})
      refute_enqueued(worker: KickoffWorker, args: %{"api_id" => api.id})
    end

    test "maps a concurrent generation conflict to :agent_busy", %{api: api, scope: scope} do
      assert {:ok, _api_id} = Agent.start_generation(api, scope, "first")
      assert {:error, :agent_busy} = Agent.start_generation(api, scope, "second")
    end
  end

  describe "start_edit/3" do
    test "rejects non-binary edit messages with a stable error", %{api: api, scope: scope} do
      assert {:error, :invalid_message} = Agent.start_edit(api, scope, %{"text" => "edit"})
      refute_enqueued(worker: KickoffWorker)
    end

    test "trims messages before enqueueing", %{user: user, api: api, scope: scope} do
      assert {:ok, _api_id} = Agent.start_edit(api, scope, "  improve it  ")

      assert_enqueued(
        worker: KickoffWorker,
        args: %{
          "api_id" => api.id,
          "user_id" => user.id,
          "run_type" => "edit",
          "trigger_message" => "improve it"
        }
      )
    end

    test "maps a concurrent edit conflict to :agent_busy", %{api: api, scope: scope} do
      assert {:ok, _api_id} = Agent.start_edit(api, scope, "first")
      assert {:error, :agent_busy} = Agent.start_edit(api, scope, "second")
    end

    test "does not serialize current files into edit job args", %{api: api, scope: scope} do
      default_files_fixture(api)

      assert {:ok, _api_id} = Agent.start_edit(api, scope, "change behavior")
      assert [%Oban.Job{args: args}] = all_enqueued(worker: KickoffWorker)

      assert args["api_id"] == api.id
      assert args["run_type"] == "edit"
      assert args["trigger_message"] == "change behavior"
      refute Map.has_key?(args, "current_files")
    end
  end
end
