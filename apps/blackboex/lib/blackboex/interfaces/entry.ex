defmodule Blackboex.Interfaces.Entry do
  @moduledoc """
  The door of a page for people: if it is open, who can come in, and how many times in an hour.
  The only way to start a flow from a page is `start/3`.
  """

  import Ecto.Query, only: [preload: 2]

  alias Blackboex.Accounts.User
  alias Blackboex.FlowExecutor
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Interfaces.InterfaceQueries
  alias Blackboex.Organizations
  alias Blackboex.Projects
  alias Blackboex.Repo

  @doc "Whether it starts the flow now. A page that is not published yet or a flow that stopped do not."
  @spec open?(Interface.t()) :: boolean()
  def open?(%{published: published, flow: flow}), do: published and flow.status == "active"

  @doc "Needs the interface of `Interfaces.get_by_token/2`."
  @spec allowed?(Interface.t(), User.t() | nil) :: boolean()
  def allowed?(%{access: "public"}, _user), do: true
  def allowed?(_interface, nil), do: false

  def allowed?(%{flow: %{organization: org, project: project}}, user) do
    membership = Organizations.get_user_membership(org, user)
    Projects.user_has_project_access?(org, membership, project, user)
  end

  @doc """
  Starts the flow with what `prepare` returns: the input and more about the execution. It gets
  the page as it is now. The page is locked, so nothing else starts at the same time and the
  count of the limit is exact.
  """
  @spec start(
          Interface.t(),
          User.t() | nil,
          (Interface.t() -> {:ok, map(), map()} | {:error, reason})
        ) :: {:ok, %{execution_id: Ecto.UUID.t()}} | {:error, :closed | :limit | reason}
        when reason: term()
  def start(interface, user, prepare) do
    Repo.transact(fn ->
      current =
        interface.id
        |> InterfaceQueries.locked()
        |> preload(flow: [:project, :organization])
        |> Repo.one()

      with :ok <- check(current, user),
           {:ok, input, origin} <- prepare.(current),
           do: run(current, input, origin, user)
    end)
  end

  defp check(nil, _user), do: {:error, :closed}

  defp check(interface, user) do
    cond do
      not (open?(interface) and allowed?(interface, user)) -> {:error, :closed}
      limit_reached?(interface) -> {:error, :limit}
      true -> :ok
    end
  end

  defp limit_reached?(%{access: "project"}), do: false

  defp limit_reached?(interface) do
    hour_ago = DateTime.add(DateTime.utc_now(), -1, :hour)
    query = interface.id |> InterfaceQueries.executions() |> InterfaceQueries.since(hour_ago)
    Repo.aggregate(query, :count) >= interface.hourly_limit
  end

  defp run(interface, input, origin, user) do
    input =
      if interface.access == "project",
        do: Map.put(input, "submitted_by", user.email),
        else: input

    FlowExecutor.execute_async(
      interface.flow,
      input,
      Map.put(origin, :interface_id, interface.id)
    )
  end
end
