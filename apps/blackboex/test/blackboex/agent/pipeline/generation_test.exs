defmodule Blackboex.Agent.Pipeline.GenerationTest do
  use Blackboex.DataCase, async: false

  import ExUnit.CaptureIO
  import Mox

  alias Blackboex.Agent.Pipeline.Generation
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
        name: "generation-test-api",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    %{api: api, org: org, user: user}
  end

  describe "step_generate_test_files/5" do
    test "validates generated tests against all multi-file source modules", ctx do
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

      test_code = """
      ```elixir
      defmodule HandlerTest do
        use ExUnit.Case, async: false

        test "uses request schema and helpers" do
          assert Handler.handle(%{"x" => 4}) == %{result: 8}
          assert Handler.Request.changeset(%{"x" => 4}).valid?
          assert Handler.Helpers.double(3) == 6
        end
      end
      ```
      """

      Blackboex.LLM.ClientMock
      |> expect(:generate_text, fn _prompt, _opts ->
        {:ok, %{content: test_code, usage: %{input_tokens: 10, output_tokens: 20}}}
      end)

      llm_ctx =
        {Blackboex.LLM.ClientMock,
         [project_id: ctx.api.project_id, organization_id: ctx.org.id, user_id: ctx.user.id]}

      test_pid = self()

      stderr =
        capture_io(:stderr, fn ->
          result =
            Generation.step_generate_test_files(
              ctx.api,
              source_files,
              llm_ctx,
              fn _event ->
                :ok
              end,
              nil
            )

          send(test_pid, {:generation_result, result})
        end)

      assert_received {:generation_result,
                       {:ok,
                        [%{path: "/test/handler_test.ex", content: generated, file_type: "test"}]}}

      assert generated =~ "Handler.Request"
      assert generated =~ "Handler.Helpers"
      refute stderr =~ "Request.changeset/1 is undefined"
      refute stderr =~ "Helpers.double/1 is undefined"
    end
  end
end
