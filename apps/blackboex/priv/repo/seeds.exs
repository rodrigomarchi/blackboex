alias Blackboex.{Accounts, Organizations, Samples}

if System.get_env("BLACKBOEX_DEMO") == "true" do
  user =
    Accounts.get_user_by_email("demo@example.com") ||
      raise "User demo@example.com not found. Create the demo user first."

  user
  |> Organizations.list_user_organizations()
  |> Enum.each(fn org ->
    results = Samples.sync_all_workspaces(org_id: org.id)
    IO.puts("Synced #{length(results)} sample workspace(s) for #{org.name}.")
  end)
end

:ok
