defmodule Blackboex.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use Blackboex.DataCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  alias Blackboex.LLM.CircuitBreaker

  using do
    quote do
      alias Blackboex.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Blackboex.DataCase
      import Blackboex.AccountsFixtures
      import Blackboex.OrganizationsFixtures
      import Blackboex.ApisFixtures
      import Blackboex.TestingFixtures
      import Blackboex.ApiFilesFixtures
      import Blackboex.ProjectsFixtures
      import Blackboex.FlowsFixtures
      import Blackboex.FlowExecutionsFixtures
      import Blackboex.ProjectEnvVarsFixtures
      import Blackboex.PagesFixtures
      import Blackboex.PlaygroundsFixtures
      import Blackboex.PlaygroundExecutionsFixtures
      import Blackboex.PlansFixtures
      import Blackboex.AgentConversationsFixtures
      import Blackboex.LlmFixtures
      import Blackboex.InstanceSettingsFixtures
      import Blackboex.OrgInvitationsFixtures
      import Blackboex.MockDefaults
    end
  end

  setup tags do
    Blackboex.DataCase.setup_sandbox(tags)
    Mox.verify_on_exit!(tags)
    # The LLM circuit breaker is a shared (non-sandboxed) GenServer. Reset it per
    # test so a burst of LLM-failure tests in one window can't trip it open and
    # fail unrelated LLM tests with `:llm_circuit_open`. Breaker-behavior tests
    # are `async: false` (or use ExUnit.Case directly), so they run isolated and
    # trip it within their own body without racing this reset.
    CircuitBreaker.reset(:anthropic)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    alias Ecto.Adapters.SQL.Sandbox

    pid = Sandbox.start_owner!(Blackboex.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(pid) end)
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
