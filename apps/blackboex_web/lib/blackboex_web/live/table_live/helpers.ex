defmodule BlackboexWeb.TableLive.Helpers do
  @moduledoc "What the pages of the tables share: finding the table of the URL, and the dialogs."

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  import Phoenix.LiveView, only: [push_navigate: 2, put_flash: 3]

  alias Blackboex.Tables
  alias Blackboex.Tables.DataTable
  alias BlackboexWeb.Components.Helpers

  @doc "Calls `fun` with the table of the project, or goes back to the list."
  @spec with_table(
          Phoenix.LiveView.Socket.t(),
          String.t(),
          (DataTable.t() -> Phoenix.LiveView.Socket.t())
        ) :: Phoenix.LiveView.Socket.t()
  def with_table(socket, id, fun) do
    scope = socket.assigns.current_scope

    case Tables.get(scope.project.id, id) do
      nil ->
        socket
        |> put_flash(:error, "Table not found.")
        |> push_navigate(to: Helpers.project_path(scope, "/tables"))

      table ->
        fun.(table)
    end
  end

  @doc ~S|"1 row", "12 rows"|
  @spec rows_text(non_neg_integer()) :: String.t()
  def rows_text(1), do: "1 row"
  def rows_text(count), do: "#{count} rows"

  @impl true
  def build_confirm("delete_table", params) do
    %{
      title: "Delete #{params["name"]}?",
      description:
        "Its #{params["rows"]} go away too, and there is no way back. Flows and APIs that use this table start to fail.",
      variant: :danger,
      confirm_label: "Delete table",
      event: "delete_table",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm("delete_row", params) do
    %{
      title: "Delete this row?",
      description: "There is no way back.",
      variant: :danger,
      confirm_label: "Delete row",
      event: "delete_row",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end
