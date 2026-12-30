defmodule Blackboex.FlowExecutor.Nodes.KnowledgeTest do
  use Blackboex.DataCase, async: true

  @moduletag :integration

  alias Blackboex.FlowExecutor

  setup [:create_user_and_org, :create_project, :create_collection]

  setup %{user: user, org: org, project: project, collection: collection} do
    document_fixture(collection, %{name: "Refunds", text: "A refund takes ten days."})
    document_fixture(collection, %{name: "Delivery", text: "We deliver on Saturdays."})
    %{flow: flow_fixture(%{user: user, org: org, project: project})}
  end

  defp run(ctx, data, input) do
    data =
      Map.merge(%{"collection_id" => ctx.collection.id, "query" => "{{input.question}}"}, data)

    ctx.flow
    |> set_definition!(linear_definition([{"knowledge", data}]))
    |> FlowExecutor.execute_sync(input)
  end

  test "gives the pieces that answer the question, with their document", ctx do
    assert {:ok, %{output: [piece]}} = run(ctx, %{}, %{"question" => "How long is a refund?"})

    assert %{
             "document" => "Refunds",
             "text" => "A refund takes ten days.",
             "source" => "[doc:" <> _
           } =
             piece
  end

  test "gives an empty list when nothing matches, and no more than the limit", ctx do
    assert {:ok, %{output: []}} = run(ctx, %{}, %{"question" => "zebra"})
    question = %{"question" => "refund or deliver"}
    assert {:ok, %{output: [_, _]}} = run(ctx, %{}, question)
    assert {:ok, %{output: [_]}} = run(ctx, %{"limit" => 1}, question)
  end

  test "an empty question is an error", ctx do
    assert {:error, %{error: "there is nothing to search: the question is empty"}} =
             run(ctx, %{}, %{"question" => " "})
  end

  test "only searches the documents of its project", ctx do
    data = %{"collection_id" => collection_fixture().id}

    assert {:error, %{error: "the documents of this node do not exist in the project"}} =
             run(ctx, data, %{"question" => "refund"})
  end
end
