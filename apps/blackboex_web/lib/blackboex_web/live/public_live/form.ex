defmodule BlackboexWeb.PublicLive.Form do
  @moduledoc """
  A form that people answer, in its public address. The answer starts the flow, and the page can
  wait for what the flow gives. What went wrong inside is never shown here.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.FormView
  import BlackboexWeb.Components.Interfaces.PublicFrame
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Markdown

  alias Blackboex.Interfaces
  alias BlackboexWeb.Components.Shared.ValueField

  @wait_ms 1_000

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    form = Interfaces.get_by_token(token, "form")
    user = socket.assigns.current_scope && socket.assigns.current_scope.user

    {:ok,
     assign(socket,
       page_title: if(form && Interfaces.allowed?(form, user), do: form.title, else: "Form"),
       form: form,
       user: user,
       state: state(form, user),
       fields: if(form, do: Interfaces.fields(form), else: []),
       values: %{},
       errors: %{},
       error: nil,
       execution_id: nil,
       result: nil
     )}
  end

  @impl true
  def handle_event("change", params, socket),
    do: {:noreply, assign(socket, values: params["answers"] || %{})}

  def handle_event("send", params, %{assigns: %{state: :open}} = socket) do
    values = params["answers"] || %{}
    %{form: form, fields: fields, user: user} = socket.assigns

    with {:ok, data} <- ValueField.from_inputs(fields, values),
         {:ok, %{execution_id: id}} <- Interfaces.submit(form, data, user) do
      {:noreply, sent(assign(socket, execution_id: id, errors: %{}, error: nil))}
    else
      {:error, {:fields, errors}} -> {:noreply, wrong(socket, values, errors)}
      {:error, %{} = errors} -> {:noreply, wrong(socket, values, errors)}
      {:error, :closed} -> {:noreply, assign(socket, state: :closed)}
      {:error, :limit} -> {:noreply, assign(socket, values: values, error: limit_message())}
    end
  end

  def handle_event("send", _params, socket), do: {:noreply, socket}

  def handle_event("again", _params, socket),
    do: {:noreply, assign(socket, state: :open, values: %{}, result: nil, execution_id: nil)}

  @impl true
  def handle_info({:check, id}, %{assigns: %{execution_id: id}} = socket) do
    case Interfaces.result(socket.assigns.form, id) do
      {:done, output} -> {:noreply, assign(socket, state: :done, result: output)}
      :failed -> {:noreply, assign(socket, state: :failed)}
      state -> {:noreply, socket |> assign(state: state) |> check_later()}
    end
  end

  # The person already started another answer
  def handle_info({:check, _id}, socket), do: {:noreply, socket}

  @impl true
  def render(%{state: state} = assigns) when state in [:missing, :log_in, :forbidden] do
    ~H"""
    <.public_frame color="blue" class="min-h-screen justify-center px-4">
      <div class="mx-auto w-full max-w-md">
        <.sheet title="">
          <.notice
            :if={@state == :missing}
            icon="hero-magnifying-glass"
            title="There is nothing here"
          >
            Check the link, or ask for a new one.
          </.notice>
          <.notice :if={@state == :log_in} icon="hero-lock-closed" title="This form is for the team">
            <p>Log in to answer it.</p>
            <.button variant="primary" href={"/f/#{@form.token}/log-in"}>Log in</.button>
          </.notice>
          <.notice
            :if={@state == :forbidden}
            icon="hero-lock-closed"
            title="This form is for the team"
          >
            Your account cannot see its project. Ask an admin to add you.
          </.notice>
        </.sheet>
        <.made_with />
      </div>
    </.public_frame>
    """
  end

  def render(assigns) do
    ~H"""
    <.public_frame color={@form.color} class="min-h-screen px-4 pt-10 sm:pt-16">
      <main class="mx-auto w-full max-w-xl flex-1">
        <.sheet title={@form.title} description={if @state == :open, do: @form.description}>
          <.form_view
            :if={@state == :open}
            id="public-form"
            form={@form}
            fields={@fields}
            values={@values}
            errors={@errors}
            error={@error}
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
            <.again />
          </.notice>
          <div :if={@state == :done} class="space-y-6" data-role="result">
            <.result output={@result} />
            <.again />
          </div>
        </.sheet>
      </main>
      <.made_with />
    </.public_frame>
    """
  end

  defp again(assigns) do
    ~H"""
    <.button variant="outline" size="sm" phx-click="again">Send another</.button>
    """
  end

  attr :output, :any, required: true

  # One text is an answer to read, and more than that is a list of data
  defp result(assigns) do
    text =
      case assigns.output do
        text when is_binary(text) -> text
        %{} = map when map_size(map) == 1 -> map |> Map.values() |> hd()
        _data -> nil
      end

    assigns = assign(assigns, :text, is_binary(text) && text)

    ~H"""
    <.markdown :if={@text} content={@text} class="chat-markdown text-sm leading-relaxed" />
    <.data_view :if={!@text} data={@output} />
    <p :if={@output in [nil, "", %{}, []]} class="text-sm text-muted-foreground">Done.</p>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp state(nil, _user), do: :missing

  defp state(form, user) do
    cond do
      Interfaces.allowed?(form, user) -> if Interfaces.open?(form), do: :open, else: :closed
      user == nil -> :log_in
      true -> :forbidden
    end
  end

  defp sent(%{assigns: %{form: %{ending: "result"}}} = socket),
    do: socket |> assign(state: :running) |> check_later()

  defp sent(socket), do: assign(socket, state: :sent)

  defp check_later(socket) do
    Process.send_after(self(), {:check, socket.assigns.execution_id}, @wait_ms)
    socket
  end

  defp wrong(socket, values, errors),
    do: assign(socket, values: values, errors: errors, error: "Check the fields above.")

  defp limit_message,
    do:
      "Too many people are answering now. What you wrote is still here: try again in some minutes."
end
