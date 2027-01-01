defmodule Blackboex.Interfaces.Starters do
  @moduledoc """
  Pages that work from the first minute. Each one creates the table or the documents that it needs,
  a flow that uses them, and the page. The person changes the three as they want.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.ChatStarters
  alias Blackboex.Interfaces.FormStarters
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Knowledge
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Tables

  @modules %{"form" => FormStarters, "chat" => ChatStarters}

  @spec all(String.t()) :: [map()]
  def all(kind), do: @modules[kind].all()

  @doc """
  `flow_attrs` are more attributes of its flow, such as the identity of a sample. With `:name`, the
  page also has it.
  """
  @spec create(Project.t(), User.t() | nil, String.t(), String.t(), map()) ::
          {:ok, Interface.t()} | {:error, term()}
  def create(%Project{} = project, user, kind, id, flow_attrs) do
    case Enum.find(all(kind), &(&1.id == id)) do
      nil ->
        {:error, :not_found}

      starter ->
        plan = @modules[kind].plan(starter)

        page = if name = flow_attrs[:name], do: Map.put(plan.page, :title, name), else: plan.page

        flow_attrs =
          Map.merge(
            %{
              name: starter.name,
              description: starter.description,
              user_id: user && user.id
            },
            flow_attrs
          )

        Repo.transact(fn -> create_all(%{plan | page: page}, project, kind, flow_attrs) end)
    end
  end

  defp create_all(plan, project, kind, flow_attrs) do
    with {:ok, data} <- create_data(plan.data, project),
         {:ok, flow} <-
           flow_attrs
           |> Map.merge(%{
             definition: plan.definition.(data),
             organization_id: project.organization_id,
             project_id: project.id
           })
           |> Flows.create_flow(),
         do: Interfaces.create(flow, kind, plan.page)
  end

  defp create_data(nil, _project), do: {:ok, nil}

  defp create_data({:table, attrs, rows}, project) do
    attrs = %{attrs | name: free_name(attrs.name, Tables.list(project.id))}

    with {:ok, table} <- Tables.create(project, attrs),
         {:ok, _count} <- Tables.insert_rows(table, rows),
         do: {:ok, table}
  end

  defp create_data({:documents, attrs, texts}, project) do
    attrs = %{attrs | name: free_name(attrs.name, Knowledge.list(project.id))}

    with {:ok, collection} <- Knowledge.create(project, attrs) do
      for {name, text} <- texts, do: {:ok, _document} = Knowledge.add_text(collection, name, text)
      {:ok, collection}
    end
  end

  defp free_name(name, others) do
    taken = Enum.map(others, & &1.name)

    [name]
    |> Stream.concat(Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{name} #{&1}"))
    |> Enum.find(&(&1 not in taken))
  end
end
