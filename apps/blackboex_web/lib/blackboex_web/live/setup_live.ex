defmodule BlackboexWeb.SetupLive do
  @moduledoc """
  First-run setup: one form that creates the owner account and the first
  organization, then logs in.

  When `Blackboex.Settings.setup_completed?/0` is `true`, mount raises
  `Phoenix.Router.NoRouteError` (defense in depth: the `RequireSetup` plug already
  404s `/setup` in that state).

  Submission delegates to `Blackboex.Onboarding.complete_first_run/1` and redirects to
  `/setup/finish?token=...`, where `BlackboexWeb.SetupController` consumes the one-time
  token and logs the user in.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Card
  import BlackboexWeb.Components.UI.AlertBanner

  alias Blackboex.Onboarding
  alias Blackboex.Settings
  alias BlackboexWeb.SetupTokens

  @types %{email: :string, password: :string, org_name: :string}

  @impl true
  def mount(_params, _session, socket) do
    if Settings.setup_completed?() do
      raise Phoenix.Router.NoRouteError,
        conn: %Plug.Conn{request_path: "/setup", method: "GET"},
        router: BlackboexWeb.Router
    end

    {:ok, assign(socket, page_title: "Setup", error: nil, form: build_form(%{}))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4">
      <div class="text-center">
        <.header>
          Welcome to Blackboex
          <:subtitle>Create the owner account to start.</:subtitle>
        </.header>
      </div>

      <.alert_banner :if={@error} variant="destructive" icon="hero-exclamation-circle">
        {@error}
      </.alert_banner>

      <.card>
        <.form
          for={@form}
          id="setup-form"
          class="space-y-4 p-6"
          phx-submit="complete"
          phx-change="validate"
        >
          <.input
            field={@form[:email]}
            type="email"
            label="Email"
            autocomplete="username"
            required
          />
          <.input
            field={@form[:password]}
            type="password"
            label="Password (min 12 chars)"
            autocomplete="new-password"
            required
          />
          <.input field={@form[:org_name]} type="text" label="Organization name" required />
          <.button type="submit" class="w-full">Create account</.button>
        </.form>
      </.card>
    </div>
    """
  end

  @impl true
  def handle_event("validate", %{"setup" => params}, socket) do
    {:noreply, assign(socket, form: build_form(params))}
  end

  def handle_event("complete", %{"setup" => params}, socket) do
    case Onboarding.complete_first_run(params) do
      {:ok, %{user: user}} ->
        {:noreply, redirect(socket, to: ~p"/setup/finish?token=#{SetupTokens.issue(user.id)}")}

      {:error, :already_completed} ->
        {:noreply, redirect(socket, to: ~p"/users/log-in")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign_errors(socket, changeset, params)}
    end
  end

  # Errors on fields that are not in the form (e.g. the generated organization slug)
  # have no input to appear under, so they go to the banner.
  defp assign_errors(socket, changeset, params) do
    {field_errors, other_errors} =
      Enum.split_with(changeset.errors, fn {field, _error} -> is_map_key(@types, field) end)

    form =
      params
      |> form_changeset()
      |> Map.merge(%{errors: field_errors, valid?: false, action: :validate})
      |> to_form(as: :setup)

    assign(socket, form: form, error: format_errors(other_errors))
  end

  defp format_errors([]), do: nil

  defp format_errors(errors) do
    Enum.map_join(errors, ", ", fn {field, {message, _opts}} -> "#{field} #{message}" end)
  end

  defp build_form(params), do: params |> form_changeset() |> to_form(as: :setup)

  defp form_changeset(params), do: Ecto.Changeset.cast({%{}, @types}, params, Map.keys(@types))
end
