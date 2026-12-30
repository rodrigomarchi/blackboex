defmodule BlackboexWeb.Components.Interfaces.ChatView do
  @moduledoc """
  A chat as the person who writes in it sees it. The public page and the preview of the editor use
  `chat_view/1`, and the conversations of the project use `chat_turns/1`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Interfaces.ResultView
  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.Shared.FileDrop
  import BlackboexWeb.Components.Shared.Hint

  attr :id, :string, required: true
  attr :chat, :map, required: true, doc: "the interface"
  attr :turns, :list, required: true, doc: "from `Interfaces.turns/2`"

  attr :writing, :map,
    default: nil,
    doc: "the answer that the AI writes now: `id` of its turn and `text`"

  attr :max_length, :integer, default: nil, doc: "of a message"
  attr :closed, :boolean, default: false, doc: "keeps the conversation, without the field"
  attr :error, :string, default: nil

  attr :upload, :any,
    default: nil,
    doc: "when people can send files, from `BlackboexWeb.FileUploads`"

  attr :file_path, :any,
    default: nil,
    doc: "the address of a file, by its reference"

  attr :preview, :boolean, default: false, doc: "shows it without sending"
  attr :title_tag, :string, default: "h2"

  @doc """
  Fills the height of its parent. Events: `send` with `message`, `suggest` with one of the
  suggestions, `write` when the files change, `cancel_file`, `retry`, `new`, and `resume` with the
  `id` that the browser kept (hook `ChatComposer`).
  """
  @spec chat_view(map()) :: Phoenix.LiveView.Rendered.t()
  def chat_view(assigns) do
    assigns = assign(assigns, :busy, Enum.any?(assigns.turns, &(&1.result == :running)))

    ~H"""
    <article
      class="flex min-h-0 w-full flex-1 flex-col overflow-hidden border bg-card shadow-lg sm:rounded-xl"
      inert={@preview}
      data-role="chat"
    >
      <header class="flex items-center gap-3 border-b px-4 py-3">
        <span class="flex size-10 shrink-0 items-center justify-center rounded-full bg-primary text-primary-foreground">
          <.icon name="hero-chat-bubble-left-right" class="size-5" />
        </span>
        <div class="min-w-0 flex-1">
          <.dynamic_tag tag_name={@title_tag} class="truncate text-sm font-semibold">
            {@chat.title}
          </.dynamic_tag>
          <p
            :if={@chat.description not in [nil, ""]}
            class="truncate text-xs text-muted-foreground"
          >
            {@chat.description}
          </p>
        </div>
        <.button
          :if={@turns != [] and !@closed}
          variant="ghost-muted"
          size="sm"
          phx-click="new"
          data-testid="chat-new"
        >
          <.icon name="hero-pencil-square" class="size-4" />
          <span class="max-sm:sr-only">New conversation</span>
        </.button>
      </header>

      <div
        id={"#{@id}-messages"}
        class="min-h-0 flex-1 overflow-y-auto px-4 py-6"
        phx-hook={!@preview && "ChatAutoScroll"}
        role="log"
        aria-label="Conversation"
      >
        <.chat_turns
          turns={@turns}
          writing={@writing}
          greeting={@chat.greeting}
          retry={!@closed}
          file_path={@file_path}
        />
        <div
          :if={@turns == [] and @chat.suggestions != [] and !@closed}
          class="mt-4 flex flex-wrap gap-2 pl-11"
          data-role="suggestions"
        >
          <button
            :for={suggestion <- @chat.suggestions}
            type="button"
            phx-click="suggest"
            phx-value-message={suggestion}
            class="rounded-full border border-primary/40 bg-primary/5 px-3 py-1.5 text-left text-xs text-primary transition-colors hover:bg-primary/15 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
          >
            {suggestion}
          </button>
        </div>
      </div>

      <p
        :if={@closed}
        class="flex items-center justify-center gap-2 border-t px-4 py-5 text-sm text-muted-foreground"
        role="status"
      >
        <.icon name="hero-moon" class="size-4" /> This chat is closed. It does not take messages now.
      </p>
      <form
        :if={!@closed}
        id={"#{@id}-composer"}
        phx-submit="send"
        phx-change={@upload && "write"}
        phx-hook={!@preview && "ChatComposer"}
        data-key={@chat.token}
        class="space-y-2 border-t p-3"
      >
        <.hint :if={@error} tone="error">{@error}</.hint>
        <.chosen_files :if={@upload} upload={@upload} />
        <div
          class="flex items-end gap-2 rounded-xl border border-input bg-background p-1.5 focus-within:ring-2 focus-within:ring-ring phx-drop-target-active:border-primary phx-drop-target-active:bg-primary/5"
          phx-drop-target={@upload && @upload.ref}
        >
          <label
            :if={@upload}
            title="Send files"
            class="flex size-8 shrink-0 cursor-pointer items-center justify-center rounded-lg text-muted-foreground transition-colors hover:bg-muted hover:text-foreground has-focus-visible:ring-2 has-focus-visible:ring-ring"
          >
            <.icon name="hero-paper-clip" class="size-5" />
            <span class="sr-only">Send files</span>
            <.live_file_input upload={@upload} class="sr-only" />
          </label>
          <div id={"#{@id}-text"} phx-update="ignore" class="flex min-w-0 flex-1">
            <textarea
              name="message"
              rows="1"
              maxlength={@max_length}
              placeholder="Write a message"
              aria-label="Message"
              class="block max-h-40 w-full resize-none bg-transparent px-2 py-1.5 text-sm placeholder:text-muted-foreground focus:outline-none"
            ></textarea>
          </div>
          <.button
            type="submit"
            variant="primary"
            size="icon-sm"
            disabled={@busy}
            title="Send"
            aria-label="Send"
            class="size-8 rounded-lg"
          >
            <.icon name="hero-arrow-up-mini" class="size-4" />
          </.button>
        </div>
      </form>
    </article>
    """
  end

  attr :turns, :list, required: true
  attr :greeting, :string, required: true
  attr :writing, :map, default: nil
  attr :retry, :boolean, default: false, doc: "lets the person send the last one again"
  attr :file_path, :any, default: nil
  slot :after_turn, doc: "gets the turn: more about it, for the project"

  @doc "The messages and the answers. Goes inside the color of the page."
  @spec chat_turns(map()) :: Phoenix.LiveView.Rendered.t()
  def chat_turns(assigns) do
    assigns = assign(assigns, :last_id, List.last(assigns.turns)[:id])

    ~H"""
    <ol class="space-y-5">
      <li>
        <.reply>
          <p class="whitespace-pre-line" phx-no-format>{@greeting}</p>
        </.reply>
      </li>
      <li :for={turn <- @turns} class="space-y-5" data-role="turn" data-id={turn.id}>
        <div class="flex flex-col items-end gap-2 pl-11">
          <.file_chips files={turn.files} path={@file_path} class="justify-end" />
          <p
            :if={turn.message != names(turn.files)}
            class="max-w-full whitespace-pre-wrap break-words rounded-2xl rounded-br-md bg-primary px-4 py-2.5 text-sm leading-relaxed text-primary-foreground"
            data-role="message"
            phx-no-format
          >{turn.message}</p>
        </div>
        <.reply data-role="reply" data-state={state(turn.result)}>
          <.answer
            result={turn.result}
            text={@writing && @writing.id == turn.id && @writing.text}
            file_path={@file_path}
          />
          <.sources :if={turn.sources != []} sources={turn.sources} />
          <.button
            :if={@retry and turn.result == :failed and turn.id == @last_id}
            variant="outline"
            size="compact"
            phx-click="retry"
            class="mt-2"
          >
            <.icon name="hero-arrow-path-mini" class="size-3.5" /> Try again
          </.button>
        </.reply>
        <div :if={@after_turn != []} class="pl-11">{render_slot(@after_turn, turn)}</div>
      </li>
    </ol>
    """
  end

  attr :rest, :global
  slot :inner_block, required: true

  defp reply(assigns) do
    ~H"""
    <div class="flex items-start gap-3" {@rest}>
      <span
        class="flex size-8 shrink-0 items-center justify-center rounded-full bg-primary/15 text-primary"
        aria-hidden="true"
      >
        <.icon name="hero-chat-bubble-oval-left-mini" class="size-4" />
      </span>
      <div class="min-w-0 max-w-full break-words rounded-2xl rounded-tl-md border bg-background px-4 py-2.5 text-sm leading-relaxed">
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr :result, :any, required: true
  attr :text, :any, required: true, doc: "what is written of it"
  attr :file_path, :any, required: true

  defp answer(%{result: {:done, output}} = assigns) do
    assigns = assign(assigns, :output, output)
    ~H"<.result_view output={@output} file_path={@file_path} />"
  end

  defp answer(%{result: :running, text: <<_, _::binary>>} = assigns) do
    ~H"""
    <div data-role="writing"><.result_view output={@text} /></div>
    """
  end

  defp answer(%{result: :running} = assigns) do
    ~H"""
    <span class="flex h-5 items-center gap-1" role="status">
      <span class="sr-only">Writing</span>
      <span class="size-1.5 rounded-full bg-primary motion-safe:animate-bounce [animation-delay:-0.3s]" />
      <span class="size-1.5 rounded-full bg-primary motion-safe:animate-bounce [animation-delay:-0.15s]" />
      <span class="size-1.5 rounded-full bg-primary motion-safe:animate-bounce" />
    </span>
    """
  end

  defp answer(%{result: :waiting} = assigns) do
    ~H"""
    <p class="flex items-center gap-2 text-muted-foreground">
      <.icon name="hero-clock-mini" class="size-4 shrink-0 text-primary" />
      A person has to look at this. The answer appears here by itself.
    </p>
    """
  end

  defp answer(%{result: :failed} = assigns) do
    ~H"""
    <p class="flex items-center gap-2 text-muted-foreground">
      <.icon name="hero-exclamation-triangle-mini" class="size-4 shrink-0 text-warning" />
      Something went wrong, and there is no answer.
    </p>
    """
  end

  attr :sources, :list, required: true, doc: "from `Knowledge.cite/2`"

  defp sources(assigns) do
    ~H"""
    <footer class="mt-3 border-t pt-2.5" data-role="sources">
      <p class="mb-1.5 flex items-center gap-1.5 text-2xs font-medium text-muted-foreground">
        <.icon name="hero-book-open-mini" class="size-3.5" /> Documents
      </p>
      <ol class="flex flex-wrap gap-1.5">
        <li
          :for={source <- @sources}
          class="flex max-w-full items-center gap-1.5 rounded-md bg-muted px-2 py-1 text-xs"
        >
          <span class="font-semibold tabular-nums text-primary">{source.number}</span>
          <span class="truncate">
            {source.document}<span :if={source.place} class="text-muted-foreground">, {source.place}</span>
          </span>
        </li>
      </ol>
    </footer>
    """
  end

  # A message that has only files has their names as its text
  defp names(files), do: Enum.map_join(files, ", ", & &1["name"])

  defp state({:done, _output}), do: "done"
  defp state(state), do: state
end
