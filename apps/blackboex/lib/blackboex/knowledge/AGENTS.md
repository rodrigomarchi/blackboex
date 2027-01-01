# AGENTS.md — Knowledge Context

Documents that flows, and the AI inside them, search for an answer. Facade: `Blackboex.Knowledge`
(`knowledge.ex`).

| Module | Role |
|--------|------|
| `Collection` | Table `knowledge_collections`: name, what it is about, `language`, and the `integration_id` and `model` of the search by meaning |
| `Document` | Table `knowledge_documents`: a file, a page of the project or a `text`. `status` (`waiting`, `ready`, `failed`), and `error` for people |
| `Piece` | Table `knowledge_pieces`: a part of a document, its `words` (`tsvector`), its `vector` and its `bits` |
| `Documents` | Adds, changes and deletes documents |
| `Reader` | The text of a file, in a process with a limit of memory and of time. `Pdf`, `Docx` and `Xml` (HTML) are ours |
| `Reader.Inflate`, `Reader.Zip` | Compressed data, opened a part at a time so that the limit stops it |
| `Splitter` | Text → pieces of at most 1,200 letters. Never two sections in one piece |
| `Indexer` | Reads a document: first the pieces and their words, then their meaning, 64 at a time |
| `Search` | By words and by meaning, joined by the place in each list |
| `Meaning` | What a provider gives for a text, as 32 bit numbers and as one bit for each |
| `Sources` | The marks of an answer (`[doc:1f3a9c04]`) → numbers and names of documents |
| `Prompt` | The collections, for the AI that builds flows |
| `Events` | Tells the screens that a document changed |
| `KnowledgeQueries` | Queries |

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `list(project_id)`, `get(project_id, id)`, `get_by_slug(project_id, slug)` | `[collection]`, `collection \| nil` | Never one of another project |
| `newest_documents(collections, count)` | `%{id => [document]}` | The ones that changed last, with their files |
| `counts(project_id)` | `%{id => %{"ready" => 3}}` | Documents by status |
| `change(collection, attrs)`, `create(project, attrs)`, `update(collection, attrs)`, `delete(collection)` | changeset, `{:ok, _} \| {:error, changeset}` | |
| `languages()`, `by_meaning?(collection)`, `describe(collections)` | `[text]`, `boolean`, text | |
| `list_documents(collection_id)`, `get_document(collection, id)`, `list_pieces(document, limit)`, `kind(document)` | | With their file and page |
| `read(type, data)` | `{:ok, [{page, text}]} \| {:error, text}` | The text of a file, without saving anything |
| `reads?(type)` | `boolean` | Whether there is a text in a file of this type |
| `add_file(collection, file)`, `add_page(collection, page)` | `{:ok, document} \| {:error, text}` | The same one again is read again |
| `add_text(collection, name, text)`, `update_text(document, name, text)` | `{:ok, document} \| {:error, %{field => text}}` | |
| `delete_document(document)`, `read_again(document)`, `page_changed(page)` | `:ok` | |
| `subscribe(collection_id)` | `:ok` | Receives `:documents_changed` |
| `index(document_id)`, `fail(id, reason)`, `delay(id, reason)`, `index_forgotten()` | `:ok \| {:error, text}` | For `Workers.KnowledgeWorker` |
| `search(collection, question, limit)` | `[%{piece: _, by: [:words, :meaning]}]` | The best ones first |
| `hit_map(hit)`, `hits(data)` | map, `[map]` | A hit as a flow and a model see it, and every one inside some data |
| `cite(answer, hits)`, `without_sources(answer)`, `without_unfinished_sources(answer)`, `sources?(answer)` | `{text, [source]}`, text, text, `boolean` | For chats |

## Rules

- **The words always work.** The meaning needs an integration and a model. When the provider fails, the
  search logs it and uses only the words.
- Only pieces with the meaning of the same model can be compared, so another integration or model
  clears all of them and reads every document again. Another language only writes the words again.
- The search by meaning compares the bits in the database (`bit_count(a # b)`), and the numbers of the
  best 200 here. It needs no extension of PostgreSQL.
- A document that did not change is not divided again (`content_hash`), so nothing is paid twice.
- A page that changes is read again 20 seconds after the last change.
- `error` is for people. What the provider said goes only to the log.
- A mark that no search gave goes away from the answer, in any form: the model cannot invent a source.
- The AI step speaks of sources to the model only when its tools or its input can have documents.
- Nothing here belongs to a person, so a collection stays when who created it leaves.
- Who may change one is checked in the web layer (`:knowledge_create`, `:knowledge_update`,
  `:knowledge_delete`).

## Who uses it

- The step `knowledge` of a flow, and the tool `knowledge` of the step `ai`.
- Chats: `Interfaces.Conversations` gives the `sources` of each answer.
- `Pages.update_page/2` calls `page_changed/1`. `Files.FileUse` keeps the files of the documents.

**Test fixtures:** `collection_fixture/1`, `document_fixture/2`, `create_collection/1`
(`KnowledgeFixtures`).
