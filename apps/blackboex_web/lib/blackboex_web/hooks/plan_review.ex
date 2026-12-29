defmodule BlackboexWeb.Hooks.PlanReview do
  @moduledoc """
  Handles the events of `<.plan_review_card>` in the four editors:

      on_mount BlackboexWeb.Hooks.PlanReview

  The hooks of the router run first, so `AuthorizeEvents` already checked who sends the event.
  The LiveView has the assigns `:pending_plan`, `:plan_first` and `:chat_loading`.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Blackboex.Agents.Engine
  alias Blackboex.Plans

  require Logger

  @spec on_mount(:default, map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket),
    do: {:cont, attach_hook(socket, :plan_review, :handle_event, &handle_event/3)}

  defp handle_event("toggle_plan_first", _params, socket),
    do: {:halt, assign(socket, plan_first: not socket.assigns.plan_first)}

  defp handle_event("approve_plan", _params, socket), do: {:halt, approve(socket)}

  defp handle_event("discard_plan", _params, socket) do
    if plan = socket.assigns.pending_plan, do: Plans.discard_plan(plan.id)
    {:halt, assign(socket, pending_plan: nil)}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp approve(%{assigns: %{pending_plan: %{id: plan_id}}} = socket) do
    scope = scope(socket.assigns)

    case Engine.approve_and_execute(Plans.get_plan!(plan_id), scope, scope.user) do
      {:ok, _approved, _job} ->
        assign(socket, pending_plan: nil, plan_first: false, chat_loading: true)

      {:error, reason} ->
        Logger.warning("approve_and_execute failed: #{inspect(reason)}")
        put_flash(socket, :error, "Could not start the build. Try again.")
    end
  end

  defp approve(socket), do: socket

  # The API editor finds the organization by itself on the routes without a project
  defp scope(%{org: %{} = org, current_scope: scope}), do: %{scope | organization: org}
  defp scope(%{current_scope: scope}), do: scope
end
