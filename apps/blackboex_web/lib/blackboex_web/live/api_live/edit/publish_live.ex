defmodule BlackboexWeb.ApiLive.Edit.PublishLive do
  @moduledoc false

  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.ApiLive.Edit.PublishLiveHelpers}

  import BlackboexWeb.ApiLive.Edit.EditorShell
  import BlackboexWeb.ApiLive.Edit.PublishLiveComponents
  import BlackboexWeb.Components.Shared.PlainKeyBanner

  alias Blackboex.Apis
  alias Blackboex.Apis.Analytics
  alias Blackboex.Apis.Keys
  alias BlackboexWeb.ApiLive.Edit.Helpers
  alias BlackboexWeb.ApiLive.Edit.Shared

  @impl true
  def mount(params, _session, socket) do
    case Shared.load_api(socket, params) do
      {:ok, socket} -> {:ok, init_assigns(socket)}
      {:error, socket} -> {:ok, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.editor_shell {Shared.shell_assigns(assigns)} active_tab="publish">
      <.editor_tab_panel max_width="3xl" padding="sm">
        <.plain_key_banner :if={@plain_key} plain_key={@plain_key} />
        <.status_header
          api={@api}
          org={@org}
          project={@project}
          published_version={@published_version}
        />

        <%= if @api.status == "draft" do %>
          <p class="text-muted-description">
            Save the code to compile it. Then you can publish.
          </p>
        <% end %>

        <%= if @api.status == "compiled" do %>
          <p class="text-muted-description">
            Ready to publish. Until then, only members of the project can call it. {if @api.requires_auth and
                                                                                         @keys_summary.active_count ==
                                                                                           0,
                                                                                       do:
                                                                                         "Its first API key is created together, and shown once."}
          </p>
        <% end %>

        <.version_timeline
          versions={@versions}
          published_version={@published_version}
          api_status={@api.status}
        />

        <%= if @api.status == "published" && @metrics do %>
          <.metrics_grid metrics={@metrics} />
        <% end %>

        <.auth_section api={@api} keys_summary={@keys_summary} org={@org} project={@project} />

        <%= if @api.status in ["compiled", "published"] do %>
          <.docs_section org={@org} project={@project} api={@api} />
        <% end %>
      </.editor_tab_panel>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm[:variant] || :warning}
        confirm_label={@confirm[:confirm_label] || "Confirm"}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />
    </.editor_shell>
    """
  end

  # ── Events: publish actions ──────────────────────────────────────────

  @impl true
  def handle_event("publish", _params, socket) do
    %{api: api, org: org} = socket.assigns

    case Apis.publish(api, org) do
      {:ok, api} -> {:noreply, published(socket, api, "API published")}
      {:error, reason} -> {:noreply, not_published(socket, reason)}
    end
  end

  def handle_event("unpublish", _params, socket) do
    case Apis.unpublish(socket.assigns.api) do
      {:ok, updated_api} ->
        {:noreply,
         socket
         |> assign(api: updated_api, published_version: nil, metrics: nil)
         |> put_flash(:info, "API unpublished")}

      {:error, :not_published} ->
        {:noreply, put_flash(socket, :error, "API is not published")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Failed to unpublish API")}
    end
  end

  def handle_event("publish_version", %{"number" => number}, socket) do
    %{api: api, org: org, current_scope: scope} = socket.assigns

    with {number, ""} <- Integer.parse(to_string(number)),
         {:ok, api} <- Apis.publish_version(api, org, number, scope.user.id) do
      {:noreply, published(socket, api, "Version #{number} answers the calls now")}
    else
      {:error, reason} -> {:noreply, not_published(socket, reason)}
      _not_a_number -> {:noreply, not_published(socket, :version_not_found)}
    end
  end

  def handle_event("view_version", %{"number" => number_str}, socket) do
    with {number, ""} <- Integer.parse(to_string(number_str)),
         %{} = version <- Apis.get_version(socket.assigns.api.id, number) do
      {:noreply, assign(socket, selected_version: version)}
    else
      _other -> {:noreply, put_flash(socket, :error, "Version not found")}
    end
  end

  def handle_event("clear_version_view", _params, socket) do
    {:noreply, assign(socket, selected_version: nil)}
  end

  def handle_event("save_publish_settings", params, socket) do
    attrs = %{
      requires_auth: params["requires_auth"] == "true",
      visibility: if(params["public_page"] == "true", do: "public", else: "private")
    }

    case Apis.update_api(socket.assigns.api, attrs) do
      {:ok, api} ->
        {:noreply,
         socket
         |> assign(api: api)
         |> first_key()
         |> put_flash(:info, "Settings saved")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Failed to save settings")}
    end
  end

  def handle_event("dismiss_flash", _params, socket),
    do: {:noreply, assign(socket, plain_key: nil)}

  def handle_event("copy_url", _params, socket), do: Shared.copy_url(socket)

  # ── Private ──────────────────────────────────────────────────────────

  @spec init_assigns(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  defp init_assigns(socket) do
    api = socket.assigns.api

    socket
    |> assign(
      metrics: nil,
      plain_key: nil,
      published_version: Apis.published_version(api),
      keys_summary: Keys.keys_summary(api.id)
    )
    |> load_metrics(api)
  end

  @spec load_metrics(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  defp load_metrics(socket, %{status: "published"} = api) do
    api_id = api.id

    metrics = %{
      count_24h: Analytics.invocations_count(api_id, period: :day),
      success_rate: Analytics.success_rate(api_id, period: :day),
      avg_latency: Analytics.avg_latency(api_id, period: :day),
      error_count: Analytics.error_count(api_id, period: :day)
    }

    assign(socket, metrics: metrics)
  end

  defp load_metrics(socket, _api), do: socket

  defp published(socket, api, message) do
    socket
    |> assign(
      api: api,
      published_version: Apis.published_version(api),
      versions: Apis.list_versions(api.id),
      selected_version: nil,
      validation_report: Helpers.restore_validation_report(api.validation_report)
    )
    |> first_key()
    |> load_metrics(api)
    |> put_flash(:info, message)
  end

  # A published API that asks for a key needs one. It is only shown here
  defp first_key(%{assigns: %{api: %{status: "published"} = api}} = socket) do
    case Keys.create_first_key(api) do
      {:ok, nil} -> socket
      {:ok, key} -> assign(socket, plain_key: key, keys_summary: Keys.keys_summary(api.id))
      {:error, _changeset} -> put_flash(socket, :error, "The API key could not be created.")
    end
  end

  defp first_key(socket), do: socket

  defp not_published(socket, reason), do: put_flash(socket, :error, problem(reason))

  defp problem(:not_compiled), do: "Save the code first: only code that compiles is published."
  defp problem(:version_not_found), do: "Version not found."

  defp problem({:compilation, [error | _more]}),
    do: "This version does not compile any more: #{error}"

  defp problem(_reason), do: "The API could not be published."
end
