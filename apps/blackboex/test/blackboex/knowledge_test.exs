defmodule Blackboex.KnowledgeTest do
  use Blackboex.DataCase, async: true
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :unit

  import Mox

  alias Blackboex.Files
  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Document
  alias Blackboex.Knowledge.Piece
  alias Blackboex.LLM
  alias Blackboex.LLM.ClientMock
  alias Blackboex.LLM.Usage
  alias Blackboex.Pages
  alias Blackboex.Workers.KnowledgeWorker

  setup do
    {user, org} = user_and_org_fixture()
    %{user: user, org: org, project: project_fixture(%{user: user, org: org})}
  end

  defp texts(collection, question, limit \\ 5),
    do: collection |> Knowledge.search(question, limit) |> Enum.map(& &1.piece.text)

  # A provider that knows two ideas: money and time
  defp know_ideas(_context) do
    stub(ClientMock, :embed, fn texts, options ->
      assert %{id: "text-embedding-3-small"} = options[:model]
      assert options[:api_key] == "sk-test"
      # How the integration writes has nothing to do with this
      refute options[:temperature]
      {:ok, %{vectors: Enum.map(texts, &ideas/1), usage: %{input_tokens: 7}}}
    end)

    :ok
  end

  defp ideas(text) do
    [
      if(text =~ ~r/refund|price|cash/i, do: 1.0, else: -0.2),
      if(text =~ ~r/day|clock|when/i, do: 1.0, else: -0.2),
      0.1
    ]
  end

  defp smart_collection(project) do
    integration =
      llm_integration_fixture(%{
        project: project,
        provider: "openai",
        model: "gpt-5.2",
        credentials: %{"api_key" => "sk-test"},
        options: %{"temperature" => "0.2"}
      })

    collection_fixture(%{
      project: project,
      integration_id: integration.id,
      model: "text-embedding-3-small"
    })
  end

  describe "collections" do
    test "belong to a project, with a name of their own", ctx do
      collection = collection_fixture(%{project: ctx.project, name: "Help center"})
      assert collection.slug == "help-center"
      assert Knowledge.get(ctx.project.id, collection.id).id == collection.id
      assert Knowledge.get(project_fixture().id, collection.id) == nil
      assert Knowledge.get(ctx.project.id, "x") == nil

      assert {:error, changeset} =
               Knowledge.create(ctx.project, %{name: "Help center"})

      assert %{name: ["is already the name of another collection"]} = errors_on(changeset)
    end

    test "need a model to search by meaning, and a known language", ctx do
      integration = llm_integration_fixture(%{project: ctx.project})
      attrs = %{name: "A", integration_id: integration.id, language: "klingon"}
      assert {:error, changeset} = Knowledge.create(ctx.project, attrs)
      assert %{model: ["can't be blank"], language: ["is invalid"]} = errors_on(changeset)
    end

    test "count their documents by status", ctx do
      collection = collection_fixture(%{project: ctx.project})
      document_fixture(collection)
      {:ok, _waiting} = Knowledge.add_text(collection, "Other", "Text")

      assert Knowledge.counts(ctx.project.id) == %{
               collection.id => %{"ready" => 1, "waiting" => 1}
             }
    end
  end

  describe "documents" do
    setup :create_collection

    test "a file is read, and stays while the document is there", ctx do
      file = file_fixture(%{project: ctx.project, name: "a.md", content: "# Terms\n\nPay now."})
      {:ok, document} = Knowledge.add_file(ctx.collection, file)
      assert_enqueued(worker: KnowledgeWorker, args: %{document_id: document.id})
      assert :ok = perform_job(KnowledgeWorker, %{document_id: document.id})

      document = Knowledge.get_document(ctx.collection, document.id)
      assert %{status: "ready", pieces_count: 1} = document
      assert Knowledge.kind(document) == "file"
      assert [%{heading: "Terms", text: "Pay now."}] = Knowledge.list_pieces(document, 5)

      # The same file is the same document
      assert {:ok, %{id: id}} = Knowledge.add_file(ctx.collection, file)
      assert id == document.id

      age_file(file, 2)
      Files.clean()
      assert Files.get(ctx.project.id, file.id)
      assert %{documents: [%{id: ^id, collection: %{id: collection_id}}]} = Files.uses(file)
      assert collection_id == ctx.collection.id

      :ok = Knowledge.delete_document(document)
      Files.clean()
      refute Files.get(ctx.project.id, file.id)
    end

    test "a file without a text says why", ctx do
      image = file_fixture(%{project: ctx.project, name: "a.png", content: png()})
      assert {:error, "cannot be read" <> _why} = Knowledge.add_file(ctx.collection, image)

      empty = file_fixture(%{project: ctx.project, name: "a.txt", content: "  "})
      {:ok, document} = Knowledge.add_file(ctx.collection, empty)
      assert :ok = Knowledge.index(document.id)

      assert %{status: "failed", error: "There is no text in it" <> _} =
               Knowledge.get_document(ctx.collection, document.id)
    end

    test "a page changes its document", ctx do
      attrs = %{project: ctx.project, org: ctx.org, user: ctx.user}
      page = page_fixture(Map.merge(attrs, %{title: "Hours", content: "Open until six."}))
      {:ok, document} = Knowledge.add_page(ctx.collection, page)
      :ok = Knowledge.index(document.id)
      assert ["Open until six."] = texts(ctx.collection, "open")

      Knowledge.subscribe(ctx.collection.id)
      {:ok, page} = Pages.update_page(page, %{content: "Open until nine.", title: "Opening"})
      assert_received :documents_changed

      assert %{status: "waiting", name: "Opening"} =
               Knowledge.get_document(ctx.collection, document.id)

      :ok = Knowledge.index(document.id)
      assert ["Open until nine."] = texts(ctx.collection, "open")

      # The place of a page is not its text
      {:ok, page} = Pages.update_page(page, %{position: 3})
      assert %{status: "ready"} = Knowledge.get_document(ctx.collection, document.id)

      {:ok, _page} = Pages.delete_page(page)
      assert Knowledge.list_documents(ctx.collection.id) == []
    end

    test "a text can change, and needs a name", ctx do
      document = document_fixture(ctx.collection)
      assert Knowledge.kind(document) == "text"
      {:ok, document} = Knowledge.update_text(document, "Refunds", "Only 10 days.")
      assert document.status == "waiting"
      :ok = Knowledge.index(document.id)
      assert ["Only 10 days."] = texts(ctx.collection, "refunds")

      assert Knowledge.add_text(ctx.collection, " ", "") ==
               {:error, %{"name" => "can't be blank", "text" => "can't be blank"}}
    end

    test "that a deploy interrupted are read later", ctx do
      {:ok, old} = Knowledge.add_text(ctx.collection, "Old", "Text")
      {:ok, _new} = Knowledge.add_text(ctx.collection, "New", "Text")
      Repo.delete_all(Oban.Job)
      hour_ago = DateTime.add(DateTime.utc_now(), -1, :hour)
      old |> Ecto.Changeset.change(updated_at: hour_ago) |> Repo.update!()

      assert :ok = perform_job(KnowledgeWorker, %{})
      assert [%{args: %{"document_id" => id}}] = all_enqueued(worker: KnowledgeWorker)
      assert id == old.id
    end

    test "that somebody deleted are not an error" do
      assert :ok = perform_job(KnowledgeWorker, %{document_id: Ecto.UUID.generate()})
    end
  end

  describe "search/3 by words" do
    setup :create_collection

    test "finds other forms of a word, without accents, and the best one first", ctx do
      document_fixture(ctx.collection, %{name: "Shipping", text: "Orders leave in one day."})

      document_fixture(ctx.collection, %{name: "Caf\u00E9", text: "The caf\u00E9 opens at eight."})

      document_fixture(ctx.collection, %{
        name: "Refund policy",
        text: "Refunds are possible for 30 days. A refund of an order goes to the card."
      })

      assert ["Refunds are" <> _, "Orders leave" <> _] =
               texts(ctx.collection, "refunding orders?")

      assert ["The caf" <> _] = texts(ctx.collection, "when does the cafe open")
      assert texts(ctx.collection, "xylophone") == []
      assert texts(ctx.collection, " ' | & ! :* ") == []
      assert [_one] = texts(ctx.collection, "refunding orders", 1)
      assert [%{by: [:words]} | _] = Knowledge.search(ctx.collection, "refund", 5)
    end

    test "never finds what is in another collection", ctx do
      ctx.collection |> document_fixture()
      other = collection_fixture(%{project: ctx.project})
      assert texts(other, "refund") == []
    end

    test "another language reads the words again", ctx do
      document_fixture(ctx.collection, %{name: "Menu", text: "Estamos comiendo pan."})
      assert texts(ctx.collection, "comer") == []
      {:ok, collection} = Knowledge.update(ctx.collection, %{language: "spanish"})
      assert ["Estamos" <> _] = texts(collection, "comer")

      # Without a dictionary, the start of a word is enough
      {:ok, collection} = Knowledge.update(collection, %{language: "simple"})
      assert ["Estamos" <> _] = texts(collection, "comi")
    end

    test "a result says where it comes from", ctx do
      document = document_fixture(ctx.collection, %{name: "Terms", text: "# Refunds\n\n30 days."})
      [hit] = Knowledge.search(ctx.collection, "refunds", 5)
      <<mark::binary-size(8), _rest::binary>> = hit.piece.id

      assert Knowledge.hit_map(hit) == %{
               "text" => "30 days.",
               "section" => "Refunds",
               "document" => "Terms",
               "document_id" => document.id,
               "source" => "[doc:#{mark}]"
             }
    end
  end

  describe "search/3 by meaning" do
    setup [:know_ideas]

    test "finds the same idea in other words, together with the words", ctx do
      collection = smart_collection(ctx.project)
      document_fixture(collection, %{name: "Refunds", text: "Refunds within 30 days."})
      document_fixture(collection, %{name: "Hours", text: "The clock of the shop."})

      assert [%{by: [:meaning], piece: %{text: "Refunds" <> _}} | _] =
               Knowledge.search(collection, "cash when", 5)

      assert [%{by: [:words, :meaning]} | _] = Knowledge.search(collection, "refunds", 5)

      assert [%{input_tokens: 7, model: "openai:text-embedding-3-small"} | _] =
               Repo.all(
                 from u in Usage,
                   where: u.operation == "knowledge_index" and u.project_id == ^ctx.project.id
               )
    end

    test "the words still work when the provider does not", ctx do
      collection = smart_collection(ctx.project)
      document_fixture(collection)
      stub(ClientMock, :embed, fn _texts, _options -> {:error, :timeout} end)
      assert [%{by: [:words]}] = Knowledge.search(collection, "refund", 5)
    end

    test "a provider that fails is asked again, and then the document says why", ctx do
      collection = smart_collection(ctx.project)
      stub(ClientMock, :embed, fn _texts, _options -> {:error, %{status: 429}} end)
      {:ok, document} = Knowledge.add_text(collection, "Refunds", "30 days")
      args = %{document_id: document.id}

      assert {:error, _reason} = perform_job(KnowledgeWorker, args, attempt: 1)
      document = Knowledge.get_document(collection, document.id)

      assert %{status: "waiting", error: "The AI provider is not available: too many" <> _} =
               document

      # The words are ready before the meaning
      assert [_hit] = Knowledge.search(collection, "refunds", 5)

      assert {:cancel, _reason} = perform_job(KnowledgeWorker, args, attempt: 5)
      assert %{status: "failed"} = Knowledge.get_document(collection, document.id)
    end

    test "nothing is asked twice, until the model changes", ctx do
      collection = smart_collection(ctx.project)
      document = document_fixture(collection)
      test = self()

      stub(ClientMock, :embed, fn texts, options ->
        send(test, {:asked, options[:model], length(texts)})
        {:ok, %{vectors: Enum.map(texts, fn _text -> [1, 0] end), usage: %{}}}
      end)

      :ok = Knowledge.index(document.id)
      refute_received {:asked, _model, _count}

      {:ok, collection} = Knowledge.update(collection, %{model: "text-embedding-3-large"})
      assert %{status: "waiting"} = Knowledge.get_document(collection, document.id)
      refute Repo.exists?(from p in Piece, where: not is_nil(p.vector))
      :ok = Knowledge.index(document.id)
      assert_received {:asked, %{id: "text-embedding-3-large"}, 1}
      assert Repo.exists?(from p in Piece, where: not is_nil(p.vector))
    end

    test "without its integration, the words stay", ctx do
      collection = smart_collection(ctx.project)
      document_fixture(collection)
      :ok = LLM.delete_integration(LLM.get_integration(ctx.project.id, collection.integration_id))
      collection = Knowledge.get(ctx.project.id, collection.id)
      refute Knowledge.by_meaning?(collection)
      assert [%{by: [:words]}] = Knowledge.search(collection, "refund", 5)
    end
  end

  test "a document is exactly one thing", ctx do
    collection = collection_fixture(%{project: ctx.project})

    assert_raise Ecto.ConstraintError, ~r/one_source/, fn ->
      Repo.insert!(%Document{collection_id: collection.id, name: "Nothing"})
    end
  end
end
