defmodule Blackboex.Agent.Pipeline.Budget do
  @moduledoc """
  The calls to the model of one run of the API agent: how many it can make, what it said before, and
  whether the person sees the text while the model writes it.

  Every call is a stream, also when nobody sees it: a long answer has no limit of time while it
  arrives. The state lives in the process of the run, and `start/1` clears it.
  """

  alias Blackboex.LLM
  alias Blackboex.LLM.Block
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  @max_calls 15
  @calls_for_each_file 3
  @most_calls 40
  # How many times the model hears that its answer cannot be read
  @corrections 2
  @log_entries 10

  @typedoc "The client with its options. `:project_tables` is text that goes before each prompt."
  @type llm_ctx :: {module(), keyword()}
  @type read(result) :: (String.t() -> {:ok, result} | {:error, String.t()})

  @spec start(keyword()) :: :ok
  def start(opts) do
    Process.put(:pipeline_llm_calls, 0)
    Process.put(:pipeline_max_llm_calls, opts[:max_llm_calls] || @max_calls)
    Process.put(:pipeline_log, [])
    Process.put(:pipeline_broadcast, opts[:broadcast_fn])
    Process.put(:token_callback, opts[:token_callback])
    :ok
  end

  @doc "More files need more calls."
  @spec plan_for(non_neg_integer()) :: :ok
  def plan_for(files) do
    calls = Process.get(:pipeline_max_llm_calls, @max_calls) + files * @calls_for_each_file
    Process.put(:pipeline_max_llm_calls, min(calls, @most_calls))
    :ok
  end

  @doc "One call. The error is a sentence for the person."
  @spec call(llm_ctx(), String.t(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def call({client, llm_opts}, prompt, system) do
    count = Process.get(:pipeline_llm_calls, 0)

    if count >= Process.get(:pipeline_max_llm_calls, @max_calls) do
      {:error, "The run reached its limit of calls to the AI"}
    else
      Process.put(:pipeline_llm_calls, count + 1)
      {tables, llm_opts} = Keyword.pop(llm_opts, :project_tables, "")

      options =
        llm_opts
        |> Keyword.put_new(:operation, "api_agent")
        |> Keyword.merge(client: client, system: system, token_callback: token_callback())

      case LLM.stream_text(tables <> prompt, options) do
        {:ok, %{content: content}} -> {:ok, content}
        {:error, reason} -> {:error, LLM.error_message(reason)}
      end
    end
  end

  @doc "Asks until `read` accepts the answer. The model hears what was wrong with the last one."
  @spec ask(llm_ctx(), String.t(), String.t(), read(result)) ::
          {:ok, result} | {:error, String.t()}
        when result: term()
  def ask(llm_ctx, prompt, system, read), do: ask(llm_ctx, prompt, system, read, @corrections)

  defp ask(llm_ctx, prompt, system, read, corrections) do
    with {:ok, answer} <- call(llm_ctx, prompt, system),
         {:error, problem} <- read.(answer) do
      if corrections > 0 do
        broadcast(:stream_reset)
        ask(llm_ctx, correction(prompt, problem), system, read, corrections - 1)
      else
        {:error, "The AI did not give a good answer, and could not correct it: #{problem}"}
      end
    end
  end

  defp correction(prompt, problem) do
    problem = problem |> PromptSanitizer.sanitize() |> PromptFragments.untrusted_data_wrapper()
    "#{prompt}\n\nYour last answer could not be used. Answer again, whole:\n#{problem}"
  end

  @doc "Asks for one file of code."
  @spec ask_code(llm_ctx(), String.t(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def ask_code(llm_ctx, prompt, system), do: ask(llm_ctx, prompt, system, &read_code/1)

  @doc "Takes the code out of an answer. The problem is a sentence for the model."
  @spec read_code(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def read_code(answer) do
    case Block.code(answer) do
      {:ok, ""} -> {:error, "The block of code is empty."}
      {:ok, code} -> {:ok, code}
      {:error, :no_block} -> {:error, "There is no ```elixir block with the code."}
      {:error, :open_block} -> {:error, "The ```elixir block does not end."}
    end
  end

  # ── What happened before ───────────────────────────────────────

  @doc "Notes what a step did, for the prompts of the fixes."
  @spec log_step(atom(), :pass | :fail, String.t()) :: :ok
  def log_step(step, status, detail) do
    entry = "[#{step}] #{status}: #{String.slice(detail, 0, 1000)}"
    Process.put(:pipeline_log, [entry | Process.get(:pipeline_log, [])])
    :ok
  end

  @spec log() :: String.t()
  def log do
    :pipeline_log
    |> Process.get([])
    |> Enum.take(@log_entries)
    |> Enum.reverse()
    |> Enum.join("\n")
  end

  # ── What the person sees ───────────────────────────────────────

  @spec token_callback() :: (String.t() -> :ok) | nil
  def token_callback, do: Process.get(:token_callback)

  @doc "Runs `fun` without showing what the model writes, such as the edits of a fix."
  @spec quietly((-> result)) :: result when result: term()
  def quietly(fun) do
    callback = Process.put(:token_callback, nil)
    result = fun.()
    Process.put(:token_callback, callback)
    result
  end

  defp broadcast(event) do
    if broadcast = Process.get(:pipeline_broadcast), do: broadcast.(event)
    :ok
  end
end
