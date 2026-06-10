defmodule Blackboex.Agent.Pipeline.ValidationTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.Agent.Pipeline.Validation
  alias Blackboex.Apis
  alias Blackboex.LLM.CircuitBreaker

  @moduletag :unit
  @moduletag :capture_log

  setup do
    CircuitBreaker.reset(:anthropic)
    on_exit(fn -> CircuitBreaker.reset(:anthropic) end)

    {user, org} = user_and_org_fixture()

    {:ok, api} =
      Apis.create_api(%{
        name: "validation-test-api",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    %{api: api}
  end

  describe "step_run_and_fix_test_files/6" do
    test "runs multi-file tests with helper modules available", %{api: api} do
      source_files = [
        %{
          path: "/src/handler.ex",
          content: """
          def handle(params) do
            changeset = Request.changeset(params)

            if changeset.valid? do
              %{result: Helpers.double(params["x"])}
            else
              %{error: "invalid"}
            end
          end
          """,
          file_type: "source"
        },
        %{
          path: "/src/request_schema.ex",
          content: """
          defmodule Request do
            use Blackboex.Schema

            embedded_schema do
              field :x, :integer
            end

            def changeset(params) do
              %__MODULE__{}
              |> cast(params, [:x])
              |> validate_required([:x])
            end
          end
          """,
          file_type: "source"
        },
        %{
          path: "/src/helpers.ex",
          content: """
          defmodule Helpers do
            def double(value), do: value * 2
          end
          """,
          file_type: "source"
        }
      ]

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

      assert {:ok, [%{path: "/test/handler_test.ex", file_type: "test"}]} =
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
