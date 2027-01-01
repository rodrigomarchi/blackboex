defmodule BlackboexWeb.UserAuth do
  @moduledoc """
  Handles user authentication plugs and session management.
  """
  use BlackboexWeb, :verified_routes

  import Plug.Conn
  import Phoenix.Controller

  alias Blackboex.Accounts
  alias Blackboex.Accounts.Scope
  alias Blackboex.Audit
  alias Blackboex.TwoSteps
  alias BlackboexWeb.ClientIp

  # Make the remember me cookie valid for 14 days. This should match
  # the session validity setting in UserToken.
  @max_cookie_age_in_days 14
  @remember_me_cookie "_blackboex_web_user_remember_me"
  @remember_me_options [
    sign: true,
    max_age: @max_cookie_age_in_days * 24 * 60 * 60,
    same_site: "Lax"
  ]

  # For how long the code can come after the password
  @code_minutes 10

  # How old the session token should be before a new one is issued. When a request is made
  # with a session token older than this value, then a new session token will be created
  # and the session and remember-me cookies (if set) will be updated with the new token.
  # Lowering this value will result in more tokens being created by active users. Increasing
  # it will result in less time before a session token expires for a user to get issued a new
  # token. This can be set to a value greater than `@max_cookie_age_in_days` to disable
  # the reissuing of tokens completely.
  @session_reissue_age_in_days 7

  @doc """
  Logs the user in, after the password or the link. With the login in two steps, first asks for
  the code: nobody is logged in until `finish_log_in/3`.
  """
  @spec log_in_user(Plug.Conn.t(), Accounts.User.t(), map()) :: Plug.Conn.t()
  def log_in_user(conn, user, params \\ %{}) do
    if TwoSteps.on?(user) do
      waiting = %{
        "user_id" => user.id,
        "remember_me" => params["remember_me"],
        "at" => System.system_time(:second)
      }

      conn
      |> clear_flash()
      |> put_session(:second_step, waiting)
      |> redirect(to: ~p"/users/log-in/code")
    else
      finish_log_in(conn, user, params)
    end
  end

  @doc """
  Who already did the first step, a short time ago, and the parameters of that login. Gets the
  session of a conn or of a LiveView.
  """
  @spec waiting_for_code(map()) :: {Accounts.User.t(), map()} | nil
  def waiting_for_code(%{"second_step" => %{"user_id" => id, "at" => at} = waiting}) do
    recent? = System.system_time(:second) - at < @code_minutes * 60
    user = recent? && Accounts.get_user(id)
    if user, do: {user, Map.take(waiting, ["remember_me"])}
  end

  def waiting_for_code(_session), do: nil

  @doc """
  Creates the session of the user, after everything that the login asks.

  Redirects to the session's `:user_return_to` path
  or falls back to the `signed_in_path/1`.
  """
  @spec finish_log_in(Plug.Conn.t(), Accounts.User.t(), map()) :: Plug.Conn.t()
  def finish_log_in(conn, user, params \\ %{}) do
    Audit.record(user, "login.done", by: user)
    start_session(conn, user, params)
  end

  @doc "Another session for who is already in, after the ones from before stopped working."
  @spec renew_log_in(Plug.Conn.t(), Accounts.User.t()) :: Plug.Conn.t()
  def renew_log_in(conn, user), do: start_session(conn, user, %{})

  defp start_session(conn, user, params) do
    user_return_to = get_session(conn, :user_return_to)

    conn
    |> delete_session(:second_step)
    |> create_or_extend_session(user, params)
    |> redirect(to: user_return_to || signed_in_path(conn, user))
  end

  @doc """
  Logs the user out.

  It clears all session data for safety. See renew_session.
  """
  @spec log_out_user(Plug.Conn.t()) :: Plug.Conn.t()
  def log_out_user(conn) do
    user_token = get_session(conn, :user_token)
    user_token && Accounts.delete_user_session_token(user_token)

    if live_socket_id = get_session(conn, :live_socket_id) do
      BlackboexWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> renew_session(nil)
    |> delete_resp_cookie(@remember_me_cookie, @remember_me_options)
    |> redirect(to: ~p"/")
  end

  @doc """
  Authenticates the user by looking into the session and remember me token.

  Will reissue the session token if it is older than the configured age.
  """
  @spec fetch_current_scope_for_user(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def fetch_current_scope_for_user(conn, _opts) do
    with {token, conn} <- ensure_user_token(conn),
         {user, token_inserted_at} <- Accounts.get_user_by_session_token(token) do
      conn
      |> assign(:current_scope, Scope.for_user(user))
      |> maybe_reissue_user_session_token(user, token_inserted_at)
    else
      nil -> assign(conn, :current_scope, Scope.for_user(nil))
    end
    |> track()
  end

  # From here, what this process does is the work of this person
  defp track(%{assigns: %{current_scope: scope}} = conn) do
    Audit.track(user_id: scope && scope.user.id, ip_address: ClientIp.to_text(conn.remote_ip))
    conn
  end

  defp ensure_user_token(conn) do
    if token = get_session(conn, :user_token) do
      {token, conn}
    else
      conn = fetch_cookies(conn, signed: [@remember_me_cookie])

      if token = conn.cookies[@remember_me_cookie] do
        {token, conn |> put_token_in_session(token) |> put_session(:user_remember_me, true)}
      else
        nil
      end
    end
  end

  # Reissue the session token if it is older than the configured reissue age.
  defp maybe_reissue_user_session_token(conn, user, token_inserted_at) do
    token_age = DateTime.diff(DateTime.utc_now(), token_inserted_at, :day)

    if token_age >= @session_reissue_age_in_days do
      old_token = get_session(conn, :user_token)
      if old_token, do: Accounts.delete_user_session_token(old_token)
      create_or_extend_session(conn, user, %{})
    else
      conn
    end
  end

  # This function is the one responsible for creating session tokens
  # and storing them safely in the session and cookies. It may be called
  # either when logging in, during sudo mode, or to renew a session which
  # will soon expire.
  #
  # When the session is created, rather than extended, the renew_session
  # function will clear the session to avoid fixation attacks. See the
  # renew_session function to customize this behaviour.
  defp create_or_extend_session(conn, user, params) do
    token = Accounts.generate_user_session_token(user)
    remember_me = get_session(conn, :user_remember_me)

    conn
    |> renew_session(user)
    |> put_token_in_session(token)
    |> maybe_write_remember_me_cookie(token, params, remember_me)
  end

  # Do not renew session if the user is already logged in
  # to prevent CSRF errors or data being lost in tabs that are still open
  defp renew_session(conn, user) when conn.assigns.current_scope.user.id == user.id do
    conn
  end

  # This function renews the session ID and erases the whole
  # session to avoid fixation attacks. If there is any data
  # in the session you may want to preserve after log in/log out,
  # you must explicitly fetch the session data before clearing
  # and then immediately set it after clearing, for example:
  #
  #     defp renew_session(conn, _user) do
  #       delete_csrf_token()
  #       preferred_locale = get_session(conn, :preferred_locale)
  #
  #       conn
  #       |> configure_session(renew: true)
  #       |> clear_session()
  #       |> put_session(:preferred_locale, preferred_locale)
  #     end
  #
  defp renew_session(conn, _user) do
    delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp maybe_write_remember_me_cookie(conn, token, %{"remember_me" => "true"}, _),
    do: write_remember_me_cookie(conn, token)

  defp maybe_write_remember_me_cookie(conn, token, _params, true),
    do: write_remember_me_cookie(conn, token)

  defp maybe_write_remember_me_cookie(conn, _token, _params, _), do: conn

  defp write_remember_me_cookie(conn, token) do
    conn
    |> put_session(:user_remember_me, true)
    |> put_resp_cookie(@remember_me_cookie, token, @remember_me_options)
  end

  defp put_token_in_session(conn, token) do
    conn
    |> put_session(:user_token, token)
    |> put_session(:live_socket_id, user_session_topic(token))
  end

  @doc """
  Disconnects existing sockets for the given tokens.
  """
  @spec disconnect_sessions([Accounts.UserToken.t()]) :: :ok
  def disconnect_sessions(tokens) do
    Enum.each(tokens, fn %{token: token} ->
      BlackboexWeb.Endpoint.broadcast(user_session_topic(token), "disconnect", %{})
    end)
  end

  defp user_session_topic(token), do: "users_sessions:#{Base.url_encode64(token)}"

  @doc """
  Handles mounting and authenticating the current_scope in LiveViews.

  ## `on_mount` arguments

    * `:mount_current_scope` - Assigns current_scope
      to socket assigns based on user_token, or nil if
      there's no user_token or no matching user.

    * `:require_authenticated` - Authenticates the user from the session,
      and assigns the current_scope to socket assigns based
      on user_token.
      Redirects to login page if there's no logged user.

  ## Examples

  Use the `on_mount` lifecycle macro in LiveViews to mount or authenticate
  the `current_scope`:

      defmodule BlackboexWeb.PageLive do
        use BlackboexWeb, :live_view

        on_mount {BlackboexWeb.UserAuth, :mount_current_scope}
        ...
      end

  Or use the `live_session` of your router to invoke the on_mount callback:

      live_session :authenticated, on_mount: [{BlackboexWeb.UserAuth, :require_authenticated}] do
        live "/profile", ProfileLive, :index
      end
  """
  @spec on_mount(atom(), map() | :not_mounted_at_router, map(), Phoenix.LiveView.Socket.t()) ::
          {:cont | :halt, Phoenix.LiveView.Socket.t()}
  def on_mount(:mount_current_scope, _params, session, socket) do
    {:cont, mount_current_scope(socket, session)}
  end

  def on_mount(:require_authenticated, _params, session, socket) do
    socket = mount_current_scope(socket, session)

    if socket.assigns.current_scope && socket.assigns.current_scope.user do
      {:cont, socket}
    else
      socket =
        socket
        |> Phoenix.LiveView.put_flash(:error, "You must log in to access this page.")
        |> Phoenix.LiveView.redirect(to: ~p"/users/log-in")

      {:halt, socket}
    end
  end

  def on_mount(:require_sudo_mode, _params, session, socket) do
    socket = mount_current_scope(socket, session)

    if Accounts.sudo_mode?(socket.assigns.current_scope.user, -10) do
      {:cont, socket}
    else
      socket =
        socket
        |> Phoenix.LiveView.put_flash(:error, "You must re-authenticate to access this page.")
        |> Phoenix.LiveView.redirect(to: ~p"/users/log-in")

      {:halt, socket}
    end
  end

  defp mount_current_scope(socket, session) do
    socket =
      Phoenix.Component.assign_new(socket, :current_scope, fn ->
        {user, _} =
          if user_token = session["user_token"] do
            Accounts.get_user_by_session_token(user_token)
          end || {nil, nil}

        Scope.for_user(user)
      end)

    scope = socket.assigns.current_scope
    Audit.track(user_id: scope && scope.user.id, ip_address: ClientIp.of_socket(socket))
    socket
  end

  @doc "Returns the path to redirect to after log in."
  @spec signed_in_path(term(), Accounts.User.t() | nil) :: String.t()
  def signed_in_path(conn_or_any, user \\ nil)

  def signed_in_path(
        %Plug.Conn{assigns: %{current_scope: %Scope{user: %Accounts.User{} = user}}},
        _user
      ) do
    default_org_path(user)
  end

  def signed_in_path(_conn, %Accounts.User{} = user), do: default_org_path(user)
  def signed_in_path(_conn, _user), do: "/"

  defp default_org_path(user) do
    case BlackboexWeb.LastVisited.resolve(user) do
      {:ok, org, project} -> "/orgs/#{org.slug}/projects/#{project.slug}"
      {:org_only, org} -> "/orgs/#{org.slug}/projects"
      :none -> "/"
    end
  end

  @doc """
  Plug for routes that require the user to be authenticated.
  """
  @spec require_authenticated_user(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def require_authenticated_user(conn, _opts) do
    if conn.assigns.current_scope && conn.assigns.current_scope.user do
      conn
    else
      conn
      |> put_flash(:error, "You must log in to access this page.")
      |> maybe_store_return_to()
      |> redirect(to: ~p"/users/log-in")
      |> halt()
    end
  end

  defp maybe_store_return_to(%{method: "GET"} = conn) do
    put_session(conn, :user_return_to, current_path(conn))
  end

  defp maybe_store_return_to(conn), do: conn
end
