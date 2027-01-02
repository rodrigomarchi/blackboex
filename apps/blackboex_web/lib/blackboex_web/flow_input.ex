defmodule BlackboexWeb.FlowInput do
  @moduledoc """
  What a person writes to start a flow, in the pages that start one without a form: the run by
  hand, the cases of quality and the schedules. `Components.FlowEditor.InputFields` shows it.

      on_mount BlackboexWeb.FlowInput

  The Start step says which fields the flow has. Without them, the input is JSON. The assign
  `flow_input` has everything, and the events of the fields end here. The page that has the
  fields inside a form of its own calls `change/2`.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [attach_hook: 4]

  alias Blackboex.Files
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.SampleInput
  alias Blackboex.Interfaces
  alias BlackboexWeb.Components.Shared.ValueField
  alias BlackboexWeb.FileUploads
  alias Phoenix.LiveView.Socket

  @empty %{
    flow: nil,
    schema: [],
    fields: [],
    values: %{},
    others: %{},
    json: "{}",
    errors: %{},
    error: nil
  }

  @spec on_mount(:default, map(), map(), Socket.t()) :: {:cont, Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(flow_input: @empty)
     |> attach_hook(:flow_input, :handle_event, &handle_event/3)}
  end

  @doc "Starts with an input that exists, or with an example that the flow accepts."
  @spec open(Socket.t(), Flow.t(), map() | nil) :: Socket.t()
  def open(%{assigns: %{flow_input: before}} = socket, flow, input \\ nil) do
    input = input || SampleInput.generate(flow)
    {fields, values} = Interfaces.input_fields(flow, input)
    schema = Flows.payload_schema(flow)

    socket
    |> FileUploads.clear_fields(before.fields)
    |> FileUploads.allow_fields(new_places(socket, fields), flow.project_id)
    |> assign(
      flow_input: %{
        @empty
        | flow: flow,
          schema: schema,
          fields: fields,
          values: values,
          others: Map.drop(input, Enum.map(schema, & &1["name"])),
          json: if(input == %{}, do: "{}", else: Jason.encode!(input, pretty: true))
      }
    )
  end

  @doc "The same, but what the person wrote stays while the flow asks for the same fields."
  @spec reopen(Socket.t(), Flow.t()) :: Socket.t()
  def reopen(%{assigns: %{flow_input: input}} = socket, flow) do
    if input.flow && input.schema == Flows.payload_schema(flow),
      do: put(socket, flow: flow, errors: %{}, error: nil),
      else: open(socket, flow)
  end

  @doc "What the form sent when a field changed."
  @spec change(Socket.t(), map()) :: Socket.t()
  def change(%{assigns: %{flow_input: input}} = socket, params) do
    put(socket,
      values: typed(input, params),
      errors: ValueField.errors_after_change(input.errors, params)
    )
  end

  @doc """
  Gives the input to `save`, which answers `{:ok, result}` or `{:error, reason}`. The files that
  arrived are in the project only when it is ok. `{:wrong, socket}` shows what is wrong in each field.
  """
  @spec read(Socket.t(), map(), (map() -> {:ok, result} | {:error, reason})) ::
          {:ok, result} | {:error, reason} | {:wrong, Socket.t()}
        when result: term(), reason: term()
  def read(%{assigns: %{flow_input: %{fields: []} = input}} = socket, _params, save) do
    case Jason.decode(input.json) do
      {:ok, %{} = value} -> save.(value)
      {:ok, _value} -> {:wrong, put(socket, error: "Must be a JSON object")}
      {:error, _reason} -> {:wrong, put(socket, error: "This is not valid JSON.")}
    end
  end

  def read(socket, params, save) do
    socket = change(socket, params)
    %{fields: fields, values: values} = socket.assigns.flow_input

    data = ValueField.from_inputs(fields, values)
    uploads = FileUploads.read_fields(socket, fields)

    case FileUploads.store_fields(socket, uploads, &build(socket, data, &1, save)) do
      {:ok, result} -> {:ok, result}
      {:error, {:not_saved, reason}} -> {:error, reason}
      {:error, errors} -> {:wrong, put(socket, errors: errors)}
    end
  end

  # ── Events ───────────────────────────────────────────────────

  defp handle_event("flow_input", params, socket), do: {:halt, change(socket, params)}

  defp handle_event("flow_input_json", %{"value" => text}, socket) when is_binary(text),
    do: {:halt, put(socket, json: text, error: nil)}

  defp handle_event("flow_input_file", %{"name" => name, "file" => id}, socket) do
    values =
      Map.replace_lazy(socket.assigns.flow_input.values, name, fn files ->
        files |> List.wrap() |> Enum.reject(&(&1["file_id"] == id))
      end)

    {:halt, put(socket, values: values)}
  end

  defp handle_event("flow_input_others", _params, socket), do: {:halt, put(socket, others: %{})}

  defp handle_event("cancel_file", params, socket),
    do: {:halt, FileUploads.cancel(socket, params)}

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  # A place that has files cannot change. They go away only after this event
  defp new_places(socket, fields) do
    uploads = socket.assigns[:uploads] || %{}
    Enum.reject(fields, &match?(%{entries: [_ | _]}, uploads[&1.name]))
  end

  # ── Data ─────────────────────────────────────────────────────

  defp put(socket, changes),
    do: assign(socket, flow_input: Map.merge(socket.assigns.flow_input, Map.new(changes)))

  # The browser only sends texts. The files that the input has are already here
  defp typed(%{fields: fields, values: values}, params) do
    names = for %{max_files: 0, name: name} <- fields, do: name
    sent = if is_map(params["answers"]), do: params["answers"], else: %{}
    Map.merge(values, Map.take(sent, names))
  end

  defp build(socket, data, stored, save) do
    %{flow: flow, fields: fields, others: others} = socket.assigns.flow_input

    files = Map.merge(kept_files(flow.project_id, fields, data), stored, &all_files/3)

    with {:ok, input} <- Interfaces.build_input(flow, fields, Map.merge(data, files)),
         do: others |> Map.merge(input) |> save.() |> not_saved()
  end

  defp not_saved({:error, reason}), do: {:error, {:not_saved, reason}}
  defp not_saved(ok), do: ok

  defp kept_files(project_id, fields, data) do
    for %{max_files: max, name: name} when max > 0 <- fields, into: %{} do
      files = data[name] |> List.wrap() |> Enum.map(&Files.get(project_id, &1["file_id"]))
      {name, if(nil in files, do: {:error, "has a file that no longer exists"}, else: files)}
    end
  end

  defp all_files(_name, {:error, _message} = error, _new), do: error
  defp all_files(_name, _kept, {:error, _message} = error), do: error
  defp all_files(_name, kept, new), do: kept ++ new
end
