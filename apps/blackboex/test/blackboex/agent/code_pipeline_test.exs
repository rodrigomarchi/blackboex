defmodule Blackboex.Agent.CodePipelineTest do
  use Blackboex.DataCase, async: false

  import Mox

  alias Blackboex.Agent.CodePipeline
  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.Generation
  alias Blackboex.Agents.Adapters.Api.PipelineBridge
  alias Blackboex.Agents.Topics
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
            %{path: @handler, description: "Main", role: "handler"},
            %{path: @helpers, description: "Double a number", role: "helper"}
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
    stub(ClientMock, :stream_text, fn _prompt, _opts -> raise "this test does not stream" end)
    stub(ClientMock, :generate_text, fn prompt, opts -> answer(answers, prompt, opts) end)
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
      system =~ "a single helper file" -> Enum.find(@paths, &(prompt =~ "to Generate: #{&1}"))
      true -> @handler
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

    test "adds the use of all the calls", ctx do
      stub_llm()
      assert {:ok, %{usage: usage}} = run_pipeline(ctx)

      # plan + 4 files + tests + docs
      assert usage == %{input_tokens: 70, output_tokens: 140, cost_micros: 70_000}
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
    end

    test "a plan that is not JSON becomes the default plan", ctx do
      stub_llm(%{plan: "Sure, here is the plan"})

      assert {:ok, %{files: files}} = run_pipeline(ctx)
      assert Enum.sort(Enum.map(files, & &1.path)) == Enum.sort(@paths)
    end

    test "docs that fail do not stop the run", ctx do
      stub_llm(%{docs: {:error, "down"}})

      assert {:ok, result} = run_pipeline(ctx)
      assert result.documentation_md == ""
      refute Map.has_key?(result, :partial)
    end

    test "an API without a project has no integration", ctx do
      ctx = put_in(ctx.api.project_id, nil)
      assert {:error, :not_configured} = run_pipeline(ctx)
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
      assert %{partial: true, tests_passed: false} = result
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

      # `TestGenerator` and the docs do not count
      assert Enum.sum_by([:plan, :fix_code, :fix_tests | @paths], &asked/1) <= 1 + 3 * 4
    end

    test "the files that are ready come as a partial result" do
      Budget.reset_counters()
      files = source_files_with_helpers()
      Budget.save_partial(files)

      assert {:ok, %{partial: true, files: ^files, code: code}} = Budget.build_partial_result()
      assert code == good_code(@handler)
    end

    test "without files there is nothing to give" do
      Budget.reset_counters()
      assert {:error, reason} = Budget.build_partial_result()
      assert reason =~ "limit of LLM calls"
    end

    test "a run starts without the files of the run before" do
      Budget.save_partial(source_files_with_helpers())
      Budget.reset_counters()
      assert {:error, _reason} = Budget.build_partial_result()
    end

    test "a step without calls left says so to the pipeline, and to the person", ctx do
      Budget.reset_counters()
      Process.put(:pipeline_max_llm_calls, 0)
      test = self()

      assert {:error, :budget_exhausted} =
               Generation.step_generate_handler(
                 ctx.api,
                 "Double a number",
                 [],
                 {ClientMock, []},
                 &send(test, {:event, &1}),
                 nil
               )

      assert {:step_failed, %{step: :generating_code, error: error}} = List.last(events())
      assert error =~ "limit of LLM calls"
    end
  end

  describe "a provider that fails" do
    test "stops the run, without showing the error of the provider", ctx do
      stub_llm(%{@handler => {:error, %{provider: :anthropic, secret: "sk-test1234567890"}}})

      assert {:error, "LLM request failed. Please try again."} = run_pipeline(ctx)

      assert {:step_failed, %{step: :generating_code, error: error}} = List.last(events())
      assert error == "LLM request failed. Please try again."
    end

    test "in a helper stops the run", ctx do
      stub_llm(%{@helpers => {:error, "down"}})

      assert {:error, "LLM request failed. Please try again."} = run_pipeline(ctx)
      assert {:step_failed, %{step: :generating_helpers}} = List.last(events())
    end

    test "in the tests stops the run", ctx do
      stub_llm(%{tests: {:error, "down"}})

      assert {:error, "Test generation failed. Please try again."} = run_pipeline(ctx)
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

      stub(ClientMock, :generate_text, fn prompt, opts -> answer(answers, prompt, opts) end)

      stub(ClientMock, :stream_text, fn prompt, opts ->
        {:ok, %{content: text, usage: usage}} = answer(answers, prompt, opts)
        send(test, {:streamed, step(opts[:system], prompt)})
        {:ok, stream_response_fixture(text, usage)}
      end)

      assert {:ok, result} = run_pipeline(ctx, token_callback: &send(test, {:token, &1}))
      refute Map.has_key?(result, :partial)

      assert_received {:token, _text}
      for step <- [@handler, :tests, :docs], do: assert_received({:streamed, ^step})
      refute_received {:streamed, :fix_tests}
      assert asked(:fix_tests) == 1
    end

    test "a stream that breaks clears the screen and asks again", ctx do
      stub_llm()
      run_id = ctx.run.id
      Topics.subscribe(:api, ctx.api.id)

      stub(ClientMock, :stream_text, fn prompt, opts ->
        if step(opts[:system], prompt) in [:tests, :docs],
          do: {:error, "down"},
          else: raise("the stream broke")
      end)

      run_pipeline(ctx,
        token_callback: fn _token -> :ok end,
        broadcast_fn: PipelineBridge.build_broadcast_fn(ctx.run)
      )

      assert_received {:stream_reset, %{run_id: ^run_id}}
      assert asked(@handler) == 1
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

  # ── The edits ──────────────────────────────────────────────────

  describe "apply_path_annotated_edits/2" do
    test "changes only the files that the answer names" do
      files = source_files_with_helpers()
      answer = edit(@helpers, "value * 2", "value + value")

      edited = Generation.apply_path_annotated_edits(files, answer)

      assert content(edited, @helpers) =~ "value + value"
      assert content(edited, @handler) == content(files, @handler)
    end

    test "an answer without edits changes nothing" do
      files = source_files_with_helpers()
      assert Generation.apply_path_annotated_edits(files, "I do not know") == files
    end

    test "uses the replacement as the whole file when the search misses and it parses" do
      files = [
        %{
          path: "/src/response_schema.ex",
          content: ~s|defmodule Response do\n  @doc """unterminated\nend|,
          file_type: "source"
        }
      ]

      answer = edit("/src/response_schema.ex", "defmodule Missing do", @response)

      assert [%{content: patched}] = Generation.apply_path_annotated_edits(files, answer)
      assert patched =~ "field :result"
      refute patched =~ "unterminated"
    end
  end
end
