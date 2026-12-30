defmodule E2E.Setup do
  import E2E.Helpers

  @doc "A new account with an empty organization, for this run only."
  def setup_account do
    IO.puts(cyan("▸ Creating an account..."))
    email = "flows-#{System.os_time(:microsecond)}@example.com"

    with {:ok, user} <- Blackboex.Accounts.register_user(%{email: email}, materialize: false),
         [org | _] <- Blackboex.Organizations.list_user_organizations(user),
         do: {:ok, user, org}
  end
end
