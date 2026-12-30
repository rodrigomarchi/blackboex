defmodule BlackboexWeb.PublicFormController do
  @moduledoc "Sends a person to log in, and back to the form after."
  use BlackboexWeb, :controller

  @spec log_in(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def log_in(conn, %{"token" => token}) do
    conn
    |> put_session(:user_return_to, ~p"/f/#{token}")
    |> redirect(to: ~p"/users/log-in")
  end
end
