defmodule Blackboex.Agent.CodePipelineTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.Apis
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Usage
  alias Blackboex.Projects

  @moduletag :unit
  @moduletag :capture_log

  @handler "/src/handler.ex"
  @helpers "/src/helpers.ex"
  @test_file "/test/handler_test.ex"

  @example %{name: "doubles", input: %{x: 4}, expected: %{result: 8}}
  @good "def double(value), do: value * 2"
  @wrong "def double(value), do: value * 3"
  @broken "def double(value), do: String.to_atom(value)"

  setup do
    {user, org} = user_and_org_fixture()
    %{api: api_fixture(%{user: user, org: org}), user: user, org: org}
  end

  # ── The provider of the tests ──────────────────────────────────

  # Answers each step with what the test says, or with code that works. An answer is a text,
  # `{:error, reason}`, or a list with one for each time that the step asks.
  defp stub_llm(answers \\ %{}) do
    stub(ClientMock, :stream_text, fn messages, opts ->
      step = step(opts[:system])
      asked = asked(step)
      Process.put({:asked, step}, asked + 1)
      send(self(), {:asked, step, text(messages), opts})

      answer =
        answers |> Map.get_lazy(step, fn -> default(step) end) |> List.wrap() |> pick(asked)

      with text when is_binary(text) <- answer do
        usage = %{input_tokens: 10, output_tokens: 20, total_cost: 0.01}
        {:ok, stream_response_fixture(text, usage)}
      end
    end)
  end

  defp text(prompt) when is_binary(prompt), do: prompt

  defp text(messages),
    do:
      Enum.map_join(messages, "\n", fn m ->
        "[#{m.role}] " <> Enum.map_join(m.content, & &1.text)
      end)

  defp pick(answers, asked), do: Enum.at(answers, asked) || List.last(answers)
  defp asked(step), do: Process.get({:asked, step}, 0)

  defp step(system) do
    cond do
      system =~ "You write examples" -> :examples
      system =~ "You build" -> :build
      system =~ "You decide" -> :judge
      system =~ "You write the README" -> :docs
    end
  end

  defp default(:examples), do: examples([@example])
  defp default(:build), do: whole(files(@good))
  defp default(:docs), do: "# Doubles a number"

  defp examples(examples, assumptions \\ []),
    do: Jason.encode!(%{assumptions: assumptions, examples: examples})

  defp verdict(verdict), do: Jason.encode!(%{verdicts: [verdict]})

  defp files(double) do
    Enum.map(source_files_with_helpers(), fn
      %{path: @helpers} = file -> %{file | content: "defmodule Helpers do\n  #{double}\nend\n"}
      file -> file
    end)
  end

  defp whole(files),
    do: Enum.map_join(files, "\n", &"<<<< #{&1.path}\n```elixir\n#{&1.content}```\n")

  defp edit(path, search, replace),
    do: "<<<< #{path}\n<<<<<<< SEARCH\n#{search}\n=======\n#{replace}\n>>>>>>> REPLACE\n"

  defp dispute(name), do: "<<<< DISPUTE #{name}\nThe request says something else.\n"

  defp build(ctx, opts \\ [], source \\ [], tests \\ []) do
    test = self()
    opts = Keyword.merge([broadcast_fn: &send(test, {:event, &1})], opts)
    CodePipeline.run(ctx.api, "Double a number", source, tests, opts)
  end

  defp events do
    receive do
      {:event, event} -> [event | events()]
    after
      0 -> []
    end
  end

  defp started, do: for({:step_started, %{step: step}} <- events(), do: step)
  defp content(files, path), do: Enum.find(files, &(&1.path == path)).content

  # ── The way that works ─────────────────────────────────────────

  test "a question costs one call, and changes nothing", ctx do
    stub_llm(%{examples: ~s({"answer": "It is **8**."})})

    assert build(ctx, [], files(@good)) == {:ok, %{kind: :explain, summary: "It is **8**."}}
    assert Enum.map([:examples, :build, :docs], &asked/1) == [1, 0, 0]
  end

  test "three calls give the files, the examples as tests, and the docs", ctx do
    stub_llm(%{examples: examples([@example], ["Only whole numbers"])})

    assert {:ok, result} = build(ctx)
    refute Map.has_key?(result, :partial)
    assert result.code == content(result.files, @handler)
    assert [%{path: @test_file, content: tests}] = result.test_files
    assert tests =~ ~s|Handler.handle(%{"x" => 4})|
    assert "# Doubles a number\n\n## Examples\n\n" <> shown = result.documentation_md
    assert shown =~ ~s("x": 4)

    assert result.sample == %{
             example_request: %{"x" => 4},
             example_response: %{"result" => 8}
           }

    assert result.summary =~ "1 example passes"
    assert result.summary =~ "Only whole numbers"
    assert Enum.map([:examples, :build, :judge, :docs], &asked/1) == [1, 1, 0, 1]

    assert started() ==
             [
               :understanding,
               :generating_code,
               :compiling,
               :linting,
               :running_tests,
               :generating_docs
             ]
  end

  test "who writes the examples sees no new code, and who builds sees the examples", ctx do
    stub_llm()
    build(ctx)
    assert_received {:asked, :examples, prompt, _opts}
    assert prompt =~ "Double a number"
    assert_received {:asked, :build, prompt, _opts}
    assert prompt =~ "Double a number"
    assert prompt =~ "doubles"
    assert prompt =~ ~s("result")
  end

  test "both know the tables of the project and the conversation", ctx do
    stub_llm()
    table = table_fixture(%{project: Projects.get_project(ctx.org.id, ctx.api.project_id)})
    build(ctx, history: [%{role: "user", content: "Call it Zebra"}])

    for step <- [:examples, :build] do
      assert_received {:asked, ^step, prompt, opts}
      assert prompt =~ ~s(slug "#{table.slug}")
      assert prompt =~ "Call it Zebra"
      refute Keyword.has_key?(opts, :project_tables)
    end
  end

  test "examples that cannot be read are asked again, and the model hears why", ctx do
    stub_llm(%{examples: ["Sure!", examples([@example])]})
    assert {:ok, _result} = build(ctx)
    assert_received {:asked, :examples, _first, _opts}
    assert_received {:asked, :examples, second, _opts}
    assert second =~ "[assistant] Sure!"
    assert second =~ "not valid JSON"
  end

  test "examples that are never good stop the run, with no code written", ctx do
    stub_llm(%{examples: "no"})
    assert {:error, reason} = build(ctx)
    assert reason =~ "could not correct it"
    assert asked(:examples) == 3
    assert asked(:build) == 0
  end

  test "docs that fail do not stop the run", ctx do
    stub_llm(%{docs: {:error, "down"}})
    assert {:ok, %{documentation_md: nil} = result} = build(ctx)
    refute Map.has_key?(result, :partial)
  end

  test "an API without a project has no integration", ctx do
    assert {:error, :not_configured} = build(put_in(ctx.api.project_id, nil))
  end

  # ── Files that exist ───────────────────────────────────────────

  test "a change keeps the other files, and the tests of the person also run", ctx do
    source = files(@wrong)
    tests = default_tests("8")
    stub_llm(%{build: edit(@helpers, "value * 3", "value * 2")})

    assert {:ok, result} = build(ctx, [], source, tests)
    refute Map.has_key?(result, :partial)
    assert content(result.files, @handler) == content(source, @handler)
    assert content(result.files, @helpers) =~ "value * 2"
    assert [^tests, [%{path: "/test/examples_test.ex"}]] = Enum.chunk_every(result.test_files, 1)

    assert_received {:asked, :examples, prompt, _opts}
    assert prompt =~ "value * 3"
  end

  test "a test of the person that fails is not hidden", ctx do
    stub_llm(%{build: whole(files(@good))})
    assert {:ok, %{partial: true}} = build(ctx, [], files(@wrong), default_tests("999"))
    assert_received {:asked, :build, _first, _opts}
    assert_received {:asked, :build, second, _opts}
    assert second =~ "the test of the person"
  end

  defp default_tests(result) do
    code = """
    defmodule HandlerTest do
      use ExUnit.Case

      test "the test of the person" do
        assert Handler.handle(%{"x" => 4}).result == #{result}
      end
    end
    """

    [%{path: @test_file, content: code, file_type: "test"}]
  end

  test "an API with only what Blackboex put there is new", ctx do
    {:ok, api} =
      Apis.create_api_with_files(%{
        name: "New",
        organization_id: ctx.org.id,
        project_id: ctx.api.project_id,
        user_id: ctx.user.id
      })

    source = Apis.get_source_for_compilation(api.id)
    tests = Apis.get_tests_for_running(api.id)
    stub_llm()

    assert {:ok, result} = build(%{ctx | api: api}, [], source, tests)
    assert [%{path: @test_file}] = result.test_files
    refute Map.has_key?(result, :partial)
    assert_received {:asked, :examples, prompt, _opts}
    refute prompt =~ "Receives the body of the call"
  end

  test "an API that is too big is refused before any call", ctx do
    stub_llm()
    big = [%{path: @handler, content: String.duplicate("a", 200_001), file_type: "source"}]
    assert {:error, "This is too long for the AI" <> _} = build(ctx, [], big)
    assert asked(:examples) == 0
  end

  test "the code that answers the calls does not change while the agent works", ctx do
    live = [%{path: @handler, content: "def handle(_), do: %{from: :live}"}]
    {:ok, module} = Compiler.compile_files(ctx.api, live)
    on_exit(fn -> Compiler.unload(module) end)
    stub_llm()

    assert {:ok, _result} = build(ctx)
    assert module.handle(%{}) == %{from: :live}
  end

  # ── What is wrong goes back to the model ───────────────────────

  test "one conversation: the model sees its code and what came", ctx do
    stub_llm(%{build: [whole(files(@wrong)), edit(@helpers, "value * 3", "value * 2")]})

    assert {:ok, result} = build(ctx)
    refute Map.has_key?(result, :partial)
    assert content(result.files, @helpers) =~ "value * 2"

    assert_received {:asked, :build, first, _opts}
    assert_received {:asked, :build, second, _opts}
    assert String.starts_with?(second, first)
    assert second =~ "[assistant] <<<< "
    assert second =~ ~s("result" => 12)
  end

  test "code that does not compile goes back, with the reason", ctx do
    stub_llm(%{
      build: [whole(files(@broken)), edit(@helpers, "String.to_atom(value)", "value * 2")]
    })

    assert {:ok, result} = build(ctx)
    refute Map.has_key?(result, :partial)
    assert_received {:asked, :build, _first, _opts}
    assert_received {:asked, :build, second, _opts}
    assert second =~ "to_atom"
  end

  test "an answer that changes nothing goes back", ctx do
    stub_llm(%{build: ["I cannot", whole(files(@good))]})
    assert {:ok, result} = build(ctx)
    refute Map.has_key?(result, :partial)
    assert_received {:asked, :build, _first, _opts}
    assert_received {:asked, :build, second, _opts}
    assert second =~ "no files in the format"
  end

  test "an edit that was not applied goes back, also when all the tests pass", ctx do
    missing = edit(@helpers, "not there", "other")
    done = edit(@helpers, "value * 2", "2 * value")
    stub_llm(%{build: [missing, done]})

    assert {:ok, result} = build(ctx, [], files(@good))
    refute Map.has_key?(result, :partial)
    assert content(result.files, @helpers) =~ "2 * value"
    assert_received {:asked, :build, _first, _opts}
    assert_received {:asked, :build, second, _opts}
    assert second =~ "helpers.ex did not change"
  end

  test "code that did not change is never called ready, and pays for no docs", ctx do
    stub_llm(%{examples: examples([@example], ["It reads a file"]), build: "I cannot do it"})

    assert {:ok, result} = build(ctx, [], files(@good))
    assert result.summary =~ "The code did not change"
    refute result.summary =~ "It reads a file"
    assert result.documentation_md == nil
    assert [%{path: @test_file}] = result.test_files
    assert Enum.map([:build, :docs], &asked/1) == [2, 0]
  end

  test "when not even the tests change, there is nothing to accept", ctx do
    stub_llm()
    {:ok, %{test_files: tests}} = build(ctx, [], files(@good))

    assert {:ok, %{kind: :explain, summary: "The code did not change" <> _}} =
             build(ctx, [], files(@good), tests)
  end

  test "code that uses all the memory goes back", ctx do
    forever = "def double(value), do: double([value | value])"
    stub_llm(%{build: [whole(files(forever)), edit(@helpers, forever, @good)]})
    assert {:ok, result} = build(ctx)
    refute Map.has_key?(result, :partial)
    assert_received {:asked, :build, _first, _opts}
    assert_received {:asked, :build, second, _opts}
    assert second =~ "too much memory"
  end

  # ── When it cannot ─────────────────────────────────────────────

  test "the same problem three times stops the run, with the code for a person to see", ctx do
    stub_llm(%{build: [whole(files(@wrong)), "no idea"]})
    assert {:ok, %{partial: true} = result} = build(ctx)
    assert content(result.files, @helpers) =~ "value * 3"
    assert result.summary =~ "needs your review"
    assert result.summary =~ "doubles"
    assert asked(:build) <= 4
    assert asked(:docs) == 0
  end

  test "different problems also have a limit", ctx do
    test = self()

    stub(ClientMock, :stream_text, fn _messages, opts ->
      text =
        case step(opts[:system]) do
          :build ->
            send(test, :built)
            whole(files("def double(value), do: value + #{System.unique_integer([:positive])}"))

          step ->
            default(step)
        end

      {:ok, stream_response_fixture(text, %{})}
    end)

    assert {:ok, %{partial: true}} = build(ctx)
    for _turn <- 1..6, do: assert_received(:built)
    refute_received :built
  end

  test "code that never compiles is an error", ctx do
    stub_llm(%{build: whole(files(@broken))})
    test = self()
    assert {:error, reason} = build(ctx, on_partial: &send(test, {:partial, &1}))
    assert reason =~ "does not compile"
    assert asked(:build) == 3
    refute_received {:partial, _result}
  end

  test "the best code is the result, and not the last", ctx do
    two = [@example, %{name: "zero", input: %{x: 0}, expected: %{result: 0}}]
    worse = edit(@helpers, "value * 3", "value + 7")
    stub_llm(%{examples: examples(two), build: [whole(files(@wrong)), worse, "no idea"]})
    assert {:ok, %{partial: true} = result} = build(ctx)
    assert content(result.files, @helpers) =~ "value * 3"
  end

  test "what compiles is ready for whoever ends the run, and a later failure keeps it", ctx do
    stub_llm(%{build: [whole(files(@wrong)), {:error, :timeout}]})
    test = self()
    assert {:ok, %{partial: true} = result} = build(ctx, on_partial: &send(test, {:partial, &1}))
    assert result.summary =~ "took too long to answer"
    assert_received {:partial, %{files: files, code: code}}
    assert content(files, @handler) == code
  end

  # ── Examples that are wrong ────────────────────────────────────

  describe "an example that the model does not agree with" do
    @strange %{name: "strange", input: %{x: 4}, expected: %{result: 9}}

    test "is decided by a call that does not see the code", ctx do
      stub_llm(%{
        examples: examples([@strange]),
        build: [whole(files(@good)), dispute("strange")],
        judge: verdict(%{name: "strange", right: false, expected: %{result: 8}, why: "4 * 2"})
      })

      assert {:ok, result} = build(ctx)
      refute Map.has_key?(result, :partial)
      assert hd(result.test_files).content =~ ~s("result" => 8)
      assert_received {:asked, :judge, prompt, _opts}
      assert prompt =~ "Double a number"
      assert prompt =~ "The request says something else."
      refute prompt =~ "def handle"
    end

    test "stays when it is right, and the person knows", ctx do
      stub_llm(%{
        examples: examples([@strange]),
        build: [whole(files(@good)), dispute("strange")],
        judge: verdict(%{name: "strange", right: true, why: "the request asks for 9"})
      })

      assert {:ok, %{partial: true} = result} = build(ctx)
      assert asked(:judge) == 1
      assert result.summary =~ "strange"
      assert_received {:asked, :build, _first, _opts}
      assert_received {:asked, :build, _second, _opts}
      assert_received {:asked, :build, third, _opts}
      assert third =~ "the request asks for 9"
    end

    test "that does not exist is a problem", ctx do
      stub_llm(%{build: [whole(files(@wrong)) <> dispute("nobody"), whole(files(@good))]})
      assert {:ok, result} = build(ctx)
      refute Map.has_key?(result, :partial)
      assert asked(:judge) == 0
    end
  end

  # ── Providers, screen and money ────────────────────────────────

  test "a provider that fails stops the run, without showing its error", ctx do
    stub_llm(%{build: {:error, %{provider: :anthropic, secret: "sk-test1234567890"}}})
    assert {:error, reason} = build(ctx)
    refute reason =~ "sk-test"
    assert {:step_failed, %{step: :generating_code, error: ^reason}} = List.last(events())
  end

  test "a key that is refused stops the run at once", ctx do
    stub_llm(%{examples: {:error, :invalid_api_key}})
    assert {:error, "The AI provider refused the key" <> _} = build(ctx)
    assert asked(:build) == 0
  end

  test "the person sees the code and the docs, and not the JSON or the corrections", ctx do
    test = self()
    stub_llm(%{build: [whole(files(@wrong)), edit(@helpers, "value * 3", "value * 2")]})
    assert {:ok, _result} = build(ctx, token_callback: &send(test, {:token, &1}))

    shown = shown()
    assert shown =~ "value * 3"
    assert shown =~ "# Doubles"
    for text <- ["SEARCH", "<<<<", "```", "expected"], do: refute(shown =~ text)
    assert {:file_started, %{path: @handler}} in events()
  end

  defp shown do
    receive do
      {:token, text} -> text <> shown()
    after
      0 -> ""
    end
  end

  test "tells what each call used, and it belongs to who started the run", ctx do
    stub_llm()
    other = org_member_fixture(%{org: ctx.org, role: :member})
    test = self()
    assert {:ok, _} = build(ctx, user_id: other.user_id, on_usage: &send(test, {:usage, &1}))

    for _call <- 1..3 do
      assert_received {:usage, %{input_tokens: 10, output_tokens: 20, cost_micros: 10_000}}
    end

    refute_received {:usage, _usage}
    assert Usage |> Repo.all() |> Enum.map(& &1.user_id) |> Enum.uniq() == [other.user_id]
  end
end
