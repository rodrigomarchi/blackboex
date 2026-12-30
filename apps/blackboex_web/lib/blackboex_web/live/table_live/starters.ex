defmodule BlackboexWeb.TableLive.Starters do
  @moduledoc "Tables that most projects need, to start from."

  @starters [
    %{
      id: "customers",
      name: "Customers",
      icon: "hero-user-group",
      color: "accent-sky",
      description: "Who they are, and the plan of each one",
      columns: [
        %{"name" => "name", "type" => "text", "required" => true},
        %{"name" => "email", "type" => "text", "unique" => true},
        %{"name" => "plan", "type" => "choice", "options" => ["Free", "Pro", "Enterprise"]},
        %{"name" => "customer_since", "type" => "date"}
      ]
    },
    %{
      id: "orders",
      name: "Orders",
      icon: "hero-shopping-bag",
      color: "accent-amber",
      description: "What was sold, for how much, and where it is",
      columns: [
        %{"name" => "number", "type" => "text", "required" => true, "unique" => true},
        %{"name" => "customer", "type" => "text"},
        %{"name" => "total", "type" => "number"},
        %{
          "name" => "status",
          "type" => "choice",
          "options" => ["New", "Paid", "Sent", "Canceled"]
        },
        %{"name" => "items", "type" => "json"}
      ]
    },
    %{
      id: "tasks",
      name: "Tasks",
      icon: "hero-clipboard-document-check",
      color: "accent-emerald",
      description: "What to do, who does it, and until when",
      columns: [
        %{"name" => "title", "type" => "text", "required" => true},
        %{"name" => "owner", "type" => "text"},
        %{"name" => "due", "type" => "date"},
        %{"name" => "done", "type" => "boolean"}
      ]
    },
    %{
      id: "feedback",
      name: "Feedback",
      icon: "hero-chat-bubble-left-right",
      color: "accent-rose",
      description: "What people say, with a score",
      columns: [
        %{"name" => "message", "type" => "long_text", "required" => true},
        %{"name" => "score", "type" => "number"},
        %{"name" => "email", "type" => "text"},
        %{"name" => "received_at", "type" => "datetime"}
      ]
    }
  ]

  @spec all() :: [map()]
  def all, do: @starters

  @spec get(String.t() | nil) :: map() | nil
  def get(id), do: Enum.find(@starters, &(&1.id == id))
end
