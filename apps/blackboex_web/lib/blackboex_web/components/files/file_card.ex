defmodule BlackboexWeb.Components.Files.FileCard do
  @moduledoc "A file in the list of the project: its picture, and what matters about it in one look."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.TimeFormat

  alias Blackboex.Files
  alias BlackboexWeb.FileAccess

  @sources %{
    "person" => {"Uploaded", "hero-user-micro"},
    "form" => {"From a form", "hero-clipboard-document-list-micro"},
    "chat" => {"From a chat", "hero-chat-bubble-left-micro"},
    "webhook" => {"From a webhook", "hero-bolt-micro"},
    "flow" => {"From a flow", "hero-arrow-path-micro"}
  }

  attr :file, :map, required: true
  attr :uses, :integer, required: true, doc: "how many executions and rows have it"
  attr :now, :any, required: true
  attr :patch, :string, required: true
  attr :selected, :boolean, default: false

  @spec file_card(map()) :: Phoenix.LiveView.Rendered.t()
  def file_card(assigns) do
    ~H"""
    <.link
      patch={@patch}
      aria-current={@selected && "true"}
      class={[
        "group block overflow-hidden rounded-lg border bg-card transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
        @selected && "border-primary ring-1 ring-primary"
      ]}
      data-role="file-card"
      data-id={@file.id}
    >
      <span class="relative block">
        <.file_picture
          type={@file.content_type}
          src={FileAccess.path(@file)}
          class="h-28 w-full"
          icon_class="size-9"
        />
        <span class="absolute right-1.5 top-1.5 flex gap-1">
          <.mark :if={shared?(@file, @now)} icon="hero-link-micro" title="Shared" />
          <.mark :if={@file.kept} icon="hero-bookmark-micro" title="Kept" />
        </span>
      </span>
      <span class="block space-y-1 px-3 py-2.5">
        <span class="block truncate text-sm font-medium" title={@file.name}>{@file.name}</span>
        <span class="flex items-center gap-1.5 text-2xs text-muted-foreground tabular-nums">
          <span>{Files.size_text(@file.size)}</span>
          <span aria-hidden="true">·</span>
          <span class="truncate">{since(@file.inserted_at, @now)}</span>
          <span :if={@uses > 0} class="ml-auto inline-flex items-center gap-0.5" title="Uses">
            <.icon name="hero-arrows-right-left-micro" class="size-3" /> {@uses}
          </span>
        </span>
      </span>
    </.link>
    """
  end

  attr :source, :string, required: true

  @doc "Where the file came from, with an icon."
  @spec file_source(map()) :: Phoenix.LiveView.Rendered.t()
  def file_source(assigns) do
    {label, icon} = @sources[assigns.source]
    assigns = assign(assigns, label: label, icon: icon)

    ~H"""
    <span class="inline-flex items-center gap-1.5" data-role="file-source">
      <.icon name={@icon} class="size-3.5 text-muted-foreground" /> {@label}
    </span>
    """
  end

  @spec shared?(Files.StoredFile.t(), DateTime.t()) :: boolean()
  def shared?(%{link_expires_at: nil}, _now), do: false
  def shared?(%{link_expires_at: time}, now), do: DateTime.after?(time, now)

  attr :icon, :string, required: true
  attr :title, :string, required: true

  defp mark(assigns) do
    ~H"""
    <span
      title={@title}
      class="flex size-5 items-center justify-center rounded-full bg-card/90 text-primary shadow-sm"
    >
      <.icon name={@icon} class="size-3" /><span class="sr-only">{@title}</span>
    </span>
    """
  end
end
