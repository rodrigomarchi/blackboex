defmodule Blackboex.FlowsFixtures do
  @moduledoc """
  Test helpers for creating Flow entities.
  """

  alias Blackboex.Flows
  alias Blackboex.FlowSchedules
  alias Blackboex.Samples.FlowTemplates.Builder

  @doc """
  Creates a flow for the given user and organization.

  ## Options

    * `:user` - the owner user (required, or auto-created with org)
    * `:org` - the organization (required, or auto-created with user)
    * `:name` - flow name (default: auto-generated)
    * Any additional attrs are passed through to `Flows.create_flow/1`

  Returns the Flow struct.
  """
  @spec flow_fixture(map()) :: Blackboex.Flows.Flow.t()
  def flow_fixture(attrs \\ %{}) do
    {user, org, project} = Blackboex.OrganizationsFixtures.owner_fixture(attrs)

    known_keys = [:user, :org, :project, :name]
    extra = Map.drop(attrs, known_keys)

    {:ok, flow} =
      Flows.create_flow(
        Map.merge(
          %{
            name: attrs[:name] || "Test Flow #{System.unique_integer([:positive])}",
            organization_id: org.id,
            project_id: project.id,
            user_id: user.id
          },
          extra
        )
      )

    flow
  end

  @doc """
  Creates a flow from a template.

  ## Options

    * `:user` - the owner user (required, or auto-created with org)
    * `:org` - the organization (required, or auto-created with user)
    * `:template_id` - template id (default: "hello_world")
    * `:name` - flow name (default: auto-generated)

  Returns the Flow struct.
  """
  @spec flow_from_template_fixture(map()) :: Blackboex.Flows.Flow.t()
  def flow_from_template_fixture(attrs \\ %{}) do
    {user, org, project} = Blackboex.OrganizationsFixtures.owner_fixture(attrs)

    template_id = attrs[:template_id] || "hello_world"

    {:ok, flow} =
      Flows.create_flow_from_template(
        %{
          name: attrs[:name] || "Template Flow #{System.unique_integer([:positive])}",
          organization_id: org.id,
          project_id: project.id,
          user_id: user.id
        },
        template_id
      )

    flow
  end

  @doc """
  Creates a flow and activates it, so that its webhook answers and its schedules run. Takes a
  template id, or the options of `flow_fixture/1` for a flow with only a start and an end.
  """
  @spec active_flow_fixture(String.t() | map()) :: Blackboex.Flows.Flow.t()
  def active_flow_fixture(%{} = attrs) do
    {:ok, flow} =
      attrs |> flow_fixture() |> set_definition!(linear_definition()) |> Flows.activate_flow()

    flow
  end

  def active_flow_fixture(template_id) do
    {:ok, flow} = Flows.activate_flow(flow_from_template_fixture(%{template_id: template_id}))
    flow
  end

  @doc """
  A definition with the nodes in a line: a start node, the given `{type, data}` ones and an end
  node. Their ids are `n1`, `n2`… `:start` and `:end` are the data of the first and last nodes.
  """
  @spec linear_definition([{String.t(), map()}], start: map(), end: map()) :: map()
  def linear_definition(steps \\ [], opts \\ []) do
    steps = [{"start", opts[:start] || %{}}] ++ steps ++ [{"end", opts[:end] || %{}}]

    nodes =
      for {{type, data}, index} <- Enum.with_index(steps),
          do: Builder.node("n#{index + 1}", type, {index * 200, 0}, data)

    %{"version" => "1.0", "nodes" => nodes, "edges" => Builder.linear_edges(length(nodes))}
  end

  @doc "Schedules a flow. Options: `:flow`, `:cron` (every day), `:timezone`, `:input`, `:enabled`."
  @spec flow_schedule_fixture(map()) :: Blackboex.FlowSchedules.FlowSchedule.t()
  def flow_schedule_fixture(attrs \\ %{}) do
    {flow, attrs} = Map.pop_lazy(attrs, :flow, &flow_fixture/0)
    {:ok, schedule} = FlowSchedules.create(flow, Map.merge(%{cron: "@daily"}, attrs))
    schedule
  end

  @doc "Saves a definition in a flow and returns the flow."
  @spec set_definition!(Blackboex.Flows.Flow.t(), map()) :: Blackboex.Flows.Flow.t()
  def set_definition!(flow, definition) do
    {:ok, flow} = Flows.update_definition(flow, definition)
    flow
  end

  @doc """
  Named setup: creates a flow for existing user + org in context.

  Requires `:user` and `:org` in context.

  Usage: `setup [:register_and_log_in_user, :create_org, :create_flow]`
  """
  @spec create_flow(map()) :: map()
  def create_flow(%{user: user, org: org}) do
    flow = flow_fixture(%{user: user, org: org})
    %{flow: flow}
  end

  @doc """
  Named setup: creates an active flow, "Nightly report", for existing user + org in context.

  Usage: `setup [:register_and_log_in_user, :create_org, :create_active_flow]`
  """
  @spec create_active_flow(map()) :: map()
  def create_active_flow(%{user: user, org: org}),
    do: %{flow: active_flow_fixture(%{user: user, org: org, name: "Nightly report"})}

  @doc """
  Named setup: creates org + flow for existing user in context.

  Requires `:user` in context (e.g. from `register_and_log_in_user`).

  Usage: `setup [:register_and_log_in_user, :create_org_and_flow]`
  """
  @spec create_org_and_flow(map()) :: map()
  def create_org_and_flow(%{user: user}) do
    org = Blackboex.OrganizationsFixtures.org_fixture(%{user: user})
    flow = flow_fixture(%{user: user, org: org})
    %{org: org, flow: flow}
  end
end
