defmodule Blackboex.Agent.Pipeline.Generation do
  @moduledoc """
  Code generation step functions for the code pipeline.

  Each step receives the LLM `{client, llm_opts}` context as an explicit
  parameter so there is no global / process-dictionary state for the
  client.
  """

  require Logger

  alias Blackboex.Agent.Pipeline.Budget
  alias Blackboex.Agent.Pipeline.CodeParser
  alias Blackboex.Apis.Api
  alias Blackboex.CodeGen.DiffEngine
  alias Blackboex.CodeGen.UserCode
  alias Blackboex.Docs.DocGenerator
  alias Blackboex.LLM.PromptParsers
  alias Blackboex.LLM.Prompts
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.LLM.SpendingLimitError
  alias Blackboex.Testing.TestGenerator

  @type broadcast_fn :: (term() -> :ok)
  @type file_entry :: %{
          required(:path) => String.t(),
          required(:content) => String.t(),
          optional(:file_type) => String.t()
        }
  @type llm_ctx :: Budget.llm_ctx()
  @llm_user_error "LLM request failed. Please try again."
  @max_prompt_content_chars 30_000

  @spec step_generate_docs(
          Api.t(),
          String.t(),
          llm_ctx(),
          broadcast_fn(),
          String.t() | nil
        ) :: {:ok, String.t()}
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
        failed(:generating_code, reason, broadcast)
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
      |> Enum.map_join("\n\n", fn f ->
        safe_path = PromptSanitizer.sanitize(f["path"], max_chars: 200)

        safe_content =
          PromptSanitizer.sanitize(f["content"], max_chars: @max_prompt_content_chars)

        "### #{safe_path}\n```elixir\n#{safe_content}\n```"
      end)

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
        failed(:generating_helpers, reason, broadcast)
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
        error = tests_error(reason)
        Budget.log_step("generate_tests", :fail, user_facing_error(reason))
        broadcast.({:step_failed, %{step: :generating_tests, error: error}})
        {:error, error}
    end
  end

  defp tests_error(%SpendingLimitError{message: message}), do: message
  defp tests_error(_reason), do: "Test generation failed. Please try again."

  # `:budget_exhausted` goes up as it is: the pipeline answers it with what is ready
  defp failed(step, reason, broadcast) do
    error = user_facing_error(reason)
    broadcast.({:step_failed, %{step: step, error: error}})
    {:error, if(reason == :budget_exhausted, do: reason, else: error)}
  end

  defp user_facing_error(:budget_exhausted), do: "The limit of LLM calls of this run ended."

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
    blocks = PromptParsers.parse_search_replace_blocks(block_content)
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
