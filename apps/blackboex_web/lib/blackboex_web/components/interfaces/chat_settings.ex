defmodule BlackboexWeb.Components.Interfaces.ChatSettings do
  @moduledoc "The sections of the editor that only a chat has: how it starts, and who answers."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.FormField
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.UI.InlineInput

  alias Blackboex.Interfaces.Interface

  attr :form, :map, required: true, doc: "of the changeset"
  attr :draft, :map, required: true, doc: "the interface with the changes"
  attr :suggestions, :list, required: true, doc: "as they are on the screen, with the empty ones"
  attr :problem, :string, default: nil, doc: "from `Interfaces.chat_problem/1`"
  attr :flow_path, :string, required: true

  @spec chat_settings(map()) :: Phoenix.LiveView.Rendered.t()
  def chat_settings(assigns) do
    max = Interface.max_suggestions()
    slots = Enum.take(assigns.suggestions ++ List.duplicate("", max), max)
    assigns = assign(assigns, :slots, Enum.with_index(slots, 1))

    ~H"""
    <.form_section
      title="Start"
      icon="hero-chat-bubble-left-ellipsis"
      icon_class="text-accent-violet"
    >
      <div class="space-y-4">
        <.input
          field={@form[:greeting]}
          type="textarea"
          rows="2"
          label="First message"
          phx-debounce="200"
        />
        <.form_choice label="Messages to send in one click">
          <div class="grid gap-2 sm:grid-cols-2" data-role="suggestions-editor">
            <.inline_input
              :for={{text, index} <- @slots}
              name="form[suggestions][]"
              value={text}
              maxlength="100"
              placeholder={if index == 1, do: "What can you do?"}
              aria-label={"Suggestion #{index}"}
              phx-debounce="200"
            />
          </div>
        </.form_choice>
        <.hint>They show what the chat is for. People can always write another thing.</.hint>
      </div>
    </.form_section>

    <.form_section title="Answers" icon="hero-sparkles" icon_class="text-accent-emerald">
      <div class="space-y-3">
        <.link_tile
          navigate={@flow_path}
          title={@draft.flow.name}
          description="This flow writes each reply. Change there what it knows and can do"
          data-role="chat-flow"
        >
          <:media><.icon_badge icon="hero-arrow-path" color="accent-violet" /></:media>
        </.link_tile>
        <.input
          field={@form[:accept_files]}
          type="checkbox"
          label="People can send files, such as photos and PDF"
        />
        <.hint :if={@problem} tone="warning" data-role="chat-problem">{@problem}</.hint>
        <.hint :if={!@problem}>
          It gets the text in <code class="font-mono text-foreground">message</code>
          <span :if={@draft.accept_files}>
            , the files in <code class="font-mono text-foreground">files</code>
          </span>
          and the conversation in <code class="font-mono text-foreground">history</code>. What its End step gives is the reply.
        </.hint>
      </div>
    </.form_section>
    """
  end
end
