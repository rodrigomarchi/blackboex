defmodule BlackboexWeb.PublicLive.Form do
  @moduledoc """
  A form that people answer, in its public address. The answer starts the flow, and the page can
  wait for what the flow gives. What went wrong inside is never shown here.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.FormView
  import BlackboexWeb.Components.Interfaces.PublicFrame
  import BlackboexWeb.Components.Interfaces.ResultView

  alias Blackboex.Interfaces
  alias BlackboexWeb.Components.Shared.ValueField
  alias BlackboexWeb.FileAccess
  alias BlackboexWeb.FileUploads
  alias BlackboexWeb.PublicLive.Access

  @wait_ms 1_000

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    form = Interfaces.get_by_token(token, "form")
    user = Access.user(socket)

    fields = if form, do: Interfaces.fields(form), else: []

    {:ok,
     socket
     |> FileUploads.allow_fields(fields, form && form.flow.project_id)
     |> assign(
       page_title: Access.title(form, user, "Form"),
       form: form,
       user: user,
       state: Access.state(form, user, socket.assigns.live_action),
       fields: fields,
       values: %{},
       errors: %{},
       error: nil,
       execution_id: nil,
       result: nil
     )}
  end

  @impl true
  def handle_event("change", params, socket) do
    errors = ValueField.errors_after_change(socket.assigns.errors, params)
    error = if errors != %{}, do: socket.assigns.error
    {:noreply, assign(socket, values: params["answers"] || %{}, errors: errors, error: error)}
  end

  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

  def handle_event("send", params, %{assigns: %{state: :open}} = socket) do
    values = params["answers"] || %{}
    %{form: form, fields: fields, user: user} = socket.assigns

    data = ValueField.from_inputs(fields, values)
    files = FileUploads.read_fields(socket, fields)

    case Interfaces.submit(form, Map.merge(data, files), user) do
      {:ok, %{execution_id: id}} ->
        socket = FileUploads.clear_fields(socket, fields)

        {:noreply,
         sent(assign(socket, execution_id: id, values: values, errors: %{}, error: nil))}

      {:error, {:fields, errors}} ->
        {:noreply, wrong(socket, values, errors)}

      {:error, :closed} ->
        {:noreply, assign(socket, values: values, error: closed_message())}

      {:error, :limit} ->
        {:noreply, assign(socket, values: values, error: limit_message())}
    end
  end

  def handle_event("send", _params, socket), do: {:noreply, socket}

  # Who has to send it again does not write it again
  def handle_event("again", _params, %{assigns: %{state: state}} = socket) do
    values = if state == :failed, do: socket.assigns.values, else: %{}
    socket = assign(socket, state: :open, values: values, result: nil, execution_id: nil)
    {:noreply, push_event(socket, "form:answer", %{id: nil})}
  end

  # The browser has it from before a reload
  def handle_event("resume", %{"id" => id}, %{assigns: %{state: state}} = socket)
      when state in [:open, :closed] and is_binary(id) do
    case Interfaces.result(socket.assigns.form, id) do
      nil -> {:noreply, push_event(socket, "form:answer", %{id: nil})}
      result -> {:noreply, socket |> assign(execution_id: id) |> put_result(result)}
    end
  end

  def handle_event("resume", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:check, id}, %{assigns: %{execution_id: id, form: form}} = socket),
    do: {:noreply, put_result(socket, Interfaces.result(form, id))}

  # The person already started another answer
  def handle_info({:check, _id}, socket), do: {:noreply, socket}

  @impl true
  def render(%{state: state} = assigns) when state in [:missing, :log_in, :forbidden] do
    ~H"""
    <.closed_door state={@state} name="form" log_in_path={@form && ~p"/f/#{@form.token}/log-in"} />
    """
  end

  def render(assigns) do
    ~H"""
    <.public_frame
      id="public-form-frame"
      color={@form.color}
      look={@form.look}
      class={@live_action == :show && "min-h-screen px-4 pt-10 sm:pt-16"}
      phx-hook={@live_action == :embed && "FrameHeight"}
    >
      <main
        id="public-form-main"
        class={["mx-auto w-full flex-1", @live_action == :show && "max-w-xl"]}
        phx-hook={@form.ending == "result" && "FormAnswer"}
        data-key={@form.token}
      >
        <.sheet title={@form.title} description={if @state == :open, do: @form.description}>
          <.form_view
            :if={@state == :open}
            id="public-form"
            form={@form}
            fields={@fields}
            values={@values}
            errors={@errors}
            error={@error}
            uploads={assigns[:uploads] || %{}}
          />
          <.notice :if={@state == :closed} icon="hero-moon" title="This form is closed">
            It does not take answers now.
          </.notice>
          <.notice :if={@state == :sent} icon="hero-check" title="Sent" data-role="sent">
            <p class="whitespace-pre-line" phx-no-format>{@form.done_message}</p>
            <.again />
          </.notice>
          <.notice :if={@state == :running} icon="hero-arrow-path" title="Working on it" busy>
            The answer appears here in a moment.
          </.notice>
          <.notice :if={@state == :waiting} icon="hero-clock" title="It waits for a person">
            You can leave this page open. The answer appears here by itself.
          </.notice>
          <.notice
            :if={@state == :failed}
            icon="hero-exclamation-triangle"
            title="Something went wrong"
          >
            <p>We received what you sent, but could not finish it. Try again later.</p>
            <.again label="Try again" />
          </.notice>
          <div :if={@state == :done} class="space-y-6" data-role="result">
            <.result_view
              output={@result}
              file_path={&FileAccess.signed_path(&1, @form.flow.project_id)}
            />
            <.again />
          </div>
        </.sheet>
      </main>
      <.made_with :if={@live_action == :show} />
    </.public_frame>
    """
  end

  attr :label, :string, default: "Send another"

  defp again(assigns) do
    ~H"""
    <.button variant="outline" size="sm" phx-click="again">{@label}</.button>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp sent(%{assigns: %{form: %{ending: "result"}, execution_id: id}} = socket) do
    socket
    |> assign(state: :running)
    |> push_event("form:answer", %{id: id})
    |> check_later()
  end

  defp sent(socket), do: assign(socket, state: :sent)

  defp put_result(socket, {:done, output}), do: assign(socket, state: :done, result: output)
  defp put_result(socket, :failed), do: assign(socket, state: :failed)
  # The history of the project was deleted while the page was open
  defp put_result(socket, nil), do: assign(socket, state: :failed)
  defp put_result(socket, state), do: socket |> assign(state: state) |> check_later()

  defp check_later(socket) do
    Process.send_after(self(), {:check, socket.assigns.execution_id}, @wait_ms)
    socket
  end

  defp wrong(socket, values, errors),
    do: assign(socket, values: values, errors: errors, error: "Check the fields above.")

  # It was open when the person began
  defp closed_message,
    do:
      "This form just closed, and your answer was not sent. What you wrote is still here: copy it."

  defp limit_message,
    do:
      "Too many people are answering now. What you wrote is still here: try again in some minutes."
end
