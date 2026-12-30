defmodule Blackboex do
  @moduledoc """
  Blackboex keeps the contexts that define your domain
  and business logic.

  Contexts are also responsible for managing your data, regardless
  if it comes from the database, an external API or others.
  """

  @doc "The address of a path for who is outside: `APP_URL` and the path."
  @spec public_url(String.t()) :: String.t()
  def public_url(path), do: Application.fetch_env!(:blackboex, :public_url) <> path
end
