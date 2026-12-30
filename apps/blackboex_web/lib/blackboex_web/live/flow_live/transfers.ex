defmodule BlackboexWeb.FlowLive.Transfers do
  @moduledoc """
  What the screens that copy and import a flow share: the plan of what changes in a project, and
  to do it. The screen has `:plan`, `:done` (the flow, after it) and `:error`.
  """

  import Phoenix.Component, only: [assign: 2]

  alias Blackboex.Accounts.Scope
  alias Blackboex.Flows
  alias Blackboex.Organizations
  alias Blackboex.Policy
  alias Blackboex.Projects

  @type socket :: Phoenix.LiveView.Socket.t()

  @spec clear(socket()) :: socket()
  def clear(socket), do: assign(socket, plan: nil, done: nil, error: nil)

  @spec put_plan(socket(), Flows.Package.t(), Projects.Project.t()) :: socket()
  def put_plan(socket, package, project),
    do: assign(socket, plan: Flows.plan_transfer(package, project), done: nil, error: nil)

  @doc "Does what the plan on the screen says. When it is no longer true, shows the new one."
  @spec run(socket(), String.t()) :: socket()
  def run(%{assigns: %{plan: plan, current_scope: scope}} = socket, from) do
    case Flows.transfer(plan, scope.user.id, from) do
      {:ok, flow} ->
        socket |> put_plan(plan.package, plan.project) |> assign(done: flow)

      {:error, :changed} ->
        socket
        |> put_plan(plan.package, plan.project)
        |> assign(error: "#{plan.project.name} changed meanwhile. Look at the list again.")

      {:error, message} ->
        assign(socket, error: "Nothing was changed. #{message}")
    end
  end

  @spec nothing_to_do?(Flows.Transfer.t()) :: boolean()
  def nothing_to_do?(plan), do: Enum.all?(plan.items, &(&1.action == :same))

  @spec blocked?(Flows.Transfer.t()) :: boolean()
  def blocked?(plan), do: Enum.any?(plan.items, &(&1.action == :conflict))

  @doc "The projects of the organization, other than this one, where the person can create flows."
  @spec destinations(Scope.t()) :: [Projects.Project.t()]
  def destinations(%Scope{organization: org, project: here, user: user} = scope) do
    for project <- Projects.list_user_projects(org.id, user.id),
        project.id != here.id,
        {:ok, _project} <- [destination(scope, project.id)],
        do: project
  end

  @doc "A project where the person can create flows now. The page can be open since before."
  @spec destination(Scope.t(), String.t()) ::
          {:ok, Projects.Project.t()} | {:error, :forbidden | :unauthorized}
  def destination(%Scope{organization: org, user: user} = scope, project_id) do
    scope = %{scope | membership: Organizations.get_user_membership(org, user)}

    with {:ok, there} <- Projects.enter(scope, project_id),
         :ok <- Policy.authorize_and_track(:flow_create, there, org),
         do: {:ok, there.project}
  end
end
