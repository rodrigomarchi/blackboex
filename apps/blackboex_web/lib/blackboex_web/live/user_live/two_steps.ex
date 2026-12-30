defmodule BlackboexWeb.UserLive.TwoSteps do
  @moduledoc """
  Turns the login in two steps on and off, and gives the recovery codes. The codes are on the screen
  only once.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.UserAuth, :require_sudo_mode}

  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.QrCode

  alias Blackboex.Accounts
  alias Blackboex.TwoSteps

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_scope.user

    {:ok,
     socket
     |> assign(page_title: "Login in two steps", user: user, codes: nil)
     |> assign(required_by: TwoSteps.required_by(user))
     |> load()}
  end

  defp load(%{assigns: %{user: user}} = socket) do
    status = TwoSteps.status(user)
    assign(socket, status: status, setup: status == nil && TwoSteps.prepare(user), problem: nil)
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("turn_on", %{"code" => code}, %{assigns: %{user: user}} = socket) do
    if Accounts.sudo_mode?(user) do
      case TwoSteps.turn_on(user, socket.assigns.setup.secret, code) do
        {:ok, codes} -> {:noreply, socket |> load() |> assign(codes: codes)}
        {:error, :already_on} -> {:noreply, load(socket)}
        {:error, problem} -> {:noreply, assign(socket, problem: {"turn_on", problem})}
      end
    else
      {:noreply, redirect(socket, to: ~p"/users/log-in")}
    end
  end

  def handle_event("new_codes", %{"code" => code}, socket) do
    case TwoSteps.new_recovery_codes(socket.assigns.user, code) do
      {:ok, codes} -> {:noreply, socket |> load() |> assign(codes: codes)}
      {:error, problem} -> {:noreply, assign(socket, problem: {"new_codes", problem})}
    end
  end

  def handle_event("turn_off", %{"code" => code}, socket) do
    case TwoSteps.turn_off(socket.assigns.user, code) do
      :ok ->
        {:noreply,
         socket |> load() |> assign(codes: nil) |> put_flash(:info, "Login in two steps is off.")}

      {:error, problem} ->
        {:noreply, assign(socket, problem: {"turn_off", problem})}
    end
  end

  def handle_event("kept", _params, socket), do: {:noreply, assign(socket, codes: nil)}

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      icon="hero-device-phone-mobile"
      icon_class="text-accent-violet"
      title="Login in two steps"
      back_path={~p"/users/settings"}
      back_label="Account Settings"
    />
    <.page>
      <div class="max-w-3xl space-y-6">
        <.outcome
          :if={@setup && @required_by != []}
          tone="warning"
          icon="hero-lock-closed"
          title={"#{Enum.join(@required_by, ", ")} needs it"}
          data-role="required"
        >
          <p>Turn it on to go in again.</p>
        </.outcome>

        <.codes_to_keep :if={@codes} codes={@codes} email={@user.email} />
        <.setup :if={@setup} setup={@setup} problem={problem(@problem, "turn_on")} />
        <.manage
          :if={@status && !@codes}
          status={@status}
          problem={@problem}
          required_by={@required_by}
        />
      </div>
    </.page>
    """
  end

  attr :setup, :map, required: true
  attr :problem, :string, required: true

  defp setup(assigns) do
    ~H"""
    <p class="text-sm leading-relaxed text-muted-foreground">
      After your password, you write a code that only your phone has. So a password that somebody
      stole does not open your account.
    </p>
    <.panel variant="divided" padding="none" data-role="setup">
      <.form_section
        title="Get an app"
        icon="hero-arrow-down-tray"
        icon_class="text-accent-sky"
      >
        <p class="text-sm leading-relaxed">
          Any app of codes works. The app of passwords of your phone probably does it already.
        </p>
      </.form_section>
      <.form_section title="Add this account" icon="hero-qr-code" icon_class="text-accent-violet">
        <div class="flex flex-wrap items-center gap-6">
          <.qr_code text={@setup.uri} label="Picture for your app of codes" />
          <div class="min-w-0 flex-1 basis-56 space-y-3">
            <p class="text-sm leading-relaxed">
              In the app, add an account and point the camera here.
            </p>
            <.hint>No camera? Write this key in the app:</.hint>
            <div class="flex items-start gap-1 rounded-lg border bg-background py-1.5 pl-3 pr-1">
              <code class="min-w-0 flex-1 select-all break-all py-1 font-mono text-xs" data-role="key">{@setup.text}</code>
              <.copy_button url={@setup.text} label="Copy the key" />
            </div>
          </div>
        </div>
      </.form_section>
      <.form_section
        title="Write its code"
        icon="hero-shield-check"
        icon_class="text-accent-emerald"
      >
        <.code_form event="turn_on" problem={@problem} variant="primary" label="6 numbers of the app">
          Turn on
        </.code_form>
      </.form_section>
    </.panel>
    """
  end

  attr :codes, :list, required: true
  attr :email, :string, required: true

  defp codes_to_keep(assigns) do
    text = Enum.join(assigns.codes, "\n")
    assigns = assign(assigns, text: text, file: "Recovery codes of #{assigns.email}\n\n#{text}\n")

    ~H"""
    <.panel class="space-y-5" data-role="recovery-codes">
      <.outcome tone="success" icon="hero-shield-check" title="Login in two steps is on">
        <p>
          Keep these recovery codes in a safe place that is not your phone. Each one opens your
          account once, when you do not have the app. You cannot see them again.
        </p>
      </.outcome>
      <ul class="grid gap-2 font-mono text-sm sm:grid-cols-2">
        <li :for={code <- @codes} class="rounded-lg border bg-background px-3 py-2 text-center">
          {code}
        </li>
      </ul>
      <div class="flex flex-wrap items-center gap-2">
        <.button variant="primary" phx-click="kept">
          <.icon name="hero-check" class="mr-1.5 size-4" /> I kept them
        </.button>
        <.button
          variant="outline"
          href={{:data, "text/plain;charset=utf-8," <> URI.encode(@file, &URI.char_unreserved?/1)}}
          download="blackboex-recovery-codes.txt"
        >
          <.icon name="hero-arrow-down-tray" class="mr-1.5 size-4 text-accent-sky" /> Download
        </.button>
        <.copy_button url={@text} label="Copy the codes" />
      </div>
    </.panel>
    """
  end

  attr :status, :map, required: true
  attr :problem, :any, required: true
  attr :required_by, :list, required: true

  defp manage(assigns) do
    ~H"""
    <.outcome tone="success" icon="hero-shield-check" title="It is on" data-role="on">
      <p>
        Since {Calendar.strftime(@status.since, "%B %-d, %Y")}. Each login asks for a code of your app.
      </p>
    </.outcome>
    <.panel variant="divided" padding="none">
      <.form_section title="Recovery codes" icon="hero-lifebuoy" icon_class="text-accent-amber">
        <div class="space-y-4">
          <p class="text-sm leading-relaxed" data-role="codes-left">
            <strong>{@status.recovery_codes} of 10</strong>
            are left, to log in without your app. With new ones, the old ones stop working.
          </p>
          <.code_form
            event="new_codes"
            problem={problem(@problem, "new_codes")}
            label="Code of your app"
          >
            Make new ones
          </.code_form>
        </div>
      </.form_section>
      <.form_section title="Turn off" icon="hero-power" icon_class="text-destructive">
        <div class="space-y-4">
          <.hint :if={@required_by != []} tone="warning">
            {Enum.join(@required_by, ", ")} needs it. Without it, you cannot go in.
          </.hint>
          <.code_form
            event="turn_off"
            problem={problem(@problem, "turn_off")}
            variant="outline-destructive"
            label="Code of your app, or a recovery code"
          >
            Turn off
          </.code_form>
        </div>
      </.form_section>
    </.panel>
    """
  end

  attr :event, :string, required: true
  attr :label, :string, required: true
  attr :problem, :string, required: true
  attr :variant, :string, default: "outline"
  slot :inner_block, required: true

  defp code_form(assigns) do
    ~H"""
    <form id={"form-#{@event}"} phx-submit={@event} class="max-w-80 space-y-3">
      <.input
        type="text"
        name="code"
        id={"code-#{@event}"}
        value=""
        label={@label}
        autocomplete="one-time-code"
        spellcheck="false"
        placeholder="123 456"
        required
      />
      <.hint :if={@problem} tone="error">{@problem}</.hint>
      <.button type="submit" variant={@variant}>{render_slot(@inner_block)}</.button>
    </form>
    """
  end

  defp problem({event, :wrong_code}, event),
    do: "This code is not right, or it was already used. Wait for the next one."

  defp problem({event, :too_many}, event), do: "Too many wrong codes. Wait 15 minutes."
  defp problem(_problem, _event), do: nil
end
