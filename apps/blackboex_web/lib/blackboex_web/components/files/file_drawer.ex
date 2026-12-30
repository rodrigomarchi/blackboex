defmodule BlackboexWeb.Components.Files.FileDrawer do
  @moduledoc "The panel of one file: what it looks like, who can open it, and what uses it."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Files.FileCard
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Interfaces.Uses, only: [flow_status: 1]
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ToggleGrid
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.Components.UI.Switch

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias BlackboexWeb.FileAccess

  attr :file, :map, required: true
  attr :uses, :map, required: true, doc: "from `Files.uses/1`"
  attr :url, :string, default: nil, doc: "the address of a shared file"
  attr :now, :any, required: true
  attr :project_path, :string, required: true

  @doc "Events: `share` with days, `stop_sharing`, `keep`, `close`, and the dialog of `delete_file`."
  @spec file_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def file_drawer(assigns) do
    %{file: file, uses: uses, now: now} = assigns

    assigns =
      assign(assigns,
        kind: ContentType.kind(file.content_type),
        path: FileAccess.path(file),
        shared?: shared?(file, now),
        used?: Enum.any?(uses, fn {_kind, uses} -> uses != [] end)
      )

    ~H"""
    <.drawer
      title={@file.name}
      icon={kind_look(@kind).icon}
      icon_class={"bg-muted #{kind_look(@kind).icon_class}"}
      on_close="close"
      body_class="flex flex-col"
      data-role="file-drawer"
    >
      <div class="flex-1 space-y-6 p-4">
        <.preview kind={@kind} file={@file} path={@path} />

        <dl class="grid grid-cols-2 gap-x-4 gap-y-3 text-xs">
          <.fact label="Type">{@file.content_type}</.fact>
          <.fact label="Size">{Files.size_text(@file.size)}</.fact>
          <.fact label="Came"><.file_source source={@file.source} /></.fact>
          <.fact :if={@file.created_by} label="Who">{@file.created_by.email}</.fact>
          <.fact label="When">{since(@file.inserted_at, @now)}</.fact>
        </dl>

        <section class="space-y-3 border-t pt-4" data-role="sharing">
          <.section_heading icon="hero-link" icon_class="size-4 text-accent-sky">
            Share
          </.section_heading>
          <%= if @shared? do %>
            <.copy_link url={@url} />
            <div class="flex items-center justify-between">
              <.hint icon="hero-clock-mini">
                Anyone with it can open the file. It ends {until(@file.link_expires_at, @now)}.
              </.hint>
              <.button variant="ghost-muted" size="compact" phx-click="stop_sharing">Stop</.button>
            </div>
          <% else %>
            <.hint>
              Now only people of the project can open it. Create an address that works for:
            </.hint>
            <.toggle_grid
              options={[{"1", "1 day"}, {"7", "7 days"}, {"30", "30 days"}]}
              selected={[]}
              event="share"
              field="days"
            />
          <% end %>
        </section>

        <section class="space-y-3 border-t pt-4" data-role="uses">
          <.section_heading icon="hero-arrows-right-left" icon_class="size-4 text-accent-violet">
            Used by
          </.section_heading>
          <ul :if={@used?} class="divide-y rounded-lg border text-sm">
            <li :for={execution <- @uses.executions}>
              <.link
                navigate={"#{@project_path}/flows/#{execution.flow_id}/edit?execution=#{execution.id}"}
                class="flex items-center gap-2 px-3 py-2 hover:bg-muted/40"
              >
                <.flow_status status={execution.status} label={false} />
                <span class="min-w-0 flex-1 truncate">{execution.flow.name}</span>
                <span class="text-2xs text-muted-foreground">
                  {since(execution.inserted_at, @now)}
                </span>
              </.link>
            </li>
            <li :for={row <- @uses.rows}>
              <.link
                navigate={"#{@project_path}/tables/#{row.table_id}?open=#{row.id}"}
                class="flex items-center gap-2 px-3 py-2 hover:bg-muted/40"
              >
                <.icon name="hero-table-cells-mini" class="size-3.5 text-accent-teal" />
                <span class="min-w-0 flex-1 truncate">{row.table.name}</span>
                <span class="text-2xs text-muted-foreground">Row</span>
              </.link>
            </li>
            <li :for={test_case <- @uses.cases}>
              <.link
                navigate={"#{@project_path}/flows/#{test_case.flow_id}/quality?case=#{test_case.id}"}
                class="flex items-center gap-2 px-3 py-2 hover:bg-muted/40"
              >
                <.icon name="hero-check-badge-mini" class="size-3.5 text-accent-violet" />
                <span class="min-w-0 flex-1 truncate">{test_case.flow.name}: {test_case.name}</span>
                <span class="text-2xs text-muted-foreground">Quality test</span>
              </.link>
            </li>
            <li :for={document <- @uses.documents}>
              <.link
                navigate={"#{@project_path}/knowledge/#{document.collection_id}?open=#{document.id}"}
                class="flex items-center gap-2 px-3 py-2 hover:bg-muted/40"
              >
                <.icon name="hero-book-open-mini" class="size-3.5 text-accent-amber" />
                <span class="min-w-0 flex-1 truncate">{document.collection.name}</span>
                <span class="text-2xs text-muted-foreground">Document</span>
              </.link>
            </li>
          </ul>
          <.hint :if={!@used? and @file.kept}>Nothing uses it now.</.hint>
          <.hint :if={!@used? and !@file.kept} tone="warning">
            Nothing uses it now, so it goes away by itself.
          </.hint>
          <div class="flex items-center gap-3">
            <.switch
              checked={@file.kept}
              label="Keep it, also when nothing uses it"
              phx-click="keep"
              data-role="keep"
            />
            <span class="text-xs">Keep it, also when nothing uses it</span>
          </div>
        </section>
      </div>

      <div class="sticky bottom-0 flex items-center gap-2 border-t bg-card p-4">
        <.button variant="primary" class="flex-1" href={"#{@path}?download=1"}>
          <.icon name="hero-arrow-down-tray" class="size-4" /> Download
        </.button>
        <.button
          variant="ghost-muted"
          size="icon"
          phx-click="request_confirm"
          phx-value-action="delete_file"
          phx-value-name={@file.name}
          title="Delete file"
          aria-label="Delete file"
          class="hover:text-destructive"
        >
          <.icon name="hero-trash" class="size-4" />
        </.button>
      </div>
    </.drawer>
    """
  end

  attr :kind, :string, required: true
  attr :file, :map, required: true
  attr :path, :string, required: true

  defp preview(%{kind: "image"} = assigns) do
    ~H"""
    <a href={@path} target="_blank" rel="noopener" title="Open it in another tab" class="block">
      <img
        src={@path}
        alt={@file.name}
        class="max-h-72 w-full rounded-lg border bg-muted/30 object-contain"
      />
    </a>
    """
  end

  defp preview(%{kind: "pdf"} = assigns) do
    ~H"""
    <iframe
      id={"preview-#{@file.id}"}
      src={"#{@path}#toolbar=0&navpanes=0"}
      title={@file.name}
      phx-update="ignore"
      class="h-80 w-full rounded-lg border bg-muted/30"
    />
    """
  end

  defp preview(assigns) do
    ~H"""
    <.file_picture type={@file.content_type} class="h-28 w-full rounded-lg" icon_class="size-10" />
    """
  end

  attr :label, :string, required: true
  slot :inner_block, required: true

  defp fact(assigns) do
    ~H"""
    <div class="min-w-0">
      <dt class="text-muted-foreground">{@label}</dt>
      <dd class="mt-0.5 truncate">{render_slot(@inner_block)}</dd>
    </div>
    """
  end
end
