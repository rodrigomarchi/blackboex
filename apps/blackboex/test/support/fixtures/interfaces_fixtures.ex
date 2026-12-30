defmodule Blackboex.InterfacesFixtures do
  @moduledoc "Test helpers for the pages where people start a flow."

  alias Blackboex.Flows
  alias Blackboex.FlowsFixtures
  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Samples.FlowTemplates.Builder

  @doc """
  Creates a published form. Options: `:flow`, or `:payload_schema` of a new one (by default a
  required `name`, an `email` and an integer `age`), `:published`, and the attributes of the form.
  The options of `flow_fixture/1` (`:user`, `:org`, `:project`) choose where the new flow is.
  """
  @spec form_fixture(map()) :: Interface.t()
  def form_fixture(attrs \\ %{}),
    do: attrs |> Map.put_new(:payload_schema, default_schema()) |> page("form")

  @doc """
  Creates a published chat. By default its Start step has only the `message`, and the answer is
  "You said: " with it. It has the options of `form_fixture/1`, and `:nodes`: the steps of the
  flow, in the format of `linear_definition/2`.
  """
  @spec chat_fixture(map()) :: Interface.t()
  def chat_fixture(attrs \\ %{}) do
    attrs
    |> Map.put_new(:payload_schema, [Builder.field("message", "string", true)])
    |> Map.put_new(:nodes, [
      {"elixir_code", %{"code" => ~S|{"You said: #{input["message"]}", state}|}}
    ])
    |> page("chat")
  end

  defp page(attrs, kind) do
    {place, attrs} = Map.split(attrs, [:user, :org, :project])
    {schema, attrs} = Map.pop!(attrs, :payload_schema)
    {nodes, attrs} = Map.pop(attrs, :nodes, [])
    {published, attrs} = Map.pop(attrs, :published, true)
    {flow, attrs} = Map.pop_lazy(attrs, :flow, fn -> flow(place, schema, nodes) end)

    {:ok, page} = Interfaces.create(flow, kind, attrs)
    {:ok, page} = if published, do: Interfaces.publish(page), else: {:ok, page}
    page
  end

  defp flow(place, schema, nodes) do
    definition = FlowsFixtures.linear_definition(nodes, start: %{"payload_schema" => schema})
    {:ok, flow} = place |> FlowsFixtures.flow_fixture() |> Flows.update_definition(definition)
    flow
  end

  defp default_schema do
    [
      Builder.field("name", "string", true),
      Builder.field("email", "string", false),
      Builder.field("age", "integer", false, %{"min" => 18})
    ]
  end
end
