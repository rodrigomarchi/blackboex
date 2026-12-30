defmodule BlackboexWeb.UserLive.LoginCode do
  @moduledoc "The second step of the login. `UserSessionController.check_code/2` checks the code."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge

  alias BlackboexWeb.UserAuth

  @impl true
  def mount(_params, session, socket) do
    case UserAuth.waiting_for_code(session) do
      {user, _params} -> {:ok, assign(socket, page_title: "Your code", email: user.email)}
      nil -> {:ok, redirect(socket, to: ~p"/users/log-in")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.form for={%{}} action={~p"/users/log-in/code"} class="space-y-6" id="login-code">
      <div class="flex items-start gap-4">
        <.icon_badge icon="hero-device-phone-mobile" color="accent-violet" />
        <div class="min-w-0">
          <h1 class="text-lg font-semibold">Write your code</h1>
          <p class="truncate text-sm text-muted-foreground">{@email}</p>
        </div>
      </div>
      <.input
        type="text"
        name="code"
        value=""
        label="Code of your app"
        autocomplete="one-time-code"
        spellcheck="false"
        placeholder="123 456"
        required
        phx-mounted={JS.focus()}
      />
      <.button type="submit" variant="primary" class="w-full">
        Continue <.icon name="hero-arrow-right" class="ml-1.5 size-4" />
      </.button>
      <.hint icon="hero-lifebuoy-mini">
        Without your phone? Write one of your recovery codes here. If you lost them too, ask an owner of your organization.
      </.hint>
      <p class="text-center text-xs">
        <.link navigate={~p"/users/log-in"} class="text-muted-foreground hover:underline">
          Log in with another account
        </.link>
      </p>
    </.form>
    """
  end
end
