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
  def form_fixture(attrs \\ %{}) do
    {place, attrs} = Map.split(attrs, [:user, :org, :project])
    {schema, attrs} = Map.pop(attrs, :payload_schema, default_schema())
    {published, attrs} = Map.pop(attrs, :published, true)
    {flow, attrs} = Map.pop_lazy(attrs, :flow, fn -> flow(place, schema) end)

    {:ok, form} = Interfaces.create(flow, "form", attrs)
    {:ok, form} = if published, do: Interfaces.publish(form), else: {:ok, form}
    form
  end

  defp flow(place, schema) do
    definition = FlowsFixtures.linear_definition([], start: %{"payload_schema" => schema})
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
