defmodule BlackboexWeb.PublicLive.Access do
  @moduledoc "What the public pages do before anything else: who opens it, and what they can see."

  alias Blackboex.Accounts.User
  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface

  @spec user(Phoenix.LiveView.Socket.t()) :: User.t() | nil
  def user(%{assigns: %{current_scope: scope}}), do: scope && scope.user

  @spec state(Interface.t() | nil, User.t() | nil) ::
          :missing | :log_in | :forbidden | :open | :closed
  def state(nil, _user), do: :missing

  def state(interface, user) do
    cond do
      Interfaces.allowed?(interface, user) ->
        if Interfaces.open?(interface), do: :open, else: :closed

      user == nil ->
        :log_in

      true ->
        :forbidden
    end
  end

  @doc "The title of the browser: the real one only for who can come in."
  @spec title(Interface.t() | nil, User.t() | nil, String.t()) :: String.t()
  def title(interface, user, default) do
    if interface && Interfaces.allowed?(interface, user), do: interface.title, else: default
  end
end
