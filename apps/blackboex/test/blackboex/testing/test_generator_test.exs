defmodule Blackboex.Testing.TestGeneratorTest do
  use Blackboex.DataCase, async: false

  @moduletag :unit
  @moduletag :capture_log

  import Mox

  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Usage
  alias Blackboex.Testing.TestGenerator

  setup [:create_user_and_org, :api]

  @files [%{path: "/src/handler.ex", content: ~S|def handle(%{"n" => n}), do: double(n)
defp double(n), do: %{result: n * 2}|}]

  defp tests(body) do
    """
    defmodule HandlerTest do
      use ExUnit.Case

      test "doubles" do
        #{body}
      end
    end
    """
  end

  defp fenced(code), do: "Here:\n```elixir\n#{code}```"

  # The answers of the model, in order. Each prompt comes to the test
  defp answers(answers) do
    for answer <- answers do
      expect(ClientMock, :stream_text, fn prompt, opts ->
        send(self(), {:prompt, prompt, opts})
        answer(answer)
      end)
    end
  end

  defp answer(text) when is_binary(text),
    do: {:ok, %{content: text, usage: %{input_tokens: 20, output_tokens: 30, total_cost: 0.05}}}

  defp answer(error), do: error

  defp generate(ctx, opts \\ []),
    do: TestGenerator.generate(ctx.api, [source_files: @files] ++ opts)

  @good "assert Handler.handle(%{\"n\" => 2}) == %{result: 4}"

  test "writes tests, and records what they cost", ctx do
    answers([fenced(tests(@good))])
    assert {:ok, code} = generate(ctx)
    assert code =~ "defmodule HandlerTest"
    assert_received {:prompt, prompt, _opts}
    assert prompt =~ "n * 2"

    usage = Repo.get_by!(Usage, operation: "test_generator", project_id: ctx.api.project_id)
    assert usage.cost_micros == 50_000
  end

  test "the model sees the tests and the tables of the person", ctx do
    answers([fenced(tests(@good))])
    generate(ctx, current_tests: "# my tests", project_tables: "the table of orders")
    assert_received {:prompt, prompt, opts}
    assert prompt =~ "# my tests"
    assert prompt =~ "the table of orders"
    refute Keyword.has_key?(opts, :project_tables)
  end

  test "the model corrects tests that cannot run, and hears why", ctx do
    for {wrong, problem} <- [
          {"no tests today", "There is no ```elixir block"},
          {"```elixir\ndefmodule HandlerTest do", "does not end"},
          {fenced(tests("assert 1 ==")), "HandlerTest"},
          {fenced(tests("assert handle(%{})")), "Call Handler.handle/1 as Handler.handle(...)"},
          {fenced(tests("assert double(2)")), "Do not call private handler helper double/1"},
          {fenced(tests("assert Handler.handle(unknown)")), "unknown"}
        ] do
      answers([wrong, fenced(tests(@good))])
      assert {:ok, _code} = generate(ctx)
      assert_received {:prompt, _first, _opts}
      assert_received {:prompt, again, _opts}
      assert again =~ problem, "#{problem} is not in: #{again}"
    end
  end

  test "tests that run and fail are for whoever asked", ctx do
    answers([fenced(tests("assert 1 == 2"))])
    assert {:ok, _code} = generate(ctx)
  end

  test "after three corrections it says what is wrong", ctx do
    answers(List.duplicate(fenced(tests("assert 1 ==")), 4))
    assert {:error, "The AI did not write tests that run" <> _} = generate(ctx)
  end

  test "a failure of the provider is not corrected", ctx do
    answers([{:error, :timeout}])
    assert {:error, "The AI provider took too long to answer"} = generate(ctx)
  end

  test "sends the text while the model writes it", ctx do
    expect(ClientMock, :stream_text, fn _prompt, _opts ->
      {:ok, stream_response_fixture(fenced(tests(@good)), %{input_tokens: 1, output_tokens: 1})}
    end)

    assert {:ok, _code} = generate(ctx, token_callback: &send(self(), {:token, &1}))
    assert_received {:token, _text}
  end

  defp api(ctx), do: %{api: test_api(ctx)}

  defp test_api(ctx, attrs \\ %{}) do
    api_fixture(
      Map.merge(
        %{
          user: ctx.user,
          org: ctx.org,
          name: "Calculator",
          description: "A calculator API",
          template_type: "computation",
          method: "POST",
          status: "published",
          visibility: "public",
          requires_auth: false,
          param_schema: %{"number" => "integer"},
          example_request: %{"number" => 42},
          example_response: %{"result" => 84}
        },
        Map.new(attrs)
      )
    )
  end
end
