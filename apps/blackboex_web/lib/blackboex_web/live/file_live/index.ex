defmodule BlackboexWeb.FileLive.Index do
  @moduledoc """
  The files of a project: how much space they take, each one with its picture, and a panel at the
  side to see it, share it, keep it or delete it, and to know what uses it.

  All of what the page shows is in its URL: `kind`, `q`, `page` and `file`, the one that is open.
  Refreshes by itself, because people and flows also send files.
  """
  use BlackboexWeb, :live_view

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, __MODULE__}

  import BlackboexWeb.Components.Files.FileCard
  import BlackboexWeb.Components.Files.FileDrawer
  import BlackboexWeb.Components.Shared.FileChip, only: [kind_look: 1]
  import BlackboexWeb.Components.Shared.FileDrop
  import BlackboexWeb.Components.Shared.FilterTabs
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Shared.ProgressBar
  import BlackboexWeb.Components.UI.InlineInput

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias Blackboex.Policy
  alias BlackboexWeb.FileUploads
  alias Plug.Conn.Query

  @refresh_ms 15_000
  @kinds ["all" | ContentType.kinds()]
  @max_at_once 20

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

    {:ok,
     socket
     |> assign(
       page_title: "Files",
       base: project_path(scope, "/files"),
       project_path: project_path(scope, ""),
       can_add?: Policy.authorize?(:file_create, scope, scope.organization),
       max_space: Files.max_space()
     )
     |> FileUploads.allow(:files, scope.project.id, max: @max_at_once, progress: &arrived/3)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    view = %{
      kind: if(params["kind"] in @kinds, do: params["kind"], else: "all"),
      search: if(is_binary(params["q"]), do: params["q"], else: ""),
      page: read_page(params["page"])
    }

    {:noreply, socket |> assign(view: view) |> load() |> open(params["file"])}
  end

  @impl true
  def handle_info(:refresh, %{assigns: %{file: file}} = socket),
    do: {:noreply, socket |> load() |> open(file && file.id)}

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("search", %{"q" => search}, socket),
    do: {:noreply, go(socket, search: search, page: 1, file: nil)}

  def handle_event("close", _params, socket), do: {:noreply, go(socket, file: nil)}

  def handle_event("choose_file", _params, socket), do: {:noreply, socket}

  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

  def handle_event("share", %{"value" => days}, socket) when days in ~w(1 7 30) do
    {:noreply,
     with_file(socket, fn file ->
       {file, _url} = Files.share(Files.stop_sharing(file), String.to_integer(days))
       file
     end)}
  end

  def handle_event("stop_sharing", _params, socket),
    do: {:noreply, with_file(socket, &Files.stop_sharing/1)}

  def handle_event("keep", _params, socket),
    do: {:noreply, with_file(socket, &Files.keep(&1, not &1.kept))}

  def handle_event("delete_file", _params, socket) do
    if socket.assigns.file, do: Files.delete(socket.assigns.file)
    {:noreply, socket |> put_flash(:info, "File deleted.") |> go(file: nil)}
  end

  # ── Uploads ──────────────────────────────────────────────────

  # A file does not come as an event, so the policy is checked here
  defp arrived(:files, %{done?: true} = entry, socket) do
    scope = socket.assigns.current_scope

    result =
      consume_uploaded_entry(socket, entry, fn %{content: content} ->
        upload = %Files.Upload{name: entry.client_name, content: content}
        attrs = %{source: "person", kept: true, created_by_id: scope.user.id}

        {:ok,
         with(
           :ok <- Policy.authorize_and_track(:file_create, scope, scope.organization),
           do: Files.store(scope.project.id, upload, attrs)
         )}
      end)

    case result do
      {:ok, _file} ->
        {:noreply, load(socket)}

      {:error, problem} when is_binary(problem) ->
        {:noreply, put_flash(socket, :error, "#{entry.client_name} #{problem}.")}

      {:error, _forbidden} ->
        {:noreply, put_flash(socket, :error, "Not authorized.")}
    end
  end

  defp arrived(:files, _entry, socket), do: {:noreply, socket}

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-paper-clip" icon_class="text-accent-emerald" title="Files">
      <:actions>
        <div class="w-64" data-role="space">
          <.progress_bar
            label="Space"
            used={Files.size_text(@space)}
            limit={Files.size_text(@max_space)}
            percentage={@space * 100 / @max_space}
            color={if @space > @max_space * 0.9, do: "bg-warning", else: "bg-primary"}
          />
        </div>
      </:actions>
    </.page_header>

    <div class="flex min-h-0 flex-1">
      <div class="flex min-w-0 flex-1 flex-col">
        <div class="flex-1 space-y-5 overflow-y-auto p-6">
          <form
            :if={@can_add?}
            id="add-files"
            phx-change="choose_file"
            phx-submit="choose_file"
            data-role="add-files"
          >
            <.file_drop
              upload={@uploads.files}
              compact={@space > 0}
              hint={"They stay until somebody deletes them. Up to #{Files.size_text(Files.max_size())} each"}
            />
          </form>

          <div :if={@space > 0} class="space-y-3">
            <form id="file-search" phx-change="search" phx-submit="search" class="relative">
              <.icon
                name="hero-magnifying-glass"
                class="absolute left-3 top-2.5 size-4 text-muted-foreground"
              />
              <.inline_input
                type="search"
                name="q"
                value={@view.search}
                placeholder="Search by name"
                aria-label="Search"
                autocomplete="off"
                phx-debounce="250"
                class="pl-9"
              />
            </form>
            <.filter_tabs
              filters={filters(@view, @counts, @base)}
              active={@view.kind}
              label="Kind of file"
            />
          </div>

          <ul
            :if={@files != []}
            class={[
              "grid gap-4",
              if(@file,
                do: "grid-cols-2 xl:grid-cols-3",
                else: "grid-cols-2 md:grid-cols-3 xl:grid-cols-5"
              )
            ]}
            data-role="file-list"
          >
            <li :for={file <- @files}>
              <.file_card
                file={file}
                uses={@uses[file.id] || 0}
                now={@now}
                selected={@file != nil and @file.id == file.id}
                patch={page_url(@base, @view, file: file.id)}
              />
            </li>
          </ul>

          <.empty_state
            :if={@space == 0}
            icon="hero-paper-clip"
            icon_class="text-accent-emerald"
            title="No files yet"
            description="What people send in forms and chats comes here, and also what your flows receive from other systems. A file that nothing uses goes away by itself."
          />
          <.empty_state
            :if={@files == [] and @space > 0}
            compact
            class="pt-10"
            title="No file matches."
          />
        </div>
        <.pager page={@view.page} pages={@pages} path={&page_url(@base, @view, page: &1)} />
      </div>

      <.file_drawer
        :if={@file}
        file={@file}
        uses={@used_by}
        url={@file.link_expires_at && Files.shared_url(@file)}
        now={@now}
        project_path={@project_path}
      />
    </div>

    <.confirm_dialog
      :if={@confirm}
      title={@confirm.title}
      description={@confirm.description}
      variant={@confirm.variant}
      confirm_label={@confirm.confirm_label}
      on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
    />
    """
  end

  @impl BlackboexWeb.Hooks.ConfirmDialog
  def build_confirm("delete_file", params) do
    %{
      title: "Delete #{params["name"]}?",
      description:
        "There is no way back. What uses it still shows its name, but nobody can open it again.",
      variant: :danger,
      confirm_label: "Delete file",
      event: "delete_file",
      meta: %{}
    }
  end

  def build_confirm(_action, _params), do: nil

  # ── Data ─────────────────────────────────────────────────────

  defp load(%{assigns: %{view: view, current_scope: %{project: project}}} = socket) do
    counts = Files.counts(project.id, view.search)
    files = Files.list(project.id, kind: view.kind, search: view.search, page: view.page)

    assign(socket,
      now: DateTime.utc_now(),
      counts: counts,
      files: files,
      uses: Files.use_counts(files),
      pages: Files.pages(counts[view.kind]),
      space: Files.used_space(project.id)
    )
  end

  defp open(socket, nil), do: assign(socket, file: nil, used_by: nil)

  defp open(socket, id) do
    case Files.get(socket.assigns.current_scope.project.id, id) do
      nil -> assign(socket, file: nil, used_by: nil)
      file -> assign(socket, file: Files.with_author(file), used_by: Files.uses(file))
    end
  end

  defp with_file(%{assigns: %{file: nil}} = socket, _fun), do: socket

  defp with_file(%{assigns: %{file: file}} = socket, fun) do
    case Files.get(file.project_id, file.id) do
      nil -> socket |> put_flash(:error, "This file no longer exists.") |> go(file: nil)
      file -> socket |> assign(file: file |> fun.() |> Files.with_author()) |> load()
    end
  end

  defp filters(view, counts, base) do
    for kind <- @kinds do
      kind
      |> look()
      |> Map.merge(%{
        key: kind,
        count: counts[kind],
        path: page_url(base, view, kind: kind, page: 1)
      })
    end
  end

  defp look("all"), do: %{label: "All", icon: "hero-squares-2x2", icon_class: "text-primary"}
  defp look("image"), do: %{kind_look("image") | label: "Images"}
  defp look("document"), do: %{kind_look("document") | label: "Documents"}
  defp look(kind), do: kind_look(kind)

  defp go(%{assigns: %{base: base, view: view}} = socket, changes),
    do: push_patch(socket, to: page_url(base, view, changes))

  defp page_url(base, view, changes) do
    view = Map.merge(view, Map.new(changes))

    query =
      %{
        "kind" => if(view.kind != "all", do: view.kind),
        "q" => view.search,
        "page" => if(view.page > 1, do: view.page),
        "file" => view[:file]
      }
      |> Map.reject(fn {_name, value} -> value in [nil, ""] end)

    if query == %{}, do: base, else: "#{base}?#{Query.encode(query)}"
  end
end
