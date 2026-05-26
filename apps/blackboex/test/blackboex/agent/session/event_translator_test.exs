defmodule Blackboex.Agent.Session.EventTranslatorTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit

  alias Blackboex.Agent.Session.EventTranslator
  alias Blackboex.Apis

  setup do
    {user, org} = user_and_org_fixture()
    project = Blackboex.Projects.get_default_project(org.id)
    api = api_fixture(%{user: user, org: org, project: project})
    conversation = conversation_fixture(api.id, org.id, project.id)

    run =
      run_fixture(%{
        conversation_id: conversation.id,
        api_id: api.id,
        user_id: user.id,
        organization_id: org.id,
        project_id: project.id,
        run_type: "edit",
        trigger_message: "Stream an edit"
      })

    on_exit(fn ->
      Process.delete(:stream_buffer)
      Process.delete(:current_streaming_file)
      Process.delete(:current_streaming_content)
    end)

    %{api: api, conversation: conversation, org: org, run: run, user: user}
  end

  describe "translate_pipeline_event/5 planning_files" do
    test "broadcasts manifest readiness without creating placeholder ApiFiles", %{
      api: api,
      conversation: conversation,
      org: org,
      run: run
    } do
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{run.id}")

      manifest = [
        %{"path" => "/src/planned_helper.ex", "purpose" => "helper"},
        %{"path" => "/test/planned_helper_test.ex", "purpose" => "tests"}
      ]

      assert :ok =
               EventTranslator.translate_pipeline_event(
                 {:step_completed, %{step: :planning_files, manifest: manifest}},
                 run.id,
                 conversation.id,
                 api.id,
                 org.id
               )

      assert_receive {:manifest_ready, %{manifest: ^manifest, run_id: run_id}}
      assert run_id == run.id
      assert Apis.get_file(api.id, "/src/planned_helper.ex") == nil
      assert Apis.get_file(api.id, "/test/planned_helper_test.ex") == nil
    end
  end

  describe "translate_pipeline_event/5 validation metadata" do
    test "does not write edit validation results onto the live API", %{
      api: api,
      conversation: conversation,
      org: org,
      run: run
    } do
      assert :ok =
               EventTranslator.translate_pipeline_event(
                 {:step_completed, %{step: :compiling, success: true, content: "OK"}},
                 run.id,
                 conversation.id,
                 api.id,
                 org.id
               )

      assert Apis.get_api(org.id, api.id).validation_report == nil
    end
  end

  describe "translate_pipeline_event/5 file_completed" do
    test "broadcasts file start without saving accumulated previous file content", %{
      api: api,
      conversation: conversation,
      org: org,
      run: run
    } do
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{run.id}")

      Process.put(:current_streaming_file, "/src/previous.ex")
      Process.put(:current_streaming_content, "def previous, do: :saved_too_early")

      assert :ok =
               EventTranslator.translate_pipeline_event(
                 {:file_started, %{path: "/src/next.ex"}},
                 run.id,
                 conversation.id,
                 api.id,
                 org.id
               )

      assert_receive {:file_started, %{path: "/src/next.ex", run_id: run_id}}
      assert run_id == run.id
      assert Apis.get_file(api.id, "/src/previous.ex") == nil
      assert Process.get(:current_streaming_file) == "/src/next.ex"
      assert Process.get(:current_streaming_content) == ""
    end

    test "broadcasts file completion without creating a live ApiFile", %{
      api: api,
      conversation: conversation,
      org: org,
      run: run
    } do
      Phoenix.PubSub.subscribe(Blackboex.PubSub, "run:#{run.id}")

      Process.put(:current_streaming_file, "/src/generated.ex")
      Process.put(:current_streaming_content, "def helper, do: :generated")

      assert :ok =
               EventTranslator.translate_pipeline_event(
                 {:file_completed, %{path: "/src/generated.ex"}},
                 run.id,
                 conversation.id,
                 api.id,
                 org.id
               )

      assert_receive {:file_completed, %{path: "/src/generated.ex", run_id: run_id}}
      assert run_id == run.id
      assert Apis.get_file(api.id, "/src/generated.ex") == nil
    end

    test "does not update an existing live ApiFile from accumulated stream content", %{
      api: api,
      conversation: conversation,
      org: org,
      run: run,
      user: user
    } do
      original_code = "def handle(_params), do: %{version: 1}"

      api_file_fixture(%{
        api: api,
        path: "/src/handler.ex",
        content: original_code,
        file_type: "source",
        created_by_id: user.id
      })

      Process.put(:current_streaming_file, "/src/handler.ex")
      Process.put(:current_streaming_content, "def handle(_params), do: %{version: 2}")

      assert :ok =
               EventTranslator.translate_pipeline_event(
                 {:file_completed, %{path: "/src/handler.ex"}},
                 run.id,
                 conversation.id,
                 api.id,
                 org.id
               )

      assert Apis.get_file(api.id, "/src/handler.ex").content == original_code
    end
  end
end
