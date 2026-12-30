defmodule BlackboexWeb.PublicInterfaceController do
  @moduledoc "Sends a person to log in, and back to the form or the chat after."
  use BlackboexWeb, :controller

  @spec form(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def form(conn, %{"token" => token}), do: log_in(conn, ~p"/f/#{token}")

  @spec chat(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def chat(conn, %{"token" => token}), do: log_in(conn, ~p"/c/#{token}")

  defp log_in(conn, return_to) do
    conn
    |> put_session(:user_return_to, return_to)
    |> redirect(to: ~p"/users/log-in")
  end
end
