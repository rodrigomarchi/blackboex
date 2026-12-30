defmodule Blackboex.Interfaces.Starters do
  @moduledoc """
  Pages that work from the first minute. Each one creates a table when it needs one, a flow that
  uses it, and the page. The person changes the three as they want.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.ChatStarters
  alias Blackboex.Interfaces.FormStarters
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Tables

  @modules %{"form" => FormStarters, "chat" => ChatStarters}

  @spec all(String.t()) :: [map()]
  def all(kind), do: @modules[kind].all()

  @doc "`flow_attrs` are more attributes of its flow, such as the identity of a sample."
  @spec create(Project.t(), User.t() | nil, String.t(), String.t(), map()) ::
          {:ok, Interface.t()} | {:error, term()}
  def create(%Project{} = project, user, kind, id, flow_attrs) do
    case Enum.find(all(kind), &(&1.id == id)) do
      nil ->
        {:error, :not_found}

      starter ->
        plan = @modules[kind].plan(starter)

        flow_attrs =
          Map.merge(flow_attrs, %{
            name: starter.name,
            description: starter.description,
            user_id: user && user.id
          })

        Repo.transact(fn -> create_all(plan, project, kind, flow_attrs) end)
    end
  end

  defp create_all(plan, project, kind, flow_attrs) do
    with {:ok, table} <- create_table(plan, project),
         {:ok, flow} <-
           flow_attrs
           |> Map.merge(%{
             definition: plan.definition.(table),
             organization_id: project.organization_id,
             project_id: project.id
           })
           |> Flows.create_flow(),
         do: Interfaces.create(flow, kind, plan.page)
  end

  defp create_table(%{table: nil}, _project), do: {:ok, nil}

  defp create_table(%{table: attrs, rows: rows}, project) do
    with {:ok, table} <-
           Tables.create(project, %{attrs | name: free_name(attrs.name, project)}),
         {:ok, _count} <- Tables.insert_rows(table, rows),
         do: {:ok, table}
  end

  defp free_name(name, project) do
    taken = for table <- Tables.list(project.id), do: table.name

    [name]
    |> Stream.concat(Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{name} #{&1}"))
    |> Enum.find(&(&1 not in taken))
  end
end
