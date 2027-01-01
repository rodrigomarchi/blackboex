defmodule BlackboexWeb.Components.Knowledge.Documents do
  @moduledoc "The documents of a collection: each one with its state, and the pieces that a search gives."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.FileChip, only: [file_picture: 1]
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.TimeFormat

  alias Blackboex.Knowledge

  attr :document, :map, required: true, doc: "with its file"
  attr :patch, :string, required: true
  attr :selected, :boolean, default: false
  attr :now, :any, required: true

  @spec document_row(map()) :: Phoenix.LiveView.Rendered.t()
  def document_row(assigns) do
    ~H"""
    <.link
      patch={@patch}
      aria-current={@selected && "true"}
      class={[
        "flex items-center gap-3 px-4 py-3 transition-colors hover:bg-muted/40 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
        @selected && "bg-primary/5"
      ]}
      data-role="document"
      data-status={@document.status}
    >
      <.document_picture document={@document} />
      <span class="min-w-0 flex-1">
        <span class="block truncate text-sm font-medium">{@document.name}</span>
        <span class="block text-xs text-muted-foreground">
          {kind_label(@document)} · {since(@document.updated_at, @now)}
        </span>
      </span>
      <.document_status document={@document} />
    </.link>
    """
  end

  attr :documents, :list, required: true, doc: "of `Knowledge.newest_documents/2`"

  @doc "Some documents, as small as a picture, for the card of a collection."
  @spec documents_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def documents_picture(assigns) do
    ~H"""
    <ul class="mt-3 w-full max-w-64 self-start overflow-hidden rounded-lg border bg-card text-2xs shadow-lg">
      <li
        :for={document <- @documents}
        class="flex items-center gap-1.5 border-b border-border/50 px-2.5 py-1.5 last:border-b-0"
      >
        <.kind_icon kind={Knowledge.kind(document)} />
        <span class="truncate">{document.name}</span>
      </li>
      <li :if={@documents == []} class="px-2.5 py-4 text-center text-muted-foreground">
        No documents yet
      </li>
    </ul>
    """
  end

  attr :kind, :string, required: true

  defp kind_icon(assigns) do
    {icon, color} = kind_look(assigns.kind)
    assigns = assign(assigns, icon: icon, color: color)
    ~H|<.icon name={@icon} class={"size-3 shrink-0 text-#{@color}"} />|
  end

  attr :document, :map, required: true

  @doc "The kind of a document: a file with the icon of its type, a page, or a text."
  @spec document_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def document_picture(%{document: %{file: %{}}} = assigns),
    do: ~H|<.file_picture type={@document.file.content_type} class="size-8 rounded-lg" />|

  def document_picture(assigns) do
    {icon, color} = kind_look(Knowledge.kind(assigns.document))
    assigns = assign(assigns, icon: icon, color: color)
    ~H"<.icon_badge icon={@icon} color={@color} />"
  end

  attr :document, :map, required: true

  @doc "Whether the search already finds it. A reason that is long goes in the title."
  @spec document_status(map()) :: Phoenix.LiveView.Rendered.t()
  def document_status(%{document: %{status: "ready"}} = assigns) do
    ~H"""
    <span class="flex shrink-0 items-center gap-1.5 text-xs text-muted-foreground">
      <.icon name="hero-check-circle-mini" class="size-4 text-success" />
      {pieces_text(@document.pieces_count)}
    </span>
    """
  end

  def document_status(%{document: %{status: "failed"}} = assigns) do
    ~H"""
    <span
      class="flex min-w-0 max-w-[50%] items-center gap-1.5 text-xs text-destructive"
      title={@document.error}
    >
      <.icon name="hero-exclamation-circle-mini" class="size-4 shrink-0" />
      <span class="truncate">{@document.error}</span>
    </span>
    """
  end

  def document_status(assigns) do
    ~H"""
    <span
      class="flex shrink-0 items-center gap-1.5 text-xs text-muted-foreground"
      title={@document.error}
    >
      <.icon name="hero-arrow-path-mini" class="size-4 text-accent-sky motion-safe:animate-spin" />
      {if @document.error, do: "Trying again", else: "Reading"}
    </span>
    """
  end

  attr :hit, :map, required: true, doc: "from `Knowledge.search/3`"
  attr :place, :integer, required: true, doc: "in the results, from 1"
  attr :patch, :string, required: true

  @doc "A piece that a search found, and which search found it."
  @spec hit_card(map()) :: Phoenix.LiveView.Rendered.t()
  def hit_card(assigns) do
    ~H"""
    <article
      class="relative rounded-lg border bg-card p-4 transition-colors hover:border-accent-amber"
      data-role="hit"
    >
      <header class="flex items-start gap-3">
        <span class="flex size-6 shrink-0 items-center justify-center rounded-full bg-accent-amber/15 text-xs font-semibold tabular-nums text-accent-amber">
          {@place}
        </span>
        <div class="min-w-0 flex-1">
          <.link
            patch={@patch}
            class="block truncate text-sm font-semibold after:absolute after:inset-0"
          >
            {@hit.piece.document.name}
          </.link>
          <p :if={place_text(@hit.piece)} class="truncate text-muted-caption">
            {place_text(@hit.piece)}
          </p>
        </div>
        <.badge :if={:words in @hit.by} variant="secondary" size="xs">
          <.icon name="hero-language-micro" class="mr-1 size-3" /> Words
        </.badge>
        <.badge :if={:meaning in @hit.by} variant="info" size="xs">
          <.icon name="hero-light-bulb-micro" class="mr-1 size-3" /> Meaning
        </.badge>
      </header>
      <p class="mt-3 line-clamp-6 whitespace-pre-line text-sm leading-relaxed" phx-no-format>{@hit.piece.text}</p>
    </article>
    """
  end

  @doc "Where a piece is in its document."
  @spec place_text(map()) :: String.t() | nil
  def place_text(%{heading: heading, page: page}) do
    [heading, page && "page #{page}"]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(", ")
    |> text()
  end

  defp text(""), do: nil
  defp text(text), do: text

  @doc ~S|"1 piece", "12 pieces"|
  @spec pieces_text(non_neg_integer()) :: String.t()
  def pieces_text(1), do: "1 piece"
  def pieces_text(count), do: "#{count} pieces"

  @spec kind_label(map()) :: String.t()
  def kind_label(document),
    do: %{"file" => "File", "page" => "Page", "text" => "Text"}[Knowledge.kind(document)]

  @doc "The icon and the color of a kind of document."
  @spec kind_look(String.t()) :: {String.t(), String.t()}
  def kind_look("file"), do: {"hero-paper-clip", "accent-emerald"}
  def kind_look("page"), do: {"hero-document-text", "accent-sky"}
  def kind_look("text"), do: {"hero-pencil-square", "accent-violet"}
end
