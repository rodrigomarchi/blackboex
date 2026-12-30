defmodule BlackboexWeb.ViewerTimezone do
  @moduledoc "The time zone of the browser, which it sends when a LiveView connects."

  alias Blackboex.FlowSchedules

  @spec get(Phoenix.LiveView.Socket.t()) :: String.t()
  def get(socket) do
    timezone = (Phoenix.LiveView.get_connect_params(socket) || %{})["timezone"]
    if is_binary(timezone) and FlowSchedules.timezone?(timezone), do: timezone, else: "UTC"
  end
end
