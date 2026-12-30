defmodule Blackboex.Interfaces.Starters do
  @moduledoc """
  Forms that work from the first minute. Each one creates a table, a flow that writes the answers
  in it, and the form. The person changes the three as they want.
  """

  import Blackboex.Samples.FlowTemplates.Builder

  alias Blackboex.Accounts.User
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Tables

  # `{name, type of the form, required, options}`
  @starters [
    %{
      id: "contact",
      name: "Contact us",
      icon: "hero-envelope",
      color: "accent-sky",
      description: "A message from anyone, with a way to answer",
      table: "Messages",
      form: %{
        title: "Contact us",
        description: "Tell us what you need. We answer by email.",
        color: "blue",
        submit_label: "Send message"
      },
      fields: [
        {"name", "text", true, []},
        {"email", "email", true, []},
        {"message", "long_text", true, []}
      ]
    },
    %{
      id: "event",
      name: "Event sign-up",
      icon: "hero-ticket",
      color: "accent-violet",
      description: "Who comes, how many, and what they need",
      table: "Guests",
      form: %{
        title: "Save your place",
        description: "Fill this in and we save your place at the event.",
        color: "violet",
        submit_label: "Sign up",
        done_message: "Your place is saved. See you there!"
      },
      fields: [
        {"name", "text", true, []},
        {"email", "email", true, []},
        {"people", "number", true, []},
        {"ticket", "choice", true, ["Standard", "Student", "VIP"]},
        {"notes", "long_text", false, []}
      ]
    },
    %{
      id: "feedback",
      name: "Feedback",
      icon: "hero-star",
      color: "accent-amber",
      description: "How it was, and what to improve",
      table: "Feedback",
      form: %{
        title: "How was it?",
        description: "It takes one minute and helps us a lot.",
        color: "amber",
        submit_label: "Send feedback"
      },
      fields: [
        {"rating", "choice", true, ["Great", "Good", "Not good"]},
        {"comments", "long_text", false, []},
        {"email", "email", false, []}
      ]
    },
    %{
      id: "request",
      name: "Request with approval",
      icon: "hero-hand-raised",
      color: "accent-emerald",
      description: "The team asks, and a person approves",
      table: "Requests",
      approval: %{
        "title" => "{{input.kind}}: {{input.title}}",
        "message" => "{{input.reason}}"
      },
      form: %{
        title: "New request",
        description: "Ask for a purchase, time off or access. You need the approval of a person.",
        color: "emerald",
        access: "project",
        submit_label: "Send request",
        done_message: "Your request was sent. A person decides about it now."
      },
      fields: [
        {"title", "text", true, []},
        {"kind", "choice", true, ["Purchase", "Time off", "Access"]},
        {"amount", "number", false, []},
        {"reason", "long_text", true, []}
      ]
    }
  ]

  @spec all() :: [map()]
  def all, do: @starters

  @spec create(Project.t(), User.t(), String.t()) :: {:ok, Interface.t()} | {:error, term()}
  def create(%Project{} = project, %User{} = user, id) do
    case Enum.find(@starters, &(&1.id == id)) do
      nil -> {:error, :not_found}
      starter -> Repo.transact(fn -> create_all(starter, project, user) end)
    end
  end

  defp create_all(starter, project, user) do
    with {:ok, table} <- create_table(starter, project),
         {:ok, flow} <-
           Flows.create_flow(%{
             name: starter.name,
             description: starter.description,
             definition: flow_definition(starter, table),
             organization_id: project.organization_id,
             project_id: project.id,
             user_id: user.id
           }) do
      fields =
        for {name, type, _required, _options} <- starter.fields, do: %{name: name, type: type}

      Interfaces.create(flow, "form", Map.put(starter.form, :fields, fields))
    end
  end

  # ── Table ────────────────────────────────────────────────────

  defp create_table(starter, project) do
    columns =
      for {name, type, required, options} <- starter.fields do
        type = if type == "email", do: "text", else: type
        %{name: name, type: type, required: required, options: options}
      end

    status = %{name: "status", type: "choice", options: ["Waiting", "Approved", "Rejected"]}
    columns = if starter[:approval], do: columns ++ [status], else: columns
    Tables.create(project, %{name: free_name(starter.table, project), columns: columns})
  end

  defp free_name(name, project) do
    taken = for table <- Tables.list(project.id), do: table.name

    [name]
    |> Stream.concat(Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{name} #{&1}"))
    |> Enum.find(&(&1 not in taken))
  end

  # ── Flow ─────────────────────────────────────────────────────

  defp flow_definition(%{approval: approval} = starter, table) do
    nodes = [
      start(starter),
      insert(starter, table, %{"status" => "Waiting"}),
      node("n3", "approval", {530, 200}, Map.put(approval, "name", "Decide")),
      set_status("n4", "Approved", table, {770, 110}),
      set_status("n5", "Rejected", table, {770, 300}),
      node("n6", "end", {1010, 110}, %{"name" => "Approved"}),
      node("n7", "end", {1010, 300}, %{"name" => "Rejected"})
    ]

    connections = [
      {"n1", "n2"},
      {"n2", "n3"},
      {"n3", "n4"},
      {"n3", 1, "n5"},
      {"n4", "n6"},
      {"n5", "n7"}
    ]

    definition(nodes, edges(connections))
  end

  defp flow_definition(starter, table) do
    nodes = [
      start(starter),
      insert(starter, table, %{}),
      node("n3", "end", {530, 200}, %{"name" => "End"})
    ]

    definition(nodes, linear_edges(3))
  end

  defp start(starter) do
    fields =
      for {name, type, required, options} <- starter.fields do
        case type do
          "number" -> field(name, "float", required, %{"min" => 0})
          "choice" -> field(name, "string", required, %{"enum" => options})
          _text -> field(name, "string", required)
        end
      end

    node("n1", "start", {50, 200}, %{"name" => "Form", "payload_schema" => fields})
  end

  defp insert(starter, table, values) do
    values =
      for {name, _type, _required, _options} <- starter.fields,
          into: values,
          do: {name, "{{input.#{name}}}"}

    node("n2", "table", {290, 200}, %{
      "name" => "Save in #{table.name}",
      "table_id" => table.id,
      "operation" => "insert",
      "values" => values,
      "state_key" => "saved"
    })
  end

  defp set_status(id, status, table, position) do
    node(id, "table", position, %{
      "name" => "Mark as #{status}",
      "table_id" => table.id,
      "operation" => "update",
      "filters" => [%{"column" => "id", "operator" => "eq", "value" => "{{state.saved.id}}"}],
      "values" => %{"status" => status}
    })
  end
end
