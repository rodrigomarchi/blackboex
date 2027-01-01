defmodule Blackboex.LLM.PromptExamplesTest do
  @moduledoc "The model copies the examples of the prompts, so each one must pass the checks of its answer."

  use Blackboex.DataCase, async: true

  alias Blackboex.CodeGen
  alias Blackboex.FlowAgent.Prompts.Examples
  alias Blackboex.FlowExecutor.Check
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.Templates
  alias Blackboex.Testing.TestRunner

  @moduletag :integration

  setup [:create_user_and_org, :create_api]

  defp blocks(text, fence, language) do
    ~r/^#{fence}#{language}\n(.*?)^#{fence}$/ms
    |> Regex.scan(text, capture: :all_but_first)
    |> List.flatten()
  end

  defp handler(code), do: [%{path: "/src/handler.ex", content: code}]

  for type <- [:computation, :crud, :webhook] do
    test "the template #{type}", %{api: api} do
      [code] = unquote(type) |> Templates.get() |> blocks("```", "elixir")
      api = %{api | template_type: to_string(unquote(type))}
      assert CodeGen.check_files(api, handler(code)) == :ok
    end
  end

  test "the API with many files", %{api: api} do
    guide = Templates.get_multi_file_guide()

    paths =
      ~r/\*\*File: (\S+)\*\*/ |> Regex.scan(guide, capture: :all_but_first) |> List.flatten()

    files = Enum.zip_with(paths, blocks(guide, "```", "elixir"), &%{path: &1, content: &2})

    assert length(files) == 4
    assert CodeGen.check_files(api, files) == :ok
  end

  test "the schemas inside other schemas", %{api: api} do
    nested = PromptFragments.schema_rules() |> blocks("```", "elixir") |> List.last()

    response = """
    defmodule Response do
      use Blackboex.Schema

      embedded_schema do
        field :year, :integer
      end
    end
    """

    handle = """
    def handle(params) do
      changeset = Request.changeset(params)
      if changeset.valid?, do: %{year: 1}, else: %{details: validation_errors(changeset)}
    end
    """

    assert CodeGen.check_files(api, handler(Enum.join([nested, response, handle], "\n"))) == :ok
  end

  test "a handler that begins with a module and ends with a function also runs in the tests" do
    [code] = :computation |> Templates.get() |> blocks("```", "elixir")

    tests = """
    defmodule GeneratedAPITest do
      use ExUnit.Case

      test "adds" do
        assert Handler.handle(%{"x" => 1, "y" => 2}).result == 3
        assert Request.changeset(%{"x" => 1, "y" => 2}).valid?
        assert Handler.Request.changeset(%{}).valid? == false
      end
    end
    """

    assert {:ok, [%{status: "passed"}]} =
             TestRunner.run_files([%{path: "/test/t.ex", content: tests}], handler(code))
  end

  test "the flows" do
    flows = blocks(Examples.few_shot_json(), "~~~", "json")
    assert length(flows) == 4

    for json <- flows do
      definition = Jason.decode!(json)

      assert definition |> Check.run() |> without_targets() == :ok,
             get_in(definition, ["nodes", Access.at(0), "data", "name"])
    end
  end

  # An example cannot have the id of a flow that a project has
  defp without_targets({:error, reason}), do: if(reason =~ "flow_id", do: :ok, else: reason)
  defp without_targets(:ok), do: :ok
end
