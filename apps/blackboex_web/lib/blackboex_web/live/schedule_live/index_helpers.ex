defmodule BlackboexWeb.ScheduleLive.IndexHelpers do
  @moduledoc "Dialogs of the schedules page."

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  @impl true
  def build_confirm("delete", params) do
    %{
      title: "Delete schedule?",
      description: "The flow stays, and so do its past executions. It stops running by itself.",
      variant: :danger,
      confirm_label: "Delete",
      event: "delete",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end
