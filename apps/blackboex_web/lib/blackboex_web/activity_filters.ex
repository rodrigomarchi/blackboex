defmodule BlackboexWeb.ActivityFilters do
  @moduledoc "What the address of the activity screen shows: a person, a kind and a period."

  alias Blackboex.Audit
  alias BlackboexWeb.Components.Shared.Pager

  @periods [{"Last 24 hours", 1}, {"Last 7 days", 7}, {"Last 30 days", 30}, {"Last 90 days", 90}]
  @default_days 30

  @type t :: %{
          user_id: integer() | :server | nil,
          group: atom() | nil,
          days: pos_integer() | nil,
          page: pos_integer()
        }

  @doc "What a wrong parameter asks is not there."
  @spec read(map()) :: t()
  def read(params) do
    %{
      user_id: person(params["person"]),
      group: Enum.find(Audit.groups(), &(to_string(&1) == params["kind"])),
      days: days(params["days"]),
      page: Pager.read_page(params["page"])
    }
  end

  @spec to_audit(t()) :: Audit.filters()
  def to_audit(view), do: Map.take(view, [:user_id, :group, :days])

  @spec path(String.t(), t(), keyword()) :: String.t()
  def path(base, view, changes \\ []) do
    view = Map.merge(view, Map.new(changes))

    query =
      [
        person: view.user_id,
        kind: view.group,
        days: if(view.days != @default_days, do: view.days || "all"),
        page: if(view.page > 1, do: view.page)
      ]
      |> Enum.reject(fn {_name, value} -> value == nil end)

    if query == [], do: base, else: "#{base}?#{URI.encode_query(query)}"
  end

  @doc "The options of the period, for a select."
  @spec periods() :: [{String.t(), term()}]
  def periods, do: @periods ++ [{"All the time", "all"}]

  defp person("server"), do: :server

  defp person(text) when is_binary(text) do
    case Integer.parse(text) do
      {id, ""} when id in 1..2_147_483_647 -> id
      _wrong -> nil
    end
  end

  defp person(_none), do: nil

  defp days("all"), do: nil

  defp days(text) do
    Enum.find_value(@periods, @default_days, fn {_label, days} ->
      if to_string(days) == text, do: days
    end)
  end
end
