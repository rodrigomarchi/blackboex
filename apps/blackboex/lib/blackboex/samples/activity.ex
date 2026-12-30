defmodule Blackboex.Samples.Activity do
  @moduledoc """
  What already happened in the project of samples, so that no screen of it is empty: rows in the
  tables, some files and documents, an answer of a form that waits for a decision, a run that failed, the flow
  that warns about it, a schedule, and limits of AI spending.

  A run or a row is added only once, together with its sample. The schedule is paused: nothing
  here calls the outside by itself.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Files
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.FlowSchedules
  alias Blackboex.Interfaces
  alias Blackboex.Knowledge
  alias Blackboex.Projects
  alias Blackboex.Tables

  @failed_input %{"name" => "Ana", "strict_mode" => true}
  @check_input %{"url" => "https://example.com", "method" => "GET"}

  # The rows of the table of each form. A `{:file, name}` is one of `priv/samples/files`
  @rows %{
    "contact" => [
      %{
        "name" => "Marta Lopez",
        "email" => "marta@example.com",
        "message" => "Do you deliver on Saturdays?"
      },
      %{
        "name" => "Tom Baker",
        "email" => "tom@example.com",
        "message" => "I need an invoice with the name of my company."
      }
    ],
    "event" => [
      %{
        "name" => "Lena Fischer",
        "email" => "lena@example.com",
        "people" => 2,
        "ticket" => "VIP"
      },
      %{
        "name" => "Sam Okafor",
        "email" => "sam@example.com",
        "people" => 1,
        "ticket" => "Student",
        "notes" => "Vegetarian"
      }
    ],
    "feedback" => [
      %{"rating" => "Great", "comments" => "Fast and friendly."},
      %{
        "rating" => "Not good",
        "comments" => "I waited 20 minutes.",
        "email" => "kim@example.com"
      }
    ],
    "expense" => [
      %{
        "description" => "Taxi from the airport",
        "amount" => 38.5,
        "day" => "2026-12-04",
        "receipt" => {:file, "taxi-receipt.png"}
      }
    ],
    "request" => [
      %{
        "title" => "Access to the reports",
        "kind" => "Access",
        "reason" => "I close the month from now on.",
        "status" => "Approved"
      }
    ],
    "requests" => [
      %{
        "name" => "Noah Silva",
        "email" => "noah@example.com",
        "request" => "A quote for 40 chairs.",
        "urgent" => true
      }
    ]
  }

  @answer %{
    "title" => "Two monitors",
    "kind" => "Purchase",
    "amount" => "480",
    "reason" => "The new people of the support team start on Monday."
  }

  @folder Path.expand("../../../priv/samples/files", __DIR__)
  @files (for name <- ["taxi-receipt.png", "invoice.pdf", "warranty.pdf"], into: %{} do
            file = Path.join(@folder, name)
            @external_resource file
            {name, File.read!(file)}
          end)

  @doc "`records` has the flows, forms and chats of the samples. `new` are the ones just created."
  @spec start!(User.t() | nil, map(), [{atom(), String.t()}]) :: :ok
  def start!(user, records, new) do
    connect_error_flow!(records)
    add_schedule!(records[{:flow, "api_status_checker"}])

    # In the order of the list, so the flow that warns exists before the run that fails
    Enum.each(new, &first_time!(&1, records, user))
  end

  defp connect_error_flow!(records) do
    flow = Flows.get_flow(org_id(records), records[{:flow, "advanced_features"}].id)

    if flow.error_flow_id == nil,
      do: {:ok, _flow} = Flows.set_error_flow(flow, records[{:flow, "failure_alert"}].id)
  end

  defp org_id(records), do: records[{:flow, "failure_alert"}].organization_id

  defp add_schedule!(flow) do
    if FlowSchedules.list_for_flow(flow.id) == [] do
      attrs = %{cron: "*/15 * * * *", timezone: "UTC", input: @check_input, enabled: false}
      {:ok, _schedule} = FlowSchedules.create(flow, attrs)
    end
  end

  defp first_time!({:flow, "advanced_features"} = key, records, _user) do
    flow = Flows.get_flow(org_id(records), records[key].id)
    {:ok, _execution} = FlowExecutor.execute_async(flow, @failed_input)
  end

  # So that the page of the spending has limits to try, before anybody spends something
  defp first_time!({:flow, "support_assistant"} = key, records, _user) do
    flow = Flows.get_flow(org_id(records), records[key].id)
    {:ok, _flow} = Flows.set_ai_limit(flow, "5")
    project = Projects.get_project(flow.organization_id, flow.project_id)
    {:ok, _project} = Projects.update_project(project, %{ai_limit_micros: "20"})
  end

  # The first event, so that its table has what a second one finds
  defp first_time!({:flow, "webhook_idempotent"} = key, records, _user) do
    flow = Flows.get_flow(org_id(records), records[key].id)
    event = %{"event_id" => "evt_001", "event_type" => "order.created"}
    {:ok, _execution} = FlowExecutor.execute_async(flow, event)
  end

  # A person downloads it to try the flow, so it stays without being used
  defp first_time!({:flow, "invoice_reader"} = key, records, _user),
    do: add_file!(records[key].project_id, "invoice.pdf", true)

  # The texts come with the chat, and the file shows that a PDF is also a document
  defp first_time!({:chat, "documents"} = key, records, _user) do
    [{collection, _count}] = Interfaces.collections(records[key])
    file = add_file!(collection.project_id, "warranty.pdf", false)
    {:ok, _document} = Knowledge.add_file(collection, file)
  end

  defp first_time!({:form, "request"} = key, records, user) do
    add_rows!(key, records)

    # Only the project opens this form, so it can be open from the start
    {:ok, form} = Interfaces.publish(records[key])
    {:ok, _execution} = Interfaces.submit(form, @answer, user)
  end

  defp first_time!({kind, _id} = key, records, _user) when kind in [:form, :chat],
    do: add_rows!(key, records)

  defp first_time!(_key, _records, _user), do: :ok

  defp add_rows!({_kind, id} = key, records) do
    with rows when rows != nil <- @rows[id],
         [{table, _count}] <- Interfaces.tables(records[key]) do
      rows = for row <- rows, do: Map.new(row, &with_file!(&1, table.project_id))
      {:ok, _count} = Tables.insert_rows(table, rows)
    end
  end

  defp with_file!({column, {:file, name}}, project_id),
    do: {column, Files.reference(add_file!(project_id, name, false))}

  defp with_file!(value, _project_id), do: value

  defp add_file!(project_id, name, kept?) do
    upload = %Files.Upload{name: name, content: @files[name]}
    {:ok, file} = Files.store(project_id, upload, %{source: "person", kept: kept?})
    file
  end
end
