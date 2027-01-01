defmodule Blackboex.Agent.CodePipelineTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.Agents.Adapters.Api.PipelineBridge
  alias Blackboex.Agents.Topics
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Usage
  alias Blackboex.Projects

  @moduletag :unit
  @moduletag :capture_log

  @handler "/src/handler.ex"
  @helpers "/src/helpers.ex"
  @test_file "/test/handler_test.ex"
  @paths [@handler, "/src/request_schema.ex", "/src/response_schema.ex", @helpers]

  @plan Jason.encode!(%{
          files: [
            %{path: @helpers, description: "Helpers.double/1"},
            %{path: @handler, description: "Main"},
            %{path: "/src/request_schema.ex", description: "x"},
            %{path: "/src/response_schema.ex", description: "result"}
          ]
        })

  @response """
  defmodule Response do
    use Blackboex.Schema

    embedded_schema do
      field :result, :integer
    end
  end
  """

  @tests """
  defmodule HandlerTest do
    use ExUnit.Case, async: false

    test "doubles the number" do
      assert Handler.handle(%{"x" => 4}) == %{result: 8}
    end
  end
  """

  setup do
    {user, org} = user_and_org_fixture()
    api = api_fixture(%{user: user, org: org})
    conversation = agent_conversation_fixture(%{subject_type: :api, api: api})

    run =
      agent_run_fixture(%{
        conversation: conversation,
        subject_type: :api,
        subject_id: api.id,
        user_id: user.id,
        organization_id: org.id,
        project_id: api.project_id
      })

    %{api: api, run: run, user: user, org: org}
  end

  # ── The provider of the tests ──────────────────────────────────

  # Answers each step with what the test says, or with code that works. An answer is a text,
  # `{:error, reason}`, or a list with one answer for each time that the step asks.
  defp stub_llm(answers \\ %{}) do
    stub(ClientMock, :stream_text, fn prompt, opts -> answer(answers, prompt, opts) end)
  end

  defp answer(answers, prompt, opts) do
    step = step(opts[:system], prompt)
    asked = Process.get({:asked, step}, 0)
    Process.put({:asked, step}, asked + 1)
    send(self(), {:asked, step, prompt, opts})

    case answers
         |> Map.get_lazy(step, fn -> default_answer(step) end)
         |> List.wrap()
         |> pick(asked) do
      {:error, _reason} = error ->
        error

      text ->
        {:ok, %{content: text, usage: %{input_tokens: 10, output_tokens: 20, total_cost: 0.01}}}
    end
  end

  defp pick(answers, asked), do: Enum.at(answers, asked) || List.last(answers)

  defp step(system, prompt) do
    cond do
      system =~ "planning the file structure" -> :plan
      system =~ "Fix the compilation errors" -> :fix_code
      system =~ "Tests failed against" -> :fix_tests
      system =~ "test engineer" -> :tests
      system =~ "technical writer" -> :docs
      true -> Enum.find(@paths, &(prompt =~ "## File to write: #{&1}\n"))
    end
  end

  defp default_answer(:plan), do: @plan
  defp default_answer(:tests), do: fenced(@tests)
  defp default_answer(:docs), do: "# Doubles a number"
  defp default_answer("/src/response_schema.ex"), do: fenced(@response)
  defp default_answer(path) when path in @paths, do: path |> good_code() |> fenced()

  defp good_code(path),
    do: Enum.find_value(source_files_with_helpers(), &(&1.path == path && &1.content))

  defp fenced(code), do: "```elixir\n#{code}```"

  defp edit(path, search, replace) do
    """
    <<<< #{path}
    <<<<<<< SEARCH
    #{search}
    =======
    #{replace}
    >>>>>>> REPLACE
    """
  end

  defp run_pipeline(ctx, opts \\ []) do
    test = self()

    CodePipeline.run(
      ctx.api,
      "Double a number",
      [],
      [],
      Keyword.merge([run_id: ctx.run.id, broadcast_fn: &send(test, {:event, &1})], opts)
    )
  end

  defp events do
    receive do
      {:event, event} -> [event | events()]
    after
      0 -> []
    end
  end

  defp asked(step), do: Process.get({:asked, step}, 0)

  defp content(files, path), do: Enum.find(files, &(&1.path == path)).content

  # ── The way that works ─────────────────────────────────────────

  describe "run/5" do
    test "answers the files, the tests and the docs", ctx do
      stub_llm()

      assert {:ok, result} = run_pipeline(ctx)

      assert Enum.sort(Enum.map(result.files, & &1.path)) == Enum.sort(@paths)
      assert result.code == content(result.files, @handler)
      assert result.code =~ "Helpers.double"
      assert [%{path: @test_file, content: tests}] = result.test_files
      assert result.test_code == tests
      assert result.documentation_md == "# Doubles a number"
      refute Map.has_key?(result, :partial)
      assert asked(:fix_code) == 0
      assert asked(:fix_tests) == 0
    end

    test "tells each step, in order", ctx do
      stub_llm()
      run_pipeline(ctx)

      events = events()
      started = for {:step_started, %{step: step}} <- events, do: step

      assert Enum.dedup(started) == [
               :planning_files,
               :generating_code,
               :generating_helpers,
               :compiling,
               :linting,
               :generating_tests,
               :running_tests,
               :generating_docs
             ]

      assert List.last(events) == {:step_completed, %{step: :submitting}}
    end

    test "tells what each call used", ctx do
      stub_llm()
      assert {:ok, _result} = run_pipeline(ctx, on_usage: &send(self(), {:usage, &1}))

      # plan + 4 files + tests + docs
      for _call <- 1..7 do
        assert_received {:usage, %{input_tokens: 10, output_tokens: 20, cost_micros: 10_000}}
      end

      refute_received {:usage, _usage}
    end

    test "works without anybody listening", ctx do
      stub_llm()
      assert {:ok, %{code: _code}} = CodePipeline.run(ctx.api, "Double a number", [], [])
    end

    test "gives the current files and the request to who writes", ctx do
      stub_llm()

      current = [
        %{path: @handler, content: "def handle(_), do: :old_answer", file_type: "source"}
      ]

      tests = [%{path: @test_file, content: "old_test_marker", file_type: "test"}]

      assert {:ok, _result} = CodePipeline.run(ctx.api, "Double a number", current, tests)

      for step <- [:plan, @handler, @helpers] do
        assert_received {:asked, ^step, prompt, _opts}
        assert prompt =~ "Double a number"
        assert prompt =~ "old_answer"
        assert prompt =~ "old_test_marker"
      end
    end

    test "every step that writes code knows the tables of the project", ctx do
      stub_llm()
      project = Projects.get_project(ctx.org.id, ctx.api.project_id)
      table = table_fixture(%{project: project})

      run_pipeline(ctx)

      for step <- [:plan | @paths] do
        assert_received {:asked, ^step, prompt, opts}
        assert prompt =~ ~s(slug "#{table.slug}")
        refute Keyword.has_key?(opts, :project_tables)
      end

      assert_received {:asked, :tests, prompt, _opts}
      assert prompt =~ ~s(slug "#{table.slug}")
    end

    test "the model corrects a plan that cannot be read", ctx do
      stub_llm(%{plan: ["Sure, here is the plan", @plan]})

      assert {:ok, %{files: files}} = run_pipeline(ctx)
      assert Enum.sort(Enum.map(files, & &1.path)) == Enum.sort(@paths)
      assert_received {:asked, :plan, _first, _opts}
      assert_received {:asked, :plan, second, _opts}
      assert second =~ "Your last answer could not be used"
      assert second =~ "not valid JSON"
    end

    test "a plan that is never good stops the run, with no code written", ctx do
      wrong = ~s({"files": [{"path": "/test/a_test.ex"}]})
      stub_llm(%{plan: wrong})

      assert {:error, reason} = run_pipeline(ctx)
      assert reason =~ "could not correct it"
      assert asked(:plan) == 3
      assert asked(@handler) == 0
    end

    test "docs that fail do not stop the run", ctx do
      stub_llm(%{docs: {:error, "down"}})

      assert {:ok, result} = run_pipeline(ctx)
      assert result.documentation_md == nil
      refute Map.has_key?(result, :partial)
    end

    test "an API without a project has no integration", ctx do
      ctx = put_in(ctx.api.project_id, nil)
      assert {:error, :not_configured} = run_pipeline(ctx)
    end
  end

  # ── Files that exist ───────────────────────────────────────────

  describe "an API that has code" do
    setup do
      %{current: source_files_with_helpers()}
    end

    defp change_api(ctx, opts \\ [], tests \\ []),
      do: CodePipeline.run(ctx.api, "Triple a number", ctx.current, tests, opts)

    @plan_helpers ~s({"files": [{"path": "/src/helpers.ex", "description": "triple"}]})
    @triple "defmodule Helpers do\n  def double(value), do: value * 3\nend\n"

    test "the model writes only the files of the plan", ctx do
      tests = fenced(String.replace(@tests, "result: 8", "result: 12"))
      stub_llm(%{@helpers => fenced(@triple), plan: @plan_helpers, tests: tests})

      assert {:ok, result} = change_api(ctx)
      refute Map.has_key?(result, :partial)
      assert content(result.files, @helpers) =~ "value * 3"
      assert asked(@handler) == 0

      # The others are exactly the ones of the person
      for path <- [@handler, "/src/request_schema.ex"],
          do: assert(content(result.files, path) == content(ctx.current, path))

      assert_received {:asked, @helpers, prompt, _opts}
      assert prompt =~ "The file exists."
      assert prompt =~ "These do not change: /src/handler.ex, /src/request_schema.ex"
    end

    test "only the tests can change, and the other test files stay", ctx do
      stub_llm(%{plan: ~s({"files": []})})

      tests = [
        %{path: @test_file, content: @tests <> "# old", file_type: "test"},
        %{
          path: "/test/other_test.ex",
          content: String.replace(@tests, "HandlerTest", "OtherTest"),
          file_type: "test"
        }
      ]

      assert {:ok, result} = change_api(ctx, [], tests)
      assert result.files == ctx.current
      assert Enum.map(result.test_files, & &1.path) == [@test_file, "/test/other_test.ex"]
      assert Enum.at(result.test_files, 1) == Enum.at(tests, 1)

      assert_received {:asked, :tests, prompt, _opts}
      assert prompt =~ "## Current Tests"
      assert prompt =~ "# old"
    end

    test "a file is never cut, and an API that is too big is refused before any call", ctx do
      long = "# " <> String.duplicate("a", 60_000) <> "the end"
      helpers = Enum.at(ctx.current, 2)
      current = List.replace_at(ctx.current, 2, %{helpers | content: helpers.content <> long})
      stub_llm(%{plan: ~s({"files": []})})
      assert {:ok, _result} = change_api(%{ctx | current: current})
      assert_received {:asked, :plan, prompt, _opts}
      assert prompt =~ "the end"

      big = [%{helpers | content: String.duplicate("a", 200_001)}]
      calls = asked(:plan)
      assert {:error, "This is too long for the AI" <> _} = change_api(%{ctx | current: big})
      assert asked(:plan) == calls
    end

    test "the model knows the conversation", ctx do
      stub_llm(%{plan: ~s({"files": []})})
      change_api(ctx, history: [%{role: "user", content: "Call it Zebra"}])
      assert_received {:asked, :plan, prompt, _opts}
      assert prompt =~ "Call it Zebra"
    end

    test "the code that answers the calls does not change while the agent works", ctx do
      live = [%{path: @handler, content: "def handle(_), do: %{from: :live}"}]
      {:ok, module} = Compiler.compile_files(ctx.api, live)
      on_exit(fn -> Compiler.unload(module) end)
      stub_llm()

      assert {:ok, _result} = run_pipeline(ctx)
      assert module.handle(%{}) == %{from: :live}
    end
  end

  # ── Code that does not compile ─────────────────────────────────

  describe "code that does not compile" do
    @broken "defmodule Helpers do\n  def double(value), do: String.to_atom(value)\nend\n"

    test "is fixed in the file with the problem", ctx do
      stub_llm(%{
        @helpers => fenced(@broken),
        fix_code: edit(@helpers, "String.to_atom(value)", "value * 2")
      })

      assert {:ok, result} = run_pipeline(ctx)
      assert content(result.files, @helpers) =~ "value * 2"
      refute Map.has_key?(result, :partial)

      assert_received {:asked, :fix_code, prompt, _opts}
      assert prompt =~ "to_atom"
      assert prompt =~ "### #{@handler}"
      assert prompt =~ "### #{@helpers}"

      events = events()

      assert Enum.any?(
               events,
               &match?({:step_completed, %{step: :compiling, success: false}}, &1)
             )

      assert Enum.any?(events, &match?({:step_completed, %{step: :compiling, success: true}}, &1))
      assert {:step_started, %{step: :fixing_compilation, attempt: 1}} in events
    end

    test "stops after three fixes that do not help", ctx do
      stub_llm(%{@helpers => fenced(@broken), fix_code: "I do not know"})

      assert {:error, reason} = run_pipeline(ctx)
      assert reason =~ "does not compile after 3 fixes"
      assert asked(:fix_code) == 3
      assert asked(:tests) == 0
    end

    test "the model knows that its edit was not applied", ctx do
      wrong = edit(@helpers, "this is not there", "value * 2")
      right = edit(@helpers, "String.to_atom(value)", "value * 2")
      stub_llm(%{@helpers => fenced(@broken), fix_code: [wrong, right]})

      assert {:ok, _result} = run_pipeline(ctx)
      assert_received {:asked, :fix_code, _first, _opts}
      assert_received {:asked, :fix_code, second, _opts}
      assert second =~ "was not applied"
      assert second =~ "this is not there"

      assert Enum.any?(
               events(),
               &match?({:step_completed, %{step: :fixing_compilation, success: false}}, &1)
             )
    end

    test "a file without code is asked again", ctx do
      stub_llm(%{@helpers => ["I cannot", fenced(good_code(@helpers))]})
      assert {:ok, _result} = run_pipeline(ctx)
      assert asked(@helpers) == 2
      assert :stream_reset in events()
    end

    test "the code can have a block in its docs", ctx do
      code =
        String.replace(
          good_code(@helpers),
          "  def double",
          ~s{  @doc """\n  Doubles:\n\n  ```\n  double(2)\n  ```\n  """\n  def double}
        )

      stub_llm(%{@helpers => fenced(code)})
      assert {:ok, result} = run_pipeline(ctx)
      assert content(result.files, @helpers) =~ "double(2)"
      assert asked(:fix_code) == 0
    end
  end

  describe "lint" do
    test "a warning is told and does not stop the run", ctx do
      stub_llm()
      assert {:ok, _result} = run_pipeline(ctx)

      assert {:step_completed, %{success: true, content: content}} =
               Enum.find(events(), &match?({:step_completed, %{step: :linting}}, &1))

      assert content =~ "Lint passed with warnings"
      assert content =~ "- #{@handler}: "
    end
  end

  # ── Tests that fail ────────────────────────────────────────────

  describe "tests that fail" do
    @wrong_tests String.replace(@tests, "result: 8", "result: 9")

    test "a fix of the tests is kept", ctx do
      stub_llm(%{
        tests: fenced(@wrong_tests),
        fix_tests: edit(@test_file, "result: 9", "result: 8")
      })

      assert {:ok, result} = run_pipeline(ctx)
      assert result.test_code =~ "result: 8"
      refute Map.has_key?(result, :partial)

      assert_received {:asked, :fix_tests, prompt, _opts}
      assert prompt =~ "1 tests, 0 passed, 1 failed."
      assert prompt =~ "### #{@test_file}"
      assert {:step_started, %{step: :fixing_tests, attempt: 1}} in events()
    end

    test "a fix of the code is kept, and compiles again", ctx do
      stub_llm(%{
        @helpers => fenced("defmodule Helpers do\n  def double(value), do: value * 3\nend\n"),
        fix_tests: edit(@helpers, "value * 3", "value * 2")
      })

      assert {:ok, result} = run_pipeline(ctx)
      assert content(result.files, @helpers) =~ "value * 2"
      refute Map.has_key?(result, :partial)

      compiled = Enum.count(events(), &match?({:step_started, %{step: :compiling}}, &1))
      assert compiled == 2
    end

    test "a fix of the handler is in the code of the result", ctx do
      stub_llm(%{
        @handler => @handler |> good_code() |> String.replace("result:", "wrong:") |> fenced(),
        fix_tests: edit(@handler, "wrong: Helpers", "result: Helpers")
      })

      assert {:ok, result} = run_pipeline(ctx)
      assert result.code =~ "result: Helpers"
      assert result.code == content(result.files, @handler)
    end

    test "tests that never pass give the code as a partial result", ctx do
      stub_llm(%{tests: fenced(@wrong_tests), fix_tests: "I do not know"})

      assert {:ok, result} = run_pipeline(ctx)
      assert result.partial
      assert result.summary =~ "tests still fail after 3 fixes"
      assert result.code =~ "Helpers.double"
      assert result.test_code =~ "result: 9"
      assert result.documentation_md == "# Doubles a number"
      refute result.summary =~ "result: 9"
      assert asked(:fix_tests) == 3
    end

    test "a fix that breaks the code gives back the code that compiled", ctx do
      stub_llm(%{
        tests: fenced(@wrong_tests),
        fix_tests: edit(@helpers, "value * 2", "String.to_atom(value)"),
        fix_code: "I do not know"
      })

      assert {:ok, %{partial: true} = result} = run_pipeline(ctx)
      assert content(result.files, @helpers) =~ "value * 2"
    end

    test "the result has the last code that compiled, not the first", ctx do
      stub_llm(%{
        tests: fenced(@wrong_tests),
        fix_tests: [edit(@helpers, "value * 2", "value * 5"), "I do not know"]
      })

      assert {:ok, %{partial: true} = result} = run_pipeline(ctx)
      assert content(result.files, @helpers) =~ "value * 5"
    end

    test "code that uses all the memory is also fixed by the model", ctx do
      forever = "def double(value), do: double([value | value])"

      stub_llm(%{
        @helpers => fenced("defmodule Helpers do\n  #{forever}\nend\n"),
        fix_tests: edit(@helpers, forever, "def double(value), do: value * 2")
      })

      assert {:ok, result} = run_pipeline(ctx)
      refute Map.has_key?(result, :partial)
      assert_received {:asked, :fix_tests, prompt, _opts}
      assert prompt =~ "too much memory"
    end
  end

  describe "a run that stops in the middle" do
    test "what compiles is ready for whoever ends the run", ctx do
      stub_llm(%{tests: {:error, :timeout}})
      test = self()

      assert {:error, reason} = run_pipeline(ctx, on_partial: &send(test, {:partial, &1}))
      assert reason =~ "took too long to answer"
      assert_received {:partial, %{files: files, test_files: [], code: code}}
      assert content(files, @handler) == code
    end

    test "code that does not compile is not", ctx do
      stub_llm(%{@helpers => fenced(@broken), fix_code: "I do not know"})
      test = self()
      assert {:error, _reason} = run_pipeline(ctx, on_partial: &send(test, {:partial, &1}))
      refute_received {:partial, _result}
    end
  end

  # ── Limits and failures ────────────────────────────────────────

  describe "the limit of calls" do
    test "bounds the run: 3 more for each planned file", ctx do
      stub_llm(%{
        tests: fenced(@wrong_tests),
        fix_tests: edit(@helpers, "* 2", "* bad"),
        fix_code: "?"
      })

      assert {:ok, %{partial: true}} = run_pipeline(ctx, max_llm_calls: 1)

      # The tests and the docs do not count
      assert Enum.sum_by([:plan, :fix_code, :fix_tests | @paths], &asked/1) <= 1 + 3 * 4
    end

    test "a step without calls left says so to the person", ctx do
      stub_llm(%{plan: "I do not know"})

      assert {:error, "The run reached its limit of calls" <> _} =
               run_pipeline(ctx, max_llm_calls: 1)

      assert asked(:plan) == 1
    end
  end

  describe "a provider that fails" do
    test "stops the run, without showing the error of the provider", ctx do
      stub_llm(%{@handler => {:error, %{provider: :anthropic, secret: "sk-test1234567890"}}})

      assert {:error, reason} = run_pipeline(ctx)
      refute reason =~ "sk-test"
      assert {:step_failed, %{step: :generating_code, error: ^reason}} = List.last(events())
    end

    test "in the plan stops the run at once", ctx do
      stub_llm(%{plan: {:error, :invalid_api_key}})
      assert {:error, "The AI provider refused the key" <> _} = run_pipeline(ctx)
      assert asked(@handler) == 0
    end

    test "in a helper stops the run", ctx do
      stub_llm(%{@helpers => {:error, :no_credit}})

      assert {:error, "The account of the AI provider has no credit"} = run_pipeline(ctx)
      assert {:step_failed, %{step: :generating_helpers}} = List.last(events())
    end
  end

  # ── Streaming ──────────────────────────────────────────────────

  describe "streaming" do
    test "shows what is written, and never the fixes", ctx do
      test = self()

      answers = %{
        tests: fenced(@wrong_tests),
        fix_tests: edit(@test_file, "result: 9", "result: 8")
      }

      stub(ClientMock, :stream_text, fn prompt, opts ->
        {:ok, %{content: text, usage: usage}} = answer(answers, prompt, opts)
        {:ok, stream_response_fixture(text, usage)}
      end)

      assert {:ok, result} = run_pipeline(ctx, token_callback: &send(test, {:token, &1}))
      refute Map.has_key?(result, :partial)

      shown = shown()
      for text <- ["Helpers.double", "doubles the number", "# Doubles"], do: assert(shown =~ text)
      refute shown =~ "SEARCH"
      assert asked(:fix_tests) == 1
    end

    defp shown do
      receive do
        {:token, text} -> text <> shown()
      after
        0 -> ""
      end
    end

    test "an answer that cannot be used clears the screen", ctx do
      stub_llm(%{@handler => ["Sorry", fenced(good_code(@handler))]})
      run_id = ctx.run.id
      Topics.subscribe(:api, ctx.api.id)

      run_pipeline(ctx,
        token_callback: fn _token -> :ok end,
        broadcast_fn: PipelineBridge.build_broadcast_fn(ctx.run)
      )

      assert_received {:stream_reset, %{run_id: ^run_id}}
      assert asked(@handler) == 2
    end
  end

  # ── Who pays ───────────────────────────────────────────────────

  test "the use belongs to who started the run, not to the owner of the API", ctx do
    stub_llm()
    other = org_member_fixture(%{org: ctx.org, role: :member})

    assert {:ok, _result} = run_pipeline(ctx, user_id: other.user_id)

    users = Usage |> Repo.all() |> Enum.map(& &1.user_id) |> Enum.uniq()
    assert users == [other.user_id]
  end
end
