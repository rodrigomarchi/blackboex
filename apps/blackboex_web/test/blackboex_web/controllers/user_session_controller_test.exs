defmodule BlackboexWeb.UserSessionControllerTest do
  use BlackboexWeb.ConnCase, async: true

  alias Blackboex.Accounts

  setup do
    %{unconfirmed_user: unconfirmed_user_fixture(), user: user_fixture()}
  end

  describe "POST /users/log-in - email and password" do
    test "logs the user in", %{conn: conn, user: user} do
      user = set_password(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"email" => user.email, "password" => valid_user_password()}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) =~ ~r"/orgs/.+/projects/.+"
    end

    test "logs the user in with remember me", %{conn: conn, user: user} do
      user = set_password(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password(),
            "remember_me" => "true"
          }
        })

      assert conn.resp_cookies["_blackboex_web_user_remember_me"]
      assert redirected_to(conn) =~ ~r"/orgs/.+/projects/.+"
    end

    test "logs the user in with return to", %{conn: conn, user: user} do
      user = set_password(user)

      conn =
        conn
        |> init_test_session(user_return_to: "/foo/bar")
        |> post(~p"/users/log-in", %{
          "user" => %{
            "email" => user.email,
            "password" => valid_user_password()
          }
        })

      assert redirected_to(conn) == "/foo/bar"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Welcome back!"
    end

    test "redirects to login page with invalid credentials", %{conn: conn, user: user} do
      conn =
        post(conn, ~p"/users/log-in?mode=password", %{
          "user" => %{"email" => user.email, "password" => "invalid_password"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) == "Invalid email or password"
      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "POST /users/log-in - magic link" do
    test "logs the user in", %{conn: conn, user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"token" => token}
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) =~ ~r"/orgs/.+/projects/.+"
    end

    test "confirms unconfirmed user", %{conn: conn, unconfirmed_user: user} do
      {token, _hashed_token} = generate_user_magic_link_token(user)
      refute user.confirmed_at

      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"token" => token},
          "_action" => "confirmed"
        })

      assert get_session(conn, :user_token)
      assert redirected_to(conn) =~ ~r"/orgs/.+/projects/.+"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "User confirmed successfully."

      assert Accounts.get_user(user.id).confirmed_at
    end

    test "redirects to login page when magic link is invalid", %{conn: conn} do
      conn =
        post(conn, ~p"/users/log-in", %{
          "user" => %{"token" => "invalid"}
        })

      assert Phoenix.Flash.get(conn.assigns.flash, :error) ==
               "The link is invalid or it has expired."

      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  describe "DELETE /users/log-out" do
    test "logs the user out", %{conn: conn, user: user} do
      conn = conn |> log_in_user(user) |> delete(~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end

    test "succeeds even if the user is not logged in", %{conn: conn} do
      conn = delete(conn, ~p"/users/log-out")
      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :user_token)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Logged out successfully"
    end
  end

  describe "login in two steps" do
    setup %{user: user} do
      user = set_password(user)
      %{recovery_codes: codes} = two_steps_fixture(%{user: user})
      %{user: user, codes: codes}
    end

    defp first_step(conn, user, attrs \\ %{}) do
      login = Map.merge(%{"email" => user.email, "password" => valid_user_password()}, attrs)
      post(conn, ~p"/users/log-in", %{"user" => login})
    end

    defp second_step(conn, code), do: post(conn, ~p"/users/log-in/code", %{"code" => code})

    test "the password is not enough", %{conn: conn, user: user} do
      conn = first_step(conn, user)
      assert redirected_to(conn) == "/users/log-in/code"
      refute get_session(conn, :user_token)
      refute conn.resp_cookies["_blackboex_web_user_remember_me"]
      assert redirected_to(get(conn, ~p"/users/settings")) == "/users/log-in"

      conn = get(conn, ~p"/users/log-in/code")
      assert html_response(conn, 200) =~ user.email

      conn = second_step(conn, "000000")
      assert redirected_to(conn) == "/users/log-in/code"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "not right"
      refute get_session(conn, :user_token)
    end

    test "with the code, goes on to where the person wanted", %{conn: conn, user: user} do
      conn =
        conn
        |> init_test_session(user_return_to: "/foo/bar")
        |> first_step(user, %{"remember_me" => "true"})
        |> second_step(app_code(user))

      assert redirected_to(conn) == "/foo/bar"
      assert get_session(conn, :user_token)
      refute get_session(conn, :second_step)
      assert conn.resp_cookies["_blackboex_web_user_remember_me"]
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "Welcome back!"
    end

    test "a recovery code works too, once", %{conn: conn, user: user, codes: [code | _]} do
      done = conn |> first_step(user) |> second_step(code)
      assert get_session(done, :user_token)
      assert Phoenix.Flash.get(done.assigns.flash, :info) =~ "9 are left"
      refute conn |> first_step(user) |> second_step(code) |> get_session(:user_token)
    end

    test "the link by email also asks for the code", %{conn: conn, user: user} do
      {token, _hashed} = generate_user_magic_link_token(user)
      conn = post(conn, ~p"/users/log-in", %{"user" => %{"token" => token}})
      assert redirected_to(conn) == "/users/log-in/code"
      refute get_session(conn, :user_token)
      assert conn |> second_step(app_code(user)) |> get_session(:user_token)
    end

    test "the code comes in a short time, and after a first step", %{conn: conn, user: user} do
      late = %{"user_id" => user.id, "at" => System.system_time(:second) - 601}

      for conn <- [conn, init_test_session(conn, second_step: late)] do
        assert redirected_to(second_step(conn, app_code(user))) == "/users/log-in"
        assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/users/log-in/code")
      end
    end

    test "a new password does not ask for a code", %{conn: conn, user: user} do
      password = %{"password" => "a new password!", "password_confirmation" => "a new password!"}

      conn =
        conn |> log_in_user(user) |> post(~p"/users/update-password", %{"user" => password})

      assert redirected_to(conn) == "/users/settings"
      assert get_session(conn, :user_token)
    end
  end

  describe "what the activity keeps" do
    test "each login, and not the session that a new password needs", %{conn: conn} do
      user = set_password(user_fixture())
      [org] = Blackboex.Organizations.list_user_organizations(user)
      logins = fn -> Enum.map(Blackboex.Audit.list(org.id, %{group: :login}), & &1.action) end

      conn =
        post(conn, ~p"/users/log-in", user: %{email: user.email, password: valid_user_password()})

      assert ["login.done" | before] = logins.()

      assert [%{ip_address: "127.0.0.1"} | _before] =
               Blackboex.Audit.list(org.id, %{group: :login})

      new = %{password: "another long password", password_confirmation: "another long password"}
      post(conn, ~p"/users/update-password", user: new)
      assert logins.() == ["password.changed", "login.done" | before]
    end
  end

  test "after many wrong passwords, an address waits", %{conn: conn} do
    user = set_password(user_fixture())
    conn = %{conn | remote_ip: {198, 51, 100, 99}}
    attempt = &post(conn, ~p"/users/log-in", user: %{email: user.email, password: &1})

    for _n <- 1..20, do: attempt.("not the password")
    assert Phoenix.Flash.get(attempt.(valid_user_password()).assigns.flash, :error) =~ "Too many"

    # Other people are not in the way
    conn = %{conn | remote_ip: {198, 51, 100, 98}}

    assert conn
           |> post(~p"/users/log-in", user: %{email: user.email, password: valid_user_password()})
           |> get_session(:user_token)
  end
end
