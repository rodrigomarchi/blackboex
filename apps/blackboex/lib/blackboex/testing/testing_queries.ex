defmodule Blackboex.Testing.TestingQueries do
  @moduledoc """
  Composable query builders for the requests of the Run tab.
  """

  import Ecto.Query, warn: false

  alias Blackboex.Testing.TestRequest

  @spec requests_for_api(binary(), pos_integer()) :: Ecto.Query.t()
  def requests_for_api(api_id, limit) do
    TestRequest
    |> where([tr], tr.api_id == ^api_id)
    |> order_by([tr], desc: tr.inserted_at, desc: tr.id)
    |> limit(^limit)
  end

  @spec delete_requests_for_api(binary()) :: Ecto.Query.t()
  def delete_requests_for_api(api_id) do
    TestRequest
    |> where([tr], tr.api_id == ^api_id)
  end
end
