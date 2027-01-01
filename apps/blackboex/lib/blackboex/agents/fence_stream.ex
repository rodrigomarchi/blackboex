defmodule Blackboex.Agents.FenceStream do
  @moduledoc """
  Finds the fenced block in a streamed answer and returns its content as it arrives.

  The text before and after the block is not sent. With `:prose`, an answer that has no block
  in its first bytes is sent as text of another kind. An answer that matches `:hidden` is not sent.

  States: `:before_fence`, `:inside_fence`, `:prose` and `:after_fence`.
  """

  @min_flush_chars 20

  @typedoc "The prefix is not sent. With `:required`, only an answer that has it is prose."
  @type prose :: %{
          required(:kind) => atom(),
          required(:after_bytes) => pos_integer(),
          required(:prefix) => Regex.t(),
          optional(:required) => boolean()
        }

  @typedoc "`:open` has one group, with the fence: three tildes or backticks, or more."
  @type config :: %{
          required(:kind) => atom(),
          required(:open) => Regex.t(),
          optional(:prose) => prose(),
          optional(:hidden) => Regex.t()
        }

  @type state :: %{
          accum: String.t(),
          mode: :before_fence | :inside_fence | :prose | :after_fence,
          fence: String.t() | nil,
          flush: String.t(),
          emitted: non_neg_integer()
        }

  @type message :: %{kind: atom(), delta: String.t()}

  @spec new() :: state()
  def new, do: %{accum: "", mode: :before_fence, fence: nil, flush: "", emitted: 0}

  @doc "Adds a token and returns what can be shown already."
  @spec push(state(), String.t(), config()) :: {[message()], state()}
  def push(state, token, config), do: step(%{state | accum: state.accum <> token}, config)

  @doc "Returns the text that was waiting for more tokens."
  @spec flush(state(), config()) :: {[message()], state()}
  def flush(%{flush: ""} = state, _config), do: {[], state}
  def flush(state, config), do: emit(state, "", kind(state.mode, config), true)

  defp step(%{mode: :before_fence} = state, %{hidden: hidden} = config) do
    if state.accum =~ hidden,
      do: {[], %{state | mode: :after_fence}},
      else: step(state, Map.delete(config, :hidden))
  end

  defp step(%{mode: :before_fence} = state, config) do
    case Regex.run(config.open, state.accum, return: :index) do
      [{start, length}, {fence_start, fence_length}] ->
        fence = binary_part(state.accum, fence_start, fence_length)
        # The same token can bring the end of the block
        continue(
          %{state | mode: :inside_fence, fence: fence, emitted: start + length},
          config,
          true
        )

      nil ->
        try_prose(state, config)
    end
  end

  defp step(%{mode: :inside_fence} = state, config), do: continue(state, config, false)
  defp step(%{mode: :prose} = state, config), do: emit_rest(state, config.prose.kind, false)
  defp step(%{mode: :after_fence} = state, _config), do: {[], state}

  defp try_prose(state, %{prose: prose}) when byte_size(state.accum) >= prose.after_bytes do
    case Regex.run(prose.prefix, state.accum, return: :index) do
      [{0, length} | _groups] -> start_prose(state, prose, length)
      _no_prefix -> if prose[:required], do: {[], state}, else: start_prose(state, prose, 0)
    end
  end

  defp try_prose(state, _config), do: {[], state}

  defp start_prose(state, prose, offset),
    do: emit_rest(%{state | mode: :prose, emitted: offset}, prose.kind, false)

  defp continue(state, config, force?) do
    rest = rest(state)

    case Regex.run(~r/(?:^|\n)(#{state.fence})(?:$|\n)/, rest, return: :index) do
      # The line break before the fence belongs to the content
      [_match, {fence_start, _length}] ->
        state = %{state | mode: :after_fence, emitted: state.emitted + fence_start}
        emit(state, binary_part(rest, 0, fence_start), config.kind, true)

      nil ->
        emit_rest(state, config.kind, force?)
    end
  end

  # A token can end in the middle of a character: wait for the rest of it
  defp emit_rest(state, kind, force?) do
    rest = rest(state)

    if String.valid?(rest),
      do: emit(%{state | emitted: byte_size(state.accum)}, rest, kind, force?),
      else: {[], state}
  end

  defp emit(state, chunk, kind, force?) do
    text = state.flush <> chunk

    cond do
      text == "" ->
        {[], state}

      force? or String.length(text) >= @min_flush_chars or String.contains?(chunk, "\n") ->
        {[%{kind: kind, delta: text}], %{state | flush: ""}}

      true ->
        {[], %{state | flush: text}}
    end
  end

  defp rest(state),
    do: binary_part(state.accum, state.emitted, byte_size(state.accum) - state.emitted)

  defp kind(:prose, config), do: config.prose.kind
  defp kind(_mode, config), do: config.kind
end
