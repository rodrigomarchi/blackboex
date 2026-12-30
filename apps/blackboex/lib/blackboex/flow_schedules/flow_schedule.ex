defmodule Blackboex.FlowSchedules.FlowSchedule do
  @moduledoc """
  When a flow runs by itself, and with which input. A flow can have many.

  `next_run_at` is in UTC and exists only while the schedule is enabled. A run that the server
  missed, for example during a deploy, is still there when the server is back.
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Blackboex.FlowExecutor.SchemaValidator
  alias Blackboex.FlowSchedules.Cron

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "flow_schedules" do
    field :cron, :string
    field :timezone, :string, default: "UTC"
    field :input, :map, default: %{}
    field :enabled, :boolean, default: true
    field :next_run_at, :utc_datetime_usec

    belongs_to :flow, Blackboex.Flows.Flow

    timestamps(type: :utc_datetime_usec)
  end

  @doc "The schedule must have its `flow` loaded: the input has to fit its payload."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(schedule, attrs) do
    schedule
    |> cast(attrs, [:cron, :timezone, :input, :enabled])
    |> validate_required([:cron, :timezone, :enabled])
    |> validate_change(:cron, &check_cron/2)
    |> validate_change(:timezone, &check_timezone/2)
    |> check_input()
    |> put_next_run()
  end

  @doc "Moves the schedule to its next run."
  @spec advance(t()) :: Ecto.Changeset.t()
  def advance(schedule), do: change(schedule, next_run_at: next_run(schedule))

  defp check_cron(:cron, cron) do
    case Cron.parse(cron) do
      {:ok, _expression} -> []
      {:error, message} -> [cron: message]
    end
  end

  defp check_timezone(:timezone, timezone),
    do: if(Cron.timezone?(timezone), do: [], else: [timezone: "does not exist"])

  defp check_input(changeset) do
    nodes = changeset.data.flow.definition["nodes"] || []
    start = Enum.find(nodes, %{}, &(&1["type"] == "start"))

    case SchemaValidator.validate_payload(
           get_field(changeset, :input) || %{},
           start["data"]["payload_schema"]
         ) do
      {:ok, _input} ->
        changeset

      {:error, errors} ->
        add_error(changeset, :input, Enum.map_join(errors, "; ", &"#{&1.field} #{&1.message}"))
    end
  end

  # A new name for the same time does not move a run that is due now
  defp put_next_run(%{valid?: true} = changeset) do
    if changed?(changeset, :cron) or changed?(changeset, :timezone) or
         changed?(changeset, :enabled) or changeset.data.id == nil,
       do: put_change(changeset, :next_run_at, next_run(apply_changes(changeset))),
       else: changeset
  end

  defp put_next_run(changeset), do: changeset

  defp next_run(%{enabled: false}), do: nil

  defp next_run(%{cron: cron, timezone: timezone}) do
    {:ok, expression} = Cron.parse(cron)
    [next] = Cron.runs(expression, timezone, DateTime.utc_now(), limit: 1)
    next
  end
end
