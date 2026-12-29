defmodule Blackboex.Agent.Pipeline.Generation do
  @moduledoc """
  Code generation step functions for the code pipeline.

  Every step receives the LLM `{client, llm_opts}` context as an explicit
  parameter so there is no global / process-dictionary state for the
  client.
  """

  require Logger

  alias Blackboex.Agent.FixPrompts
  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.CodeParser
  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.DiffEngine
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.Docs.DocGenerator
  alias Blackboex.LLM.EditPrompts
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.Prompts
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Testing.TestGenerator
  alias Blackboex.Testing.TestPrompts

  @type broadcast_fn :: (term() -> :ok)
  @type file_entry :: %{
          required(:path) => String.t(),
          required(:content) => String.t(),
          optional(:file_type) => String.t()
        }
  @type llm_ctx :: Budget.llm_ctx()
  @llm_user_error "LLM request failed. Please try again."
  @max_prompt_content_chars 30_000
  @max_user_message_chars 10_000

  # ── Step 1: Generate Code ──────────────────────────────────────

  @spec step_generate_code(
          Api.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, String.t()} | {:error, String.t()}
  def step_generate_code(api, description, llm_ctx, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_code}})
    Budget.touch_run(run_id)

    template_type = Budget.template_atom(api.template_type)
    system = Prompts.generation_system_prompt(template_type)
    safe_description = PromptSanitizer.sanitize(description, max_chars: @max_user_message_chars)

    case Budget.guarded_llm_call(llm_ctx, safe_description, system) do
      {:ok, content} ->
        code = CodeParser.extract_code(content)

        Budget.log_step(
          "generate",
          :pass,
          "Generated #{String.length(code)} chars of handler code"
        )

        broadcast.({:step_completed, %{step: :generating_code, code: code}})
        {:ok, code}

      {:error, reason} ->
        Budget.log_step("generate", :fail, reason)
        error = user_facing_error(reason)
        broadcast.({:step_failed, %{step: :generating_code, error: error}})
        {:error, error}
    end
  end

  # ── Step 1b: Edit Code ─────────────────────────────────────────

  @spec step_edit_code(
          Api.t(),
          String.t(),
          String.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) ::
          {:ok, String.t()} | {:error, String.t()}
  def step_edit_code(_api, instruction, current_code, _current_tests, llm_ctx, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_code}})
    Budget.touch_run(run_id)

    system = EditPrompts.system_prompt()
    prompt = EditPrompts.build_edit_prompt(current_code, instruction, [])

    case Budget.guarded_llm_call(llm_ctx, prompt, system) do
      {:ok, content} ->
        code = CodeParser.apply_edits_or_extract(current_code, content)
        Budget.log_step("edit_code", :pass, "Applied edit: #{String.slice(instruction, 0, 100)}")
        broadcast.({:step_completed, %{step: :generating_code, code: code}})
        {:ok, code}

      {:error, reason} ->
        Budget.log_step("edit_code", :fail, reason)
        error = user_facing_error(reason)
        broadcast.({:step_failed, %{step: :generating_code, error: error}})
        {:error, error}
    end
  end

  # ── Step 5b: Edit Tests (diff-based) ────────────────────────────

  @spec step_edit_tests(
          Api.t(),
          String.t(),
          String.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) ::
          {:ok, String.t()} | {:error, String.t()}
  def step_edit_tests(api, code, instruction, current_tests, llm_ctx, broadcast, run_id) do
    if String.trim(current_tests) == "" do
      step_generate_tests(api, code, llm_ctx, broadcast, run_id)
    else
      broadcast.({:step_started, %{step: :generating_tests}})
      Budget.touch_run(run_id)

      safe_instruction = PromptSanitizer.sanitize(instruction, max_chars: @max_user_message_chars)
      safe_code = PromptSanitizer.sanitize(code, max_chars: @max_prompt_content_chars)

      safe_current_tests =
        PromptSanitizer.sanitize(current_tests, max_chars: @max_prompt_content_chars)

      system = TestPrompts.edit_system_prompt()

      prompt = """
      ## Edit Instruction
      #{PromptFragments.untrusted_data_wrapper(safe_instruction, "user edit instruction")}

      ## Current Handler Code
      ```elixir
      #{safe_code}
      ```

      ## Current Test Code
      ```elixir
      #{safe_current_tests}
      ```

      Return ONLY SEARCH/REPLACE blocks for the test changes needed.
      """

      case Budget.guarded_llm_call(llm_ctx, prompt, system) do
        {:ok, content} ->
          apply_test_edits_or_skip(content, current_tests, broadcast)

        {:error, reason} ->
          Budget.log_step("edit_tests", :fail, reason)
          # Fallback to full test generation
          step_generate_tests(api, code, llm_ctx, broadcast, run_id)
      end
    end
  end

  @spec apply_test_edits_or_skip(String.t(), String.t(), broadcast_fn()) ::
          {:ok, String.t()}
  defp apply_test_edits_or_skip(content, current_tests, broadcast) do
    if String.contains?(content, "NO CHANGES NEEDED") do
      Budget.log_step("edit_tests", :pass, "No test changes needed")
      broadcast.({:step_completed, %{step: :generating_tests, test_code: current_tests}})
      {:ok, current_tests}
    else
      test_code = CodeParser.apply_edits_or_extract(current_tests, content)
      Budget.log_step("edit_tests", :pass, "Tests updated via diff")
      broadcast.({:step_completed, %{step: :generating_tests, test_code: test_code}})
      {:ok, test_code}
    end
  end

  # ── Step 5: Generate Tests ─────────────────────────────────────

  @spec step_generate_tests(
          Api.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, String.t()} | {:error, String.t()}
  def step_generate_tests(api, code, {client, llm_opts}, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_tests}})
    Budget.touch_run(run_id)

    tc = Process.get(:token_callback)

    gen_opts =
      [client: client] ++
        llm_opts ++
        if(tc, do: [token_callback: tc], else: [])

    case TestGenerator.generate_tests_for_code(code, api.template_type || "computation", gen_opts) do
      {:ok, %{code: test_code} = result} ->
        Budget.accumulate_usage(result[:usage])
        broadcast.({:step_completed, %{step: :generating_tests, test_code: test_code}})
        {:ok, test_code}

      {:error, reason} ->
        error = "Test generation failed. Please try again."
        Budget.log_step("generate_tests", :fail, user_facing_error(reason))
        broadcast.({:step_failed, %{step: :generating_tests, error: error}})
        {:error, error}
    end
  end

  # ── Step 7: Generate Documentation ────────────────────────────

  @spec step_generate_docs(
          Api.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, String.t()} | {:error, String.t()}
  def step_generate_docs(api, code, {client, llm_opts}, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_docs}})
    Budget.touch_run(run_id)

    doc_tc = Process.get(:token_callback)

    doc_opts =
      [source_code: code, client: client] ++
        llm_opts ++
        if(doc_tc, do: [token_callback: doc_tc], else: [])

    case DocGenerator.generate(api, doc_opts) do
      {:ok, %{doc: doc} = result} ->
        Budget.accumulate_usage(result[:usage])
        broadcast.({:step_completed, %{step: :generating_docs, content: doc}})
        {:ok, doc}

      {:error, reason} ->
        Logger.debug("Doc generation failed: #{inspect(reason)}")

        broadcast.(
          {:step_completed,
           %{step: :generating_docs, content: "Documentation generation skipped"}}
        )

        {:ok, ""}
    end
  end

  # ── Multi-File Steps ─────────────────────────────────────────

  @spec step_generate_handler(
          Api.t(),
          String.t(),
          [map()],
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, String.t()} | {:error, String.t() | atom()}
  def step_generate_handler(api, description, manifest, llm_ctx, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_code}})
    broadcast.({:file_started, %{path: "/src/handler.ex"}})
    Budget.touch_run(run_id)

    template_type = Budget.template_atom(api.template_type)
    # Stable system prefix (role + template) + volatile user message (description
    # + manifest) — keeps the prompt-cache prefix identical across requests.
    system = Prompts.generation_system_prompt(template_type)
    user = Prompts.handler_generation_prompt(description, manifest)

    case Budget.guarded_llm_call(llm_ctx, user, system) do
      {:ok, content} ->
        code = CodeParser.extract_code(content)

        Budget.log_step(
          "generate_handler",
          :pass,
          "Generated handler: #{String.length(code)} chars"
        )

        broadcast.({:file_completed, %{path: "/src/handler.ex"}})
        broadcast.({:step_completed, %{step: :generating_code, code: code}})
        {:ok, code}

      {:error, reason} ->
        Budget.log_step("generate_handler", :fail, inspect(reason))
        error = user_facing_error(reason)
        broadcast.({:step_failed, %{step: :generating_code, error: error}})
        {:error, error}
    end
  end

  @spec step_generate_helpers(
          Api.t(),
          String.t(),
          String.t(),
          [map()],
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, [file_entry()]} | {:error, String.t() | atom()}
  def step_generate_helpers(
        _api,
        _description,
        _handler_code,
        manifest,
        _llm_ctx,
        broadcast,
        _run_id
      )
      when length(manifest) <= 1 do
    broadcast.({:step_completed, %{step: :generating_helpers}})
    {:ok, []}
  end

  def step_generate_helpers(_api, description, handler_code, manifest, llm_ctx, broadcast, run_id) do
    helper_manifests = Enum.filter(manifest, &(&1["role"] == "helper"))
    generated_so_far = [%{"path" => "/src/handler.ex", "content" => handler_code}]

    generate_helpers_sequentially(
      helper_manifests,
      generated_so_far,
      description,
      handler_code,
      llm_ctx,
      broadcast,
      run_id,
      []
    )
  end

  @spec generate_helpers_sequentially(
          [map()],
          [map()],
          String.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil,
          [file_entry()]
        ) :: {:ok, [file_entry()]} | {:error, String.t() | atom()}
  defp generate_helpers_sequentially(
         [],
         _ctx,
         _desc,
         _handler,
         _llm_ctx,
         broadcast,
         _run_id,
         acc
       ) do
    broadcast.({:step_completed, %{step: :generating_helpers}})
    {:ok, Enum.reverse(acc)}
  end

  defp generate_helpers_sequentially(
         [file_manifest | rest],
         generated_so_far,
         description,
         handler_code,
         llm_ctx,
         broadcast,
         run_id,
         acc
       ) do
    path = file_manifest["path"]
    file_desc = file_manifest["description"]

    broadcast.({:step_started, %{step: :generating_helpers}})
    broadcast.({:file_started, %{path: path}})
    Budget.touch_run(run_id)

    context =
      generated_so_far
      |> Enum.map(fn f ->
        safe_path = PromptSanitizer.sanitize(f["path"], max_chars: 200)

        safe_content =
          PromptSanitizer.sanitize(f["content"], max_chars: @max_prompt_content_chars)

        "### #{safe_path}\n```elixir\n#{safe_content}\n```"
      end)
      |> Enum.join("\n\n")

    system = Prompts.helper_file_system_prompt()
    user = Prompts.helper_file_user_message(description, context, path, file_desc)

    case Budget.guarded_llm_call(llm_ctx, user, system) do
      {:ok, content} ->
        code = CodeParser.extract_code(content)
        entry = %{path: path, content: code, file_type: "source"}

        Budget.log_step(
          "generate_helper",
          :pass,
          "Generated #{path}: #{String.length(code)} chars"
        )

        broadcast.({:file_completed, %{path: path}})

        new_context = generated_so_far ++ [%{"path" => path, "content" => code}]

        generate_helpers_sequentially(
          rest,
          new_context,
          description,
          handler_code,
          llm_ctx,
          broadcast,
          run_id,
          [entry | acc]
        )

      {:error, reason} ->
        Budget.log_step("generate_helper", :fail, "#{path}: #{inspect(reason)}")
        error = user_facing_error(reason)
        broadcast.({:step_failed, %{step: :generating_helpers, error: error}})
        {:error, error}
    end
  end

  @spec build_source_files(String.t(), [file_entry()]) :: [file_entry()]
  def build_source_files(handler_code, helper_files) do
    handler = %{path: "/src/handler.ex", content: handler_code, file_type: "source"}
    [handler | helper_files]
  end

  @spec get_handler_content([file_entry()]) :: String.t()
  def get_handler_content(source_files) do
    case Enum.find(source_files, &(&1.path == "/src/handler.ex")) do
      %{content: content} -> content
      nil -> ""
    end
  end

  @spec step_generate_test_files(
          Api.t(),
          [file_entry()],
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, [file_entry()]} | {:error, String.t() | atom()}
  def step_generate_test_files(api, source_files, {client, llm_opts}, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_tests}})
    Budget.touch_run(run_id)

    source_code = Enum.map_join(source_files, "\n\n", & &1.content)
    tc = Process.get(:token_callback)

    gen_opts =
      [client: client] ++
        llm_opts ++
        if(tc, do: [token_callback: tc], else: [])

    case TestGenerator.generate_tests_for_code(
           source_code,
           api.template_type || "computation",
           gen_opts
         ) do
      {:ok, %{code: test_code} = result} ->
        Budget.accumulate_usage(result[:usage])

        test_files = [
          %{path: "/test/handler_test.ex", content: test_code, file_type: "test"}
        ]

        broadcast.({:step_completed, %{step: :generating_tests, test_code: test_code}})
        {:ok, test_files}

      {:error, reason} ->
        error = "Test generation failed. Please try again."
        Budget.log_step("generate_tests", :fail, user_facing_error(reason))
        broadcast.({:step_failed, %{step: :generating_tests, error: error}})
        {:error, error}
    end
  end

  @spec step_edit_files(
          Api.t(),
          String.t(),
          [file_entry()],
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, [file_entry()]} | {:error, String.t() | atom()}
  def step_edit_files(_api, instruction, current_files, llm_ctx, broadcast, run_id) do
    broadcast.({:step_started, %{step: :generating_code}})
    Budget.touch_run(run_id)

    system = EditPrompts.system_prompt()

    prompt = Prompts.multi_file_edit_prompt(current_files, instruction)

    case Budget.guarded_llm_call(llm_ctx, prompt, system) do
      {:ok, content} ->
        edited_files = apply_path_annotated_edits(current_files, content)
        Budget.log_step("edit_files", :pass, "Applied edit: #{String.slice(instruction, 0, 100)}")
        broadcast.({:step_completed, %{step: :generating_code}})
        {:ok, edited_files}

      {:error, reason} ->
        Budget.log_step("edit_files", :fail, inspect(reason))
        error = user_facing_error(reason)
        broadcast.({:step_failed, %{step: :generating_code, error: error}})
        {:error, error}
    end
  end

  defp user_facing_error(reason) when is_binary(reason) do
    if technical_error_string?(reason), do: @llm_user_error, else: reason
  end

  defp user_facing_error(_reason), do: "Agent failed. Please try again."

  defp technical_error_string?(reason) do
    String.starts_with?(reason, ["LLM call failed:", "LLM stream failed:"]) or
      String.contains?(reason, ["%{", "#Ecto.", "#DBConnection.", "{:"])
  end

  @spec apply_path_annotated_edits([file_entry()], String.t()) :: [file_entry()]
  def apply_path_annotated_edits(files, response) do
    # Parse path-annotated SEARCH/REPLACE blocks:
    # <<<< /src/filename.ex
    # <<<<<<< SEARCH
    # ...
    # =======
    # ...
    # >>>>>>> REPLACE
    file_blocks = parse_path_annotated_blocks(response)

    Enum.map(files, &apply_blocks_to_file(&1, file_blocks))
  end

  @spec apply_blocks_to_file(file_entry(), map()) :: file_entry()
  defp apply_blocks_to_file(file, file_blocks) do
    case Map.get(file_blocks, file.path) do
      nil ->
        file

      blocks ->
        apply_search_replace_to_file(file, blocks)
    end
  end

  @spec apply_search_replace_to_file(file_entry(), [map()]) :: file_entry()
  defp apply_search_replace_to_file(file, blocks) do
    case DiffEngine.apply_search_replace(file.content, blocks) do
      {:ok, patched} ->
        if CodeParser.code_looks_corrupted?(file.content, patched) do
          Logger.warning("Patched #{file.path} looks corrupted, keeping original")
          file
        else
          %{file | content: patched}
        end

      {:error, :search_not_found, _} ->
        case full_file_replacement(file, blocks) do
          {:ok, patched} ->
            Logger.warning(
              "Search/replace failed for #{file.path}, applied full-file replacement"
            )

            patched

          :error ->
            Logger.warning("Search/replace failed for #{file.path}, keeping original")
            file
        end
    end
  end

  @spec full_file_replacement(file_entry(), [map()]) :: {:ok, file_entry()} | :error
  defp full_file_replacement(file, [%{replace: replacement}]) do
    replacement = String.trim(replacement)

    with false <- replacement == "",
         {:ok, _ast} <- UserCode.parse(replacement),
         false <- CodeParser.code_looks_corrupted?(file.content, replacement) do
      {:ok, %{file | content: replacement}}
    else
      _ -> :error
    end
  end

  defp full_file_replacement(_file, _blocks), do: :error

  @spec parse_path_annotated_blocks(String.t()) :: %{String.t() => [map()]}
  defp parse_path_annotated_blocks(response) do
    # Split by <<<< /path markers
    ~r/<<<<\s+(\/\S+\.ex)\s*\n/
    |> Regex.split(response, include_captures: true)
    |> parse_path_parts(%{})
  end

  @spec parse_path_parts([String.t()], map()) :: map()
  defp parse_path_parts([], acc), do: acc
  defp parse_path_parts([_non_match], acc), do: acc

  defp parse_path_parts([_pre, path_line, block_content | rest], acc) do
    # path_line is the full match "<<<< /src/handler.ex\n" — extract just the path
    path = extract_path_from_marker(path_line)
    blocks = FixPrompts.parse_search_replace_blocks(block_content)
    existing = Map.get(acc, path, [])
    parse_path_parts(rest, Map.put(acc, path, existing ++ blocks))
  end

  defp parse_path_parts([_ | rest], acc), do: parse_path_parts(rest, acc)

  @spec extract_path_from_marker(String.t()) :: String.t()
  defp extract_path_from_marker(marker_line) do
    case Regex.run(~r/(\/\S+\.ex)/, marker_line) do
      [_, path] -> path
      nil -> String.trim(marker_line)
    end
  end
end
