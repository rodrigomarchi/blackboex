defmodule Blackboex.Flows.Versions do
  @moduledoc """
  The history of a flow: each change of its definition is a new version, with its number.

  Going back to an earlier version is also a change, so it never deletes anything.
  """

  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.FlowVersion
  alias Blackboex.Flows.VersionQueries
  alias Blackboex.Repo

  @type meta :: %{
          optional(:origin) => String.t(),
          optional(:summary) => String.t() | nil,
          optional(:user_id) => integer() | nil
        }

  @doc "Saves a flow. When its definition changes, that is a new version."
  @spec save(Ecto.Changeset.t(), meta()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def save(%Ecto.Changeset{} = changeset, meta) do
    changed? = is_map_key(changeset.changes, :definition)

    # The update locks the row of the flow, so two changes never get the same number
    Repo.transact(fn ->
      with {:ok, flow} <- Repo.insert_or_update(changeset), do: record(flow, changed?, meta)
    end)
  end

  @spec list(Flow.t()) :: [FlowVersion.t()]
  def list(%Flow{id: id}), do: id |> VersionQueries.for_flow() |> Repo.all()

  @spec get(Flow.t(), integer()) :: FlowVersion.t() | nil
  def get(%Flow{id: id}, number), do: id |> VersionQueries.by_number(number) |> Repo.one()

  @spec number_of(Flow.t(), map() | nil) :: pos_integer() | nil
  def number_of(%Flow{}, nil), do: nil

  def number_of(%Flow{id: id}, definition),
    do: id |> VersionQueries.number_of(definition) |> Repo.one()

  @spec restore(Flow.t(), integer(), integer() | nil) ::
          {:ok, Flow.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def restore(%Flow{} = flow, number, user_id) do
    case get(flow, number) do
      nil ->
        {:error, :not_found}

      version ->
        flow
        |> Flow.definition_changeset(%{definition: version.definition})
        |> save(%{origin: "restored", summary: "Back to version #{number}", user_id: user_id})
    end
  end

  defp record(flow, false, _meta), do: {:ok, flow}

  defp record(flow, true, meta) do
    attrs = %{
      flow_id: flow.id,
      number: (flow.id |> VersionQueries.last_number() |> Repo.one() || 0) + 1,
      definition: flow.definition,
      origin: meta[:origin] || "edited",
      summary: meta[:summary],
      created_by_id: meta[:user_id]
    }

    with {:ok, _version} <- %FlowVersion{} |> FlowVersion.changeset(attrs) |> Repo.insert(),
         do: {:ok, flow}
  end
end
