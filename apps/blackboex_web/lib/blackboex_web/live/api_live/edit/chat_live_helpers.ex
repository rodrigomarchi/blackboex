defmodule BlackboexWeb.ApiLive.Edit.ChatLiveHelpers do
  @moduledoc """
  Pure helper functions for the ChatLive view.
  Contains event display conversion, pipeline status mapping,
  streaming content helpers, and validation report restoration.
  """

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  alias BlackboexWeb.Helpers.AgentChat

  # ── Event display conversion ───────────────────────────────────────────

  @spec event_to_display(map()) :: map() | nil
  def event_to_display(%{event_type: :user_message} = e) do
    %{type: :message, role: "user", content: e.content, timestamp: e.inserted_at, id: e.sequence}
  end

  def event_to_display(%{event_type: type} = e) when type in [:assistant_message, :completed] do
    %{
      type: :message,
      role: "assistant",
      content: e.content,
      timestamp: e.inserted_at,
      id: e.sequence
    }
  end

  def event_to_display(%{event_type: :failed} = e),
    do: failure(e.content, e.inserted_at, e.sequence)

  def event_to_display(%{event_type: :canceled} = e), do: canceled(e.inserted_at, e.sequence)

  def event_to_display(%{event_type: :tool_call} = e) do
    args = normalize_tool_input(e.tool_input)

    %{
      type: :tool_call,
      tool: e.tool_name,
      args: args,
      timestamp: e.inserted_at,
      id: e.sequence,
      tool_duration_ms: e.tool_duration_ms
    }
  end

  def event_to_display(%{event_type: :tool_result} = e) do
    %{
      type: :tool_result,
      tool: e.tool_name,
      success: e.tool_success,
      content: e.content || "",
      timestamp: e.inserted_at,
      id: e.sequence,
      tool_duration_ms: e.tool_duration_ms
    }
  end

  def event_to_display(%{event_type: :status_change, content: "proposal_accepted"} = e),
    do: decided(:accepted, e.inserted_at, e.sequence)

  def event_to_display(%{event_type: :status_change, content: "proposal_rejected"} = e),
    do: decided(:rejected, e.inserted_at, e.sequence)

  def event_to_display(%{event_type: :status_change, content: "plan_discarded"} = e),
    do: decided(:discarded, e.inserted_at, e.sequence)

  def event_to_display(_), do: nil

  @doc "Why the agent stopped, in the timeline."
  @spec failure(String.t() | nil, DateTime.t(), integer()) :: map()
  def failure(reason, at, id),
    do: notice("Agent failed: #{reason}", at, id)

  @doc "The person stopped the agent, in the timeline."
  @spec canceled(DateTime.t(), integer()) :: map()
  def canceled(at, id), do: notice(AgentChat.canceled(), at, id)

  @doc "What the person decided about a change or a plan, in the timeline."
  @spec decided(AgentChat.decision(), DateTime.t(), integer()) :: map()
  def decided(decision, at, id), do: decision |> AgentChat.decision() |> status(at, id)

  defp status(text, at, id), do: %{type: :status, content: text, timestamp: at, id: id}

  defp notice(text, at, id),
    do: %{type: :message, role: "system", content: text, timestamp: at, id: id}

  # ── Tool input normalization ───────────────────────────────────────────

  @spec normalize_tool_input(any()) :: map()
  def normalize_tool_input(nil), do: %{}

  def normalize_tool_input(args) when is_map(args),
    do: Map.new(args, fn {k, v} -> {to_string(k), v} end)

  def normalize_tool_input(_), do: %{}

  # ── Pipeline status mapping ────────────────────────────────────────────

  @spec agent_tool_to_status(String.t()) :: atom()
  def agent_tool_to_status("generate_code"), do: :generating
  def agent_tool_to_status("compile_code"), do: :compiling
  def agent_tool_to_status("lint_code"), do: :linting
  def agent_tool_to_status("write_examples"), do: :writing_examples
  def agent_tool_to_status("review_examples"), do: :reviewing_examples
  def agent_tool_to_status("run_tests"), do: :running_tests
  def agent_tool_to_status("generate_docs"), do: :generating_docs
  def agent_tool_to_status("submit_code"), do: :submitting
  def agent_tool_to_status(_), do: :processing

  # ── Streaming content helpers ──────────────────────────────────────────

  @spec strip_code_fences(any()) :: String.t()
  def strip_code_fences(tokens) when is_binary(tokens) do
    tokens
    |> String.replace(~r/^.*?```(?:elixir)?\s*\n/s, "")
    |> String.replace(~r/```\s*$/s, "")
    |> String.trim_leading("\n")
  end

  def strip_code_fences(_), do: ""

  @spec classify_file(String.t() | nil) :: atom()
  def classify_file(nil), do: :unknown

  def classify_file(path) when is_binary(path) do
    cond do
      String.starts_with?(path, "/src") -> :source
      String.starts_with?(path, "/test") -> :test
      String.ends_with?(path, ".md") -> :doc
      true -> :unknown
    end
  end

  @spec streaming_target(atom(), String.t() | nil) :: atom()
  def streaming_target(status, path) do
    file_type = classify_file(path)
    streaming_target_for(status, file_type)
  end

  defp streaming_target_for(status, :source)
       when status in [:generating, :compiling, :linting],
       do: :streaming_source

  defp streaming_target_for(:generating_docs, :doc), do: :streaming_doc
  defp streaming_target_for(_status, file_type), do: file_type

  # ── Confirm dialog ─────────────────────────────────────────────────────

  @impl BlackboexWeb.Hooks.ConfirmDialog
  def build_confirm("clear_conversation", _params) do
    %{
      title: "Clear conversation?",
      description: "The chat history will be cleared. Your API code will not be affected.",
      variant: :warning,
      confirm_label: "Clear",
      event: "clear_conversation",
      meta: %{}
    }
  end

  def build_confirm("delete_file", %{"path" => path}) do
    %{
      title: "Delete #{Path.basename(path)}?",
      description: "It goes away when you save. Until then, Discard brings back what is saved.",
      variant: :danger,
      confirm_label: "Delete file",
      event: "delete_file",
      meta: %{path: path}
    }
  end

  def build_confirm(_, _), do: nil

  # ── File helpers ───────────────────────────────────────────────────────

  @spec filename_from_path(map() | nil) :: String.t()
  def filename_from_path(%{path: path}) when is_binary(path), do: Path.basename(path)
  def filename_from_path(_), do: "file.txt"
end
