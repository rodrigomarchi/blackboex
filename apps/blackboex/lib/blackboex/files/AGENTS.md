# AGENTS.md — Files Context

The files of a project. Facade: `Blackboex.Files` (`files.ex`).

| Module | Role |
|--------|------|
| `StoredFile` | Table `files`: name, type, size, where it came from, who sent it, `kept`, and the address that somebody shared |
| `FileUse` | Table `file_uses`: an execution, a row, a document of a collection or a case of quality that has the file. It goes away together with them |
| `Upload` | What arrived and is not saved: a name, and its content in memory or already in the database |
| `ContentType` | What a file is, by its first bytes. The kinds: `image`, `pdf`, `document`, `other` |
| `Content` | The content that arrives and that is read, in pieces of 256 KB. A file has the id of its content |
| `Chunk` | Table `file_chunks`: one piece. Without `file_id`, nobody saved the file yet |
| `FileQueries` | Queries |

## Reference

Data never has the content. It has a map that any JSON can carry:

```elixir
%{"file_id" => _, "name" => "invoice.pdf", "type" => "application/pdf", "size" => 1024}
```

The id is what counts. `resolve/2` writes the rest again from the database, so nobody can lie about
a file, or use one of another project.

## Public API

| Function | Returns | Description |
|----------|---------|-------------|
| `store(project_id, upload, attrs)` | `{:ok, file} \| {:error, text}` | Saves. `attrs`: `:source` (`person`, `form`, `chat`, `webhook`, `flow`), `:created_by_id`, `:kept` |
| `new(project_id, upload, attrs)`, `save(file)` | `{:ok, file} \| {:error, text}` | The same in two steps, to check the whole form before it saves anything |
| `store_all(project_id, uploads, attrs, then)` | `{:ok, result} \| {:error, _}` | Several by the name of the field, and what has them, in one transaction |
| `receive_content(project_id, size)`, `add_content(content, data)`, `discard_content(content)`, `piece_size()` | `{:ok, content} \| {:error, :no_space}`, content, `:ok`, bytes | A content that arrives in pieces, before somebody saves its file |
| `reference(file)`, `references(data)` | `ref`, `[ref]` | Of one file, and every one inside some data |
| `resolve(project_id, data)`, `missing(project_id, data)` | data, `[ref]` | The references as the project has them, and the ones that it does not have |
| `use_in_execution(execution_id, data)`, `use_in_row(project_id, row)`, `use_in_document(document_id, file_id)`, `use_in_case(case)` | `:ok` | Who has the file. This is what keeps it |
| `uses(file)`, `use_counts(files)` | `%{executions: _, rows: _, documents: _, cases: _}`, `%{id => count}` | For the screen |
| `get(project_id, id)`, `get_for_user(user, id)`, `get_shared(token)` | `StoredFile.t() \| nil` | Never one that they cannot see |
| `with_author(file)`, `read(file)`, `stream(file)` | file, `{:ok, binary} \| {:error, text}`, pieces | `stream/1` never has all of it in memory |
| `list(project_id, opts)`, `counts(project_id, search)`, `pages(count)` | | `:kind`, `:search`, `:page` |
| `max_size()`, `max_space()`, `used_space(project_id)`, `size_text(bytes)` | bytes, text | `MAX_FILE_MB` and `MAX_PROJECT_FILES_MB` |
| `share(file, days)`, `open_link(file, days)`, `shared_url(file)`, `stop_sharing(file)` | `{file, url}`, `{file, url}`, url, file | One address for each file, that anyone can open until a date |
| `keep(file, kept?)`, `delete(file)`, `clean()` | file, `:ok` | |

## Rules

- A file stays while an execution, a row, a document of a collection or a case of quality has it, or while it is `kept`. `clean/0` runs each hour in
  `HistoryWorker` and deletes the others after a day, and the contents that nobody saved in an hour.
- Nothing goes to the disk. The database deletes the content together with its file, and the files
  together with their project.
- A content has one file. Who saves it a second time gets an error that says to choose it again.
- `used_space/1` also counts what arrived and has no file yet.
- The type comes from the first bytes, never from who sent it.
- The address that is shared is a random token in the database, not a signature, so it can stop.
- Who may change one is checked in the web layer (`:file_create`, `:file_update`, `:file_delete`).

## Who uses it

- Start step: type `file`, and an `array` with items of the type `file` (`SchemaValidator`).
- Texts of a flow: `{{input.photo.link}}` opens the file for 7 days (`Template`, with `open_link/2`, which is not in the activity).
- `ai` reads files, `http_request` sends and receives them, `table` keeps them.
- Forms, chats (`Interfaces.Entry`), webhooks (`Flows.WebhookForm`) and runs by hand save them.

**Test fixtures:** `file_fixture/1`, `png/0`, `pdf/0`, `age_file/2` (`FilesFixtures`).
