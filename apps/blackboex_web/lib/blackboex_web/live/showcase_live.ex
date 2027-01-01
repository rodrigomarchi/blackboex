defmodule BlackboexWeb.ShowcaseLive do
  @moduledoc "Design system showcase — visual documentation for all UI components."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Modal

  alias BlackboexWeb.Showcase.Sections
  alias BlackboexWeb.UploadToMemory

  @categories [
    foundation: "Foundation",
    ui: "UI Components",
    shared: "Shared",
    editor: "Editor",
    flow_editor: "Flow Editor"
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(section: "tokens", show_modal: false)
     |> allow_upload(:files, accept: :any, max_entries: 5, writer: &UploadToMemory.writer/3)
     |> allow_upload(:photo, accept: ~w(.png .jpg), writer: &UploadToMemory.writer/3)}
  end

  @impl true
  def handle_params(%{"section" => section}, _uri, socket) do
    if section_module(section) do
      {:noreply,
       assign(socket,
         section: section,
         page_title: section_title(section) <> " — Showcase"
       )}
    else
      {:noreply, push_navigate(socket, to: "/showcase/tokens")}
    end
  end

  def handle_params(_params, _uri, socket) do
    {:noreply, push_navigate(socket, to: "/showcase/tokens")}
  end

  @impl true
  def handle_event("open_modal", _, socket), do: {:noreply, assign(socket, show_modal: true)}
  def handle_event("close_modal", _, socket), do: {:noreply, assign(socket, show_modal: false)}

  def handle_event("cancel_file", %{"upload" => upload, "ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, if(upload == "photo", do: :photo, else: :files), ref)}

  def handle_event("noop", _, socket), do: {:noreply, socket}
  def handle_event(_, _, socket), do: {:noreply, socket}

  defp section_title(slug) do
    {_, title, _, _} = List.keyfind(sections(), slug, 0)
    title
  end

  defp section_module(slug) do
    case List.keyfind(sections(), slug, 0) do
      {_, _, _, module} -> module
      nil -> nil
    end
  end

  defp sections_by_category do
    grouped = Enum.group_by(sections(), fn {_, _, category, _} -> category end)
    for {category, label} <- @categories, do: {label, grouped[category]}
  end

  # A function and not a module attribute, which would recompile this page and its
  # dependents on each change of a section
  defp sections do
    [
      {"tokens", "Design Tokens", :foundation, Sections.Tokens},
      {"typography", "Typography", :foundation, Sections.Typography},
      {"button", "Button", :ui, Sections.Button},
      {"badge", "Badge", :ui, Sections.Badge},
      {"card", "Card", :ui, Sections.Card},
      {"input", "Input", :ui, Sections.Input},
      {"label", "Label", :ui, Sections.Label},
      {"field-label", "Field Label", :ui, Sections.FieldLabel},
      {"modal", "Modal", :ui, Sections.Modal},
      {"dropdown-menu", "Dropdown Menu", :ui, Sections.DropdownMenu},
      {"table", "Table", :ui, Sections.DataTable},
      {"spinner", "Spinner", :ui, Sections.Spinner},
      {"switch", "Switch", :ui, Sections.Switch},
      {"status-dot", "Status Dot", :ui, Sections.StatusDot},
      {"alert-banner", "Alert Banner", :ui, Sections.AlertBanner},
      {"action-row", "Action Row", :ui, Sections.ActionRow},
      {"section-heading", "Section Heading", :ui, Sections.SectionHeading},
      {"disclosure", "Disclosure", :ui, Sections.Disclosure},
      {"header", "Header", :ui, Sections.PageHeader},
      {"icon", "Icon", :ui, Sections.IconShowcase},
      {"inline-input", "Inline Input", :ui, Sections.InlineInput},
      {"inline-textarea", "Inline Textarea", :ui, Sections.InlineTextarea},
      {"inline-select", "Inline Select", :ui, Sections.InlineSelect},
      {"form-field", "Form Field", :ui, Sections.FormFieldShowcase},
      {"confirm-dialog", "Confirm Dialog", :ui, Sections.ConfirmDialogShowcase},
      {"flash", "Flash", :ui, Sections.FlashShowcase},
      {"stat-card", "Stat Card", :shared, Sections.StatCard},
      {"stat-mini", "Stat Mini", :shared, Sections.StatMini},
      {"stat-grid", "Stat Grid", :shared, Sections.StatGrid},
      {"stat-chip", "Stat Chip", :shared, Sections.StatChip},
      {"panel", "Panel", :shared, Sections.PanelShowcase},
      {"page", "Page", :shared, Sections.PageShowcase},
      {"empty-state", "Empty State", :shared, Sections.EmptyState},
      {"list-row", "List Row", :shared, Sections.ListRow},
      {"form-actions", "Form Actions", :shared, Sections.FormActions},
      {"editor-tab-panel", "Editor Tab Panel", :shared, Sections.EditorTabPanel},
      {"charts", "Charts", :shared, Sections.Charts},
      {"underline-tabs", "Underline Tabs", :shared, Sections.UnderlineTabs},
      {"settings-tabs", "Settings Tabs", :shared, Sections.SettingsTabs},
      {"titled-panel", "Titled Panel", :shared, Sections.TitledPanel},
      {"limit-bar", "Limit Bar", :shared, Sections.LimitBar},
      {"description-list", "Description List", :shared, Sections.DescriptionList},
      {"progress-bar", "Progress Bar", :shared, Sections.ProgressBar},
      {"icon-badge", "Icon Badge", :shared, Sections.IconBadge},
      {"inline-code", "Inline Code", :shared, Sections.InlineCode},
      {"drawer", "Drawer", :shared, Sections.Drawer},
      {"choice-tiles", "Choice Tiles", :shared, Sections.ChoiceTiles},
      {"permission-list", "Permission List", :shared, Sections.PermissionList},
      {"data-view", "Data View", :shared, Sections.DataView},
      {"document", "Document", :shared, Sections.Document},
      {"toggle-grid", "Toggle Grid", :shared, Sections.ToggleGrid},
      {"form-section", "Form Section", :shared, Sections.FormSection},
      {"hint", "Hint", :shared, Sections.Hint},
      {"view-only", "View only", :shared, Sections.ViewOnly},
      {"local-time", "Local time", :shared, Sections.LocalTime},
      {"how-to", "How To", :shared, Sections.HowTo},
      {"value-field", "Value Field", :shared, Sections.ValueField},
      {"file-chip", "File Chip", :shared, Sections.FileChip},
      {"file-drop", "File Drop", :shared, Sections.FileDrop},
      {"link-tabs", "Link Tabs", :shared, Sections.LinkTabs},
      {"pictures", "Pictures", :shared, Sections.Pictures},
      {"thing-header", "Thing Header", :shared, Sections.ThingHeader},
      {"thing-list", "Thing List", :shared, Sections.ThingList},
      {"filter-tabs", "Filter Tabs", :shared, Sections.FilterTabs},
      {"copy-link", "Copy Link", :shared, Sections.CopyLink},
      {"mini-bars", "Mini Bars", :shared, Sections.MiniBars},
      {"breakdown", "Breakdown", :shared, Sections.Breakdown},
      {"month-nav", "Month Nav", :shared, Sections.MonthNav},
      {"spending-banner", "Spending Banner", :shared, Sections.SpendingBanner},
      {"pager", "Pager", :shared, Sections.Pager},
      {"color-swatches", "Color Swatches", :shared, Sections.ColorSwatches},
      {"qr-code", "QR Code", :shared, Sections.QrCode},
      {"activity-feed", "Activity Feed", :shared, Sections.ActivityFeed},
      {"site-preview", "Site Preview", :shared, Sections.SitePreview},
      {"outcome", "Outcome", :shared, Sections.Outcome},
      {"text_diff", "Text Diff", :shared, Sections.TextDiff},
      {"link-tile", "Link Tile", :shared, Sections.LinkTile},
      {"item-picker", "Item Picker", :shared, Sections.ItemPicker},
      {"clock-dial", "Clock Dial", :shared, Sections.ClockDial},
      {"day-timeline", "Day Timeline", :shared, Sections.DayTimeline},
      {"status-strip", "Status Strip", :shared, Sections.StatusStrip},
      {"day-calendar", "Day Calendar", :shared, Sections.DayCalendar},
      {"upcoming-list", "Upcoming List", :shared, Sections.UpcomingList},
      {"plain-key-banner", "Plain Key Banner", :shared, Sections.PlainKeyBanner},
      {"code-editor-field", "Code Editor Field", :shared, Sections.CodeEditorField},
      {"code-viewer", "Code Viewer", :editor, Sections.CodeViewer},
      {"code-label", "Code Label", :editor, Sections.CodeLabel},
      {"validation-dashboard", "Validation Dashboard", :editor, Sections.ValidationDashboard},
      {"file-tree", "File Tree", :editor, Sections.FileTree},
      {"status-bar", "Status Bar", :editor, Sections.StatusBar},
      {"editor-overview", "Editor Overview", :editor, Sections.EditorOverview},
      {"json-preview-modal", "JSON Preview Modal", :flow_editor, Sections.JsonPreviewModal},
      {"transfer-plan", "Transfer Plan", :flow_editor, Sections.TransferPlan},
      {"quality", "Quality", :flow_editor, Sections.Quality},
      {"run-modal", "Run Modal", :flow_editor, Sections.RunModal},
      {"flow-editor-overview", "Flow Editor Overview", :flow_editor, Sections.FlowEditorOverview}
    ]
  end

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:sections_by_cat, sections_by_category())
      |> assign(:section_module, section_module(assigns.section))

    ~H"""
    <div class="flex h-screen overflow-hidden">
      <%!-- Sidebar --%>
      <aside class="w-52 shrink-0 border-r bg-card flex flex-col">
        <div class="px-4 py-3 border-b shrink-0">
          <p class="text-sm font-semibold">Design System</p>
          <p class="text-2xs text-muted-foreground">Component Showcase</p>
        </div>
        <nav class="p-2 flex-1 overflow-y-auto py-3 space-y-4">
          <div :for={{label, sections} <- @sections_by_cat}>
            <p class="px-2 mb-1 text-2xs font-medium text-muted-foreground uppercase tracking-wider">
              {label}
            </p>
            <%= for {slug, title, _, _} <- sections do %>
              <.link
                navigate={"/showcase/#{slug}"}
                class={[
                  "flex items-center gap-2 px-2 py-1.5 rounded-md text-sm transition-colors",
                  @section == slug && "bg-accent text-accent-foreground font-medium",
                  @section != slug &&
                    "text-muted-foreground hover:bg-accent hover:text-accent-foreground"
                ]}
              >
                {title}
              </.link>
            <% end %>
          </div>
        </nav>
      </aside>

      <%!-- Content --%>
      <main class="flex-1 overflow-y-auto">
        <div class="max-w-4xl mx-auto p-8 space-y-12">
          {@section_module.render(assigns)}
        </div>
      </main>

      <%!-- Modal (for modal section demo) --%>
      <.modal :if={@show_modal} show={@show_modal} on_close="close_modal" title="Example Modal">
        <p class="text-sm text-muted-foreground">
          This is example modal content. Modals are rendered with a backdrop and support a close action.
        </p>
        <div class="mt-4 flex justify-end gap-2">
          <.button variant="outline" phx-click="close_modal">Cancel</.button>
          <.button variant="primary" phx-click="close_modal">Confirm</.button>
        </div>
      </.modal>
    </div>
    """
  end
end
