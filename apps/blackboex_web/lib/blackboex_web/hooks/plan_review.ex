defmodule BlackboexWeb.Hooks.PlanReview do
  @moduledoc """
  Handles the events of `<.plan_review_card>` in the four editors:

      on_mount BlackboexWeb.Hooks.PlanReview

  The hooks of the router run first, so `AuthorizeEvents` already checked who sends the event.
  The LiveView has the assigns `:pending_plan` (from `pending/2`), `:plan_first` and `:chat_loading`.
  """

  import Phoenix.Component, only: [assign: 2, update: 3]
  import Phoenix.LiveView, only: [attach_hook: 4, put_flash: 3]

  alias Blackboex.Agents.Engine
  alias Blackboex.Plans
  alias BlackboexWeb.ApiLive.Edit.ChatLiveHelpers
  alias BlackboexWeb.Helpers.AgentChat

  require Logger

  @spec on_mount(:default, map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, _params, _session, socket),
    do: {:cont, attach_hook(socket, :plan_review, :handle_event, &handle_event/3)}

  @type plan :: %{
          id: Ecto.UUID.t(),
          subject: {atom(), Ecto.UUID.t()},
          title: String.t(),
          markdown: String.t(),
          editing: boolean()
        }

  @doc "The plan that waits for the person, for `:pending_plan`, or `nil`."
  @spec pending(atom(), Ecto.UUID.t()) :: plan() | nil
  def pending(subject_type, subject_id) do
    if plan = Plans.get_draft_plan(subject_type, subject_id) do
      %{
        id: plan.id,
        subject: {subject_type, subject_id},
        title: plan.title,
        markdown: plan.markdown_body,
        editing: false
      }
    end
  end

  defp handle_event("toggle_plan_first", _params, socket),
    do: {:halt, assign(socket, plan_first: not socket.assigns.plan_first)}

  defp handle_event("edit_plan", _params, socket),
    do: {:halt, change(socket, &%{&1 | editing: not &1.editing})}

  defp handle_event("change_plan", %{"plan" => text}, socket) when is_binary(text),
    do: {:halt, change(socket, &%{&1 | markdown: text})}

  defp handle_event("approve_plan", _params, socket), do: {:halt, approve(socket)}

  defp handle_event("discard_plan", _params, socket) do
    case socket.assigns.pending_plan do
      nil ->
        {:halt, socket}

      plan ->
        Plans.discard_plan(plan.id)
        {:halt, socket |> assign(pending_plan: nil) |> say_discarded()}
    end
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  # The chat of an API has a timeline of events, and the others have messages
  defp say_discarded(%{assigns: %{agent_events: events}} = socket) do
    event = ChatLiveHelpers.decided(:discarded, DateTime.utc_now(), length(events))
    assign(socket, agent_events: events ++ [event])
  end

  defp say_discarded(socket), do: AgentChat.decided(socket, :discarded)

  defp change(%{assigns: %{pending_plan: nil}} = socket, _change), do: socket

  defp change(%{assigns: %{pending_plan: plan}} = socket, change),
    do: assign(socket, pending_plan: change.(plan))

  defp approve(
         %{assigns: %{pending_plan: %{id: id, subject: {type, subject_id}} = shown}} = socket
       ) do
    case Plans.get_draft_plan(type, subject_id) do
      %{id: ^id} = plan ->
        build(socket, plan, shown.markdown)

      _other ->
        socket
        |> assign(pending_plan: pending(type, subject_id))
        |> put_flash(:error, "This plan is not the last one any more.")
    end
  end

  defp approve(socket), do: socket

  defp build(socket, plan, markdown) do
    scope = scope(socket.assigns)

    case Engine.approve_and_execute(plan, scope, scope.user, markdown_body: markdown) do
      {:ok, approved, _job} ->
        socket
        |> assign(pending_plan: nil, plan_first: false, chat_loading: true)
        |> say(Plans.approval_message(approved))

      {:error, reason} ->
        Logger.warning("approve_and_execute failed: #{inspect(reason)}")
        put_flash(socket, :error, "Could not start the build. Try again.")
    end
  end

  # The same message that the run saves in the conversation
  defp say(socket, text) do
    message = %{type: :message, role: "user", content: text, timestamp: DateTime.utc_now()}
    key = if Map.has_key?(socket.assigns, :agent_events), do: :agent_events, else: :chat_messages
    update(socket, key, &(&1 ++ [message]))
  end

  # The API editor finds the organization by itself on the routes without a project
  defp scope(%{org: %{} = org, current_scope: scope}), do: %{scope | organization: org}
  defp scope(%{current_scope: scope}), do: scope
end
