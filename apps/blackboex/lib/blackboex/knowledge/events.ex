defmodule Blackboex.Knowledge.Events do
  @moduledoc "Tells the screens that a document changed, because something else reads the documents."

  alias Blackboex.Knowledge.Document

  @spec subscribe(Ecto.UUID.t()) :: :ok | {:error, term()}
  def subscribe(collection_id),
    do: Phoenix.PubSub.subscribe(Blackboex.PubSub, topic(collection_id))

  @doc "The subscribers receive `:documents_changed`."
  @spec changed(Document.t()) :: :ok
  def changed(%Document{collection_id: id}),
    do: Phoenix.PubSub.broadcast(Blackboex.PubSub, topic(id), :documents_changed)

  defp topic(collection_id), do: "knowledge:#{collection_id}"
end
