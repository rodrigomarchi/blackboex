defmodule Blackboex.Agent.Pipeline.ValidationTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.Agent.Pipeline.Validation

  @moduletag :unit
  @moduletag :capture_log

  setup do
    {user, org} = user_and_org_fixture()

    api = api_fixture(%{user: user, org: org, name: "validation-test-api"})

    %{api: api}
  end

  describe "step_run_and_fix_test_files/6" do
    test "runs multi-file tests with helper modules available", %{api: api} do
      source_files = source_files_with_helpers()

      test_files = [
        %{
          path: "/test/handler_test.ex",
          content: """
          defmodule HandlerTest do
            use ExUnit.Case, async: false

            test "uses request schema and helpers" do
              assert Handler.handle(%{"x" => 4}) == %{result: 8}
            end
          end
          """,
          file_type: "test"
        }
      ]

      assert {:ok, ^source_files, [%{path: "/test/handler_test.ex", file_type: "test"}]} =
               Validation.step_run_and_fix_test_files(
                 api,
                 source_files,
                 test_files,
                 %{},
                 fn event ->
                   send(self(), event)
                 end,
                 nil
               )

      assert_received {:step_completed, %{step: :running_tests, success: true}}
    end
  end
end
