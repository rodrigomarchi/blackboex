defmodule BlackboexWeb.OrgMemberLive.Index do
  @moduledoc """
  Organization member management.
  Lists members with roles; owners can edit roles and remove members.
  """

  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, __MODULE__}

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Modal
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.Switch

  alias Blackboex.Mailer
  alias Blackboex.Organizations
  alias Blackboex.TwoSteps

  require Logger

  @impl true
  def mount(_params, _session, socket) do
    org = socket.assigns.current_scope.organization
    current_user = socket.assigns.current_scope.user
    members = if org, do: Organizations.list_memberships(org), else: []

    current_membership =
      if org, do: Organizations.get_user_membership(org, current_user), else: nil

    is_owner = current_membership != nil and current_membership.role == :owner

    {:ok,
     socket
     |> assign(:page_title, "Members")
     |> assign(:org, org)
     |> assign(:members, members)
     |> assign(:is_owner, is_owner)
     |> assign(:show_invite_modal, false)
     |> assign(:invite_link, nil)
     |> assign(:invite_sent, false)
     |> assign(:invite_form, build_invite_form(%{}))
     |> load_two_steps()}
  end

  # Only who can change it has to know who does not have it
  defp load_two_steps(%{assigns: %{is_owner: true, org: org, members: members}} = socket) do
    owner = socket.assigns.current_scope.user
    on = TwoSteps.members_on(org)

    resettable =
      for m <- members, m.user_id in on, TwoSteps.can_turn_off_for?(owner, m.user), do: m.user_id

    assign(socket, two_steps: %{on: on, resettable: resettable})
  end

  defp load_two_steps(socket), do: assign(socket, two_steps: nil)

  @impl true
  def handle_event("require_two_steps", _params, socket) do
    %{org: org, current_scope: %{user: user}} = socket.assigns

    case TwoSteps.set_required(org, user, !org.require_two_steps) do
      {:ok, org} ->
        {:noreply, assign(socket, :org, org)}

      {:error, :turn_on_first} ->
        {:noreply, put_flash(socket, :error, "First turn it on in your account.")}
    end
  end

  def handle_event("turn_off_two_steps", %{"id" => id}, socket) do
    %{org: org, members: members, current_scope: %{user: owner}} = socket.assigns

    with %{user: person} <- Enum.find(members, &(&1.id == id)),
         :ok <- TwoSteps.turn_off_for(org, owner, person) do
      {:noreply,
       socket
       |> load_two_steps()
       |> put_flash(:info, "#{person.email} can log in without a code.")}
    else
      _not_found_or_not_allowed -> {:noreply, put_flash(socket, :error, "You cannot change it.")}
    end
  end

  @impl true
  def handle_event("remove_member", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.members, &(&1.id == id)) do
      nil -> {:noreply, put_flash(socket, :error, "Member not found")}
      membership -> do_remove_member(socket, membership)
    end
  end

  @impl true
  def handle_event("update_role", %{"membership_id" => id, "role" => role}, socket) do
    case Enum.find(socket.assigns.members, &(&1.id == id)) do
      nil -> {:noreply, socket}
      membership -> do_update_role(socket, membership, role)
    end
  end

  @impl true
  def handle_event("open_invite_modal", _params, socket) do
    {:noreply,
     socket
     |> assign(:show_invite_modal, true)
     |> assign(:invite_link, nil)
     |> assign(:invite_form, build_invite_form(%{}))}
  end

  @impl true
  def handle_event("copy_invite_link", _params, socket) do
    {:noreply, push_event(socket, "copy_to_clipboard", %{text: socket.assigns.invite_link})}
  end

  @impl true
  def handle_event("close_invite_modal", _params, socket) do
    {:noreply, assign(socket, :show_invite_modal, false)}
  end

  @impl true
  def handle_event("send_invite", %{"invitation" => params}, socket) do
    role = parse_role(params["role"])
    inviter = socket.assigns.current_scope.user

    case Organizations.invite_member(socket.assigns.org, inviter, %{
           email: params["email"],
           role: role
         }) do
      {:ok, %{invitation: invitation, raw_token: raw_token}} ->
        link = url(~p"/invitations/#{raw_token}")
        {:noreply, assign(socket, invite_link: link, invite_sent: send_email(invitation, link))}

      {:error, changeset} ->
        {:noreply, assign(socket, :invite_form, to_form(changeset, as: :invitation))}
    end
  end

  defp send_email(invitation, link) do
    case Organizations.deliver_invitation(invitation, link) do
      {:ok, _email} ->
        Mailer.configured?()

      {:error, reason} ->
        Logger.warning("Invitation email failed: #{inspect(reason)}")
        false
    end
  end

  defp parse_role("admin"), do: :admin
  defp parse_role(_), do: :member

  defp build_invite_form(params) do
    types = %{email: :string, role: :string}

    {%{role: "member"}, types}
    |> Ecto.Changeset.cast(params, Map.keys(types))
    |> Map.put(:action, nil)
    |> to_form(as: :invitation)
  end

  defp do_remove_member(socket, membership) do
    case Organizations.remove_member(socket.assigns.org, membership) do
      {:ok, _} ->
        members = Enum.reject(socket.assigns.members, &(&1.id == membership.id))
        {:noreply, assign(socket, members: members)}

      {:error, :last_owner} ->
        {:noreply, put_flash(socket, :error, "Cannot remove the last owner of this organization")}
    end
  end

  defp do_update_role(socket, membership, role) do
    role_atom = String.to_existing_atom(role)

    case Organizations.update_member_role(membership, role_atom) do
      {:ok, updated} ->
        apply_role_update(socket, membership.id, updated.role)

      {:error, :last_owner} ->
        {:noreply, put_flash(socket, :error, "An organization needs an owner")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "Failed to update role")}
    end
  end

  defp last_owner?(member, members) do
    member.role == :owner and Enum.count(members, &(&1.role == :owner)) == 1
  end

  defp apply_role_update(socket, membership_id, new_role) do
    members =
      Enum.map(socket.assigns.members, fn m ->
        if m.id == membership_id, do: %{m | role: new_role}, else: m
      end)

    {:noreply, assign(socket, :members, members)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-user-group" icon_class="text-accent-blue" title="Members">
      <:actions>
        <.button :if={@is_owner} variant="primary" phx-click="open_invite_modal">
          <.icon name="hero-user-plus" class="mr-2 size-4 text-accent-emerald" /> Invite member
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.modal
        :if={@show_invite_modal}
        show={@show_invite_modal}
        on_close="close_invite_modal"
        title="Invite member"
      >
        <div :if={@invite_link} id="invite-link" class="space-y-4">
          <p class="text-sm text-muted-foreground">
            <%= if @invite_sent do %>
              Invitation emailed. You can also share this link. It works once and expires in 7 days.
            <% else %>
              Share this link with the new member. It works once and expires in 7 days.
            <% end %>
          </p>
          <.input
            name="invite_link"
            value={@invite_link}
            type="text"
            label="Invitation link"
            readonly
          />
          <div class="flex justify-end gap-2">
            <.button type="button" variant="outline" phx-click="close_invite_modal">Done</.button>
            <.button type="button" phx-click="copy_invite_link">Copy link</.button>
          </div>
        </div>
        <.form
          :if={!@invite_link}
          for={@invite_form}
          id="invite-form"
          phx-submit="send_invite"
        >
          <.input field={@invite_form[:email]} type="email" label="Email" required />
          <.input
            field={@invite_form[:role]}
            type="select"
            label="Role"
            options={[{"Member", "member"}, {"Admin", "admin"}]}
          />
          <div class="flex justify-end gap-2">
            <.button type="button" variant="outline" phx-click="close_invite_modal">
              Cancel
            </.button>
            <.button type="submit">Create invitation</.button>
          </div>
        </.form>
      </.modal>

      <.panel :if={@two_steps} class="flex items-center gap-4" data-role="two-steps">
        <.icon_badge icon="hero-device-phone-mobile" color="accent-violet" />
        <div class="min-w-0 flex-1">
          <p class="text-sm font-semibold">Everyone needs the login in two steps</p>
          <p class="text-muted-caption">
            {MapSet.size(@two_steps.on)} of {length(@members)} {if length(@members) == 1,
              do: "person has it",
              else: "people have it"}. The others turn it on before they come in again.
          </p>
        </div>
        <.link
          :if={@current_scope.user.id not in @two_steps.on}
          navigate={~p"/users/settings/two-steps"}
          class="text-xs text-primary hover:underline"
        >
          Turn yours on first
        </.link>
        <.switch
          checked={@org.require_two_steps}
          label="Everyone needs the login in two steps"
          phx-click="require_two_steps"
          disabled={@current_scope.user.id not in @two_steps.on and !@org.require_two_steps}
        />
      </.panel>

      <%= if @members == [] do %>
        <.empty_state
          icon="hero-user-group"
          title="No members yet"
          description="This organization has no members."
        />
      <% else %>
        <.table id="members" rows={@members}>
          <:col :let={m} label="Email">{m.user && m.user.email}</:col>
          <:col :let={m} label="Role">
            <%= if @is_owner and not last_owner?(m, @members) do %>
              <form
                id={"role-form-#{m.id}"}
                phx-change="update_role"
                class="flex items-center gap-2"
              >
                <input type="hidden" name="membership_id" value={m.id} />
                <.inline_select
                  name="role"
                  value={m.role}
                  options={[{"Owner", "owner"}, {"Admin", "admin"}, {"Member", "member"}]}
                  class="w-28"
                />
              </form>
            <% else %>
              <.badge variant="secondary">{m.role}</.badge>
            <% end %>
          </:col>
          <:col :let={m} :if={@two_steps} label="Two steps">
            <span
              :if={m.user_id in @two_steps.on}
              class="inline-flex items-center gap-1.5 text-xs text-success"
            >
              <.icon name="hero-shield-check-mini" class="size-4" /> On
            </span>
            <span :if={m.user_id not in @two_steps.on} class="text-xs text-muted-foreground">Off</span>
          </:col>
          <:action :let={m} :if={@is_owner}>
            <.button
              :if={m.user_id in @two_steps.resettable}
              variant="ghost-muted"
              size="compact"
              phx-click="request_confirm"
              phx-value-action="turn_off_two_steps"
              phx-value-id={m.id}
              phx-value-email={m.user.email}
            >
              Lost the phone
            </.button>
            <.button
              variant="ghost"
              size="compact"
              class="link-destructive"
              phx-click="request_confirm"
              phx-value-action="remove_member"
              phx-value-id={m.id}
              phx-value-email={m.user.email}
            >
              Remove
            </.button>
          </:action>
        </.table>
      <% end %>
    </.page>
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
  def build_confirm("turn_off_two_steps", params) do
    %{
      title: "Turn off the two steps of #{params["email"]}?",
      description:
        "They log in only with the password or a link by email, until they turn it on again. First be sure that it is really them who asks.",
      variant: :warning,
      confirm_label: "Turn off",
      event: "turn_off_two_steps",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm("remove_member", params) do
    %{
      title: "Remove #{params["email"]}?",
      description:
        "They lose the access to the organization and to all its projects. What they made stays.",
      variant: :danger,
      confirm_label: "Remove",
      event: "remove_member",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end
