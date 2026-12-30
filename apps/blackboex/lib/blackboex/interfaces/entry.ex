defmodule Blackboex.Interfaces.Entry do
  @moduledoc """
  The door of a page for people: if it is open, who can come in, and how many times in an hour.
  The only way to start a flow from a page is `start/3`.
  """

  import Ecto.Query, only: [preload: 2]

  alias Blackboex.Accounts.User
  alias Blackboex.Files
  alias Blackboex.Files.StoredFile
  alias Blackboex.Files.Upload
  alias Blackboex.FlowExecutor
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Interfaces.InterfaceQueries
  alias Blackboex.Projects
  alias Blackboex.Repo

  @doc "Whether it starts the flow now. A page that is not published yet or a flow that stopped do not."
  @spec open?(Interface.t()) :: boolean()
  def open?(%{published: published, flow: flow}), do: published and flow.status == "active"

  @doc "Needs the interface of `Interfaces.get_by_token/2`."
  @spec allowed?(Interface.t(), User.t() | nil) :: boolean()
  def allowed?(%{access: "public"}, _user), do: true
  def allowed?(_interface, nil), do: false

  def allowed?(%{flow: %{project: project}}, user), do: Projects.can_enter?(user, project)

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

  @doc "What a person sent, as files of the project that are not saved yet."
  @spec new_files(Interface.t(), [term()], User.t() | nil) ::
          {:ok, [StoredFile.t()]} | {:error, String.t()}
  def new_files(interface, uploads, user) do
    attrs = %{source: interface.kind, created_by_id: user && user.id}

    uploads
    |> Enum.reduce_while({:ok, []}, fn upload, {:ok, files} ->
      case new_file(interface.flow.project_id, upload, attrs) do
        {:ok, file} -> {:cont, {:ok, [file | files]}}
        error -> {:halt, error}
      end
    end)
    |> then(fn result -> with {:ok, files} <- result, do: {:ok, Enum.reverse(files)} end)
  end

  defp new_file(project_id, %Upload{name: name} = upload, attrs) do
    with {:error, problem} <- Files.new(project_id, upload, attrs),
         do: {:error, "#{name} #{problem}"}
  end

  defp new_file(_project_id, _not_an_upload, _attrs), do: {:error, "must be a file"}

  @spec save_files([StoredFile.t()]) :: :ok | {:error, String.t()}
  def save_files(files) do
    Enum.reduce_while(files, :ok, fn file, :ok ->
      case Files.save(file) do
        {:ok, _file} -> {:cont, :ok}
        {:error, problem} -> {:halt, {:error, "#{file.name} #{problem}"}}
      end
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
