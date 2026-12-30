defmodule BlackboexWeb.Components.Shared.FileChip do
  @moduledoc """
  A file inside a text, a row or a message: what it is, its name and its size, and a click opens
  it. An image shows itself.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias BlackboexWeb.FileAccess

  @kinds %{
    "image" => {"Image", "hero-photo", "text-accent-emerald", "bg-accent-emerald/10"},
    "pdf" => {"PDF", "hero-document-text", "text-accent-rose", "bg-accent-rose/10"},
    "document" => {"Document", "hero-document", "text-accent-sky", "bg-accent-sky/10"},
    "other" => {"Other", "hero-paper-clip", "text-muted-foreground", "bg-muted"}
  }

  attr :file, :map, required: true, doc: "its reference, from `Files.reference/1`"

  attr :path, :any,
    default: nil,
    doc: "receives the reference. By default the address for the people of the project"

  attr :size, :string, values: ~w(sm md), default: "md"
  attr :class, :any, default: nil

  @spec file_chip(map()) :: Phoenix.LiveView.Rendered.t()
  def file_chip(assigns) do
    assigns = assign(assigns, :href, (assigns.path || (&FileAccess.path/1)).(assigns.file))

    ~H"""
    <a
      href={@href}
      target="_blank"
      rel="noopener"
      title={"Open #{@file["name"]}"}
      data-role="file"
      class={
        classes([
          "relative z-10 inline-flex max-w-full items-center gap-2 rounded-lg border bg-card align-middle text-foreground transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
          if(@size == "sm", do: "py-0.5 pl-0.5 pr-2 text-xs", else: "py-1 pl-1 pr-3 text-sm"),
          @class
        ])
      }
    >
      <.file_picture
        type={@file["type"]}
        src={@href}
        class={if @size == "sm", do: "size-5 rounded", else: "size-9 rounded-md"}
        icon_class={if @size == "sm", do: "size-3", else: "size-4"}
      />
      <span class="min-w-0 truncate font-medium">{@file["name"]}</span>
      <span class="shrink-0 text-2xs text-muted-foreground tabular-nums">{size(@file["size"])}</span>
    </a>
    """
  end

  attr :files, :list, required: true, doc: "references"
  attr :path, :any, default: nil
  attr :size, :string, default: "md"
  attr :class, :any, default: nil

  @doc "Many of them. Nothing when there are none."
  @spec file_chips(map()) :: Phoenix.LiveView.Rendered.t()
  def file_chips(assigns) do
    ~H"""
    <div :if={@files != []} class={classes(["flex flex-wrap gap-2", @class])} data-role="files">
      <.file_chip :for={file <- @files} file={file} path={@path} size={@size} />
    </div>
    """
  end

  attr :type, :string, required: true
  attr :src, :string, default: nil, doc: "the address of an image"
  attr :class, :any, default: "size-9 rounded-md"
  attr :icon_class, :any, default: "size-4"

  @doc "The image, or the icon of its kind."
  @spec file_picture(map()) :: Phoenix.LiveView.Rendered.t()
  def file_picture(assigns) do
    kind = ContentType.kind(assigns.type || "")
    {_label, icon, color, background} = @kinds[kind]
    assigns = assign(assigns, icon: icon, color: color, background: background, kind: kind)

    ~H"""
    <span class={
      classes([
        "flex shrink-0 items-center justify-center overflow-hidden",
        @background,
        @color,
        @class
      ])
    }>
      <img
        :if={@kind == "image" and @src}
        src={@src}
        alt=""
        loading="lazy"
        class="size-full object-cover"
      />
      <.icon :if={@kind != "image" or !@src} name={@icon} class={@icon_class} />
    </span>
    """
  end

  @doc "The name, the icon and the color of a kind of file."
  @spec kind_look(ContentType.kind()) :: %{
          label: String.t(),
          icon: String.t(),
          icon_class: String.t()
        }
  def kind_look(kind) do
    {label, icon, color, _background} = @kinds[kind]
    %{label: label, icon: icon, icon_class: color}
  end

  defp size(size) when is_integer(size), do: Files.size_text(size)
  defp size(_unknown), do: nil
end
