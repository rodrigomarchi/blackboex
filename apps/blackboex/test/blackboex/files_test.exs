defmodule Blackboex.FilesTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Files
  alias Blackboex.Files.Chunk
  alias Blackboex.Files.Upload

  setup do
    {user, org} = user_and_org_fixture()
    %{user: user, org: org, project: project_fixture(%{user: user, org: org})}
  end

  defp store(project, name, content),
    do: Files.store(project.id, %Upload{name: name, content: content}, %{source: "person"})

  defp arrive(project, pieces) do
    {:ok, content} = Files.receive_content(project.id, 1)
    Enum.reduce(pieces, content, &Files.add_content(&2, &1))
  end

  describe "store/3" do
    test "keeps the content, from memory or already in the database", ctx do
      {:ok, file} =
        Files.store(ctx.project.id, %Upload{name: "a.txt", content: "one"}, %{
          source: "person",
          created_by_id: ctx.user.id,
          kept: true
        })

      assert %{name: "a.txt", content_type: "text/plain", size: 3, kept: true} = file
      assert Files.read(file) == {:ok, "one"}

      {:ok, file} = store(ctx.project, "b.txt", arrive(ctx.project, ["%PDF-", "1.4"]))
      assert %{content_type: "application/pdf", size: 8} = file
      assert Files.read(file) == {:ok, "%PDF-1.4"}
    end

    test "keeps a large content in pieces, in their order", ctx do
      content = :crypto.strong_rand_bytes(2 * Files.piece_size() + 10)
      {:ok, file} = store(ctx.project, "a.bin", content)
      assert Files.read(file) == {:ok, content}
      size = Files.piece_size()
      assert [^size, ^size, 10] = file |> Files.stream() |> Enum.map(&byte_size/1)
    end

    test "a content belongs to one file, and to its project", ctx do
      content = arrive(ctx.project, ["one"])
      assert {:ok, file} = store(ctx.project, "a.txt", content)
      assert {:error, "is no longer here" <> _why} = store(ctx.project, "a.txt", content)

      # Who gives up later does not take it from the file
      Files.discard_content(content)
      assert Files.read(file) == {:ok, "one"}

      gone = arrive(ctx.project, ["two"])
      Files.discard_content(gone)
      assert {:error, "is no longer here" <> _why} = store(ctx.project, "a.txt", gone)
    end

    test "knows an image or a PDF by its content, and not by its name", ctx do
      assert {:ok, %{content_type: "image/png"}} = store(ctx.project, "photo.txt", png())
      assert {:ok, %{content_type: "application/pdf"}} = store(ctx.project, "x", pdf())

      assert {:ok, %{content_type: "application/octet-stream"}} =
               store(ctx.project, "photo.png", "<script>")
    end

    test "never uses the name as a path", ctx do
      assert {:ok, %{name: "passwd"}} = store(ctx.project, "../../etc/passwd", "x")
      assert {:ok, %{name: "b.txt"}} = store(ctx.project, "C:\\a\\b\u0000.\"txt", "x")
      assert {:ok, %{name: "file"}} = store(ctx.project, "..", "x")
      assert {:ok, %{name: long}} = store(ctx.project, String.duplicate("a", 300) <> ".pdf", "x")
      assert String.length(long) == 200 and String.ends_with?(long, ".pdf")
    end

    test "refuses an empty file and a large one", ctx do
      assert {:error, "is empty"} = store(ctx.project, "a.txt", "")
      large = :binary.copy("a", Files.max_size() + 1)
      assert {:error, "is larger than 1 MB"} = store(ctx.project, "a.txt", large)
    end

    test "refuses one more when the project has no space", ctx do
      arrive(ctx.project, ["x"])
      Repo.update_all(Chunk, set: [size: Files.max_space()])
      assert {:error, "does not fit" <> _why} = store(ctx.project, "a.txt", "x")
      assert {:error, :no_space} = Files.receive_content(ctx.project.id, 1)
      assert {:ok, _file} = store(project_fixture(Map.take(ctx, [:user, :org])), "a.txt", "x")
    end
  end

  describe "store_all/4" do
    test "saves the files and what has them, or nothing", ctx do
      uploads = %{"a" => [%Upload{name: "a.txt", content: arrive(ctx.project, ["one"])}]}
      attrs = %{source: "person"}

      assert {:error, :wrong} =
               Files.store_all(ctx.project.id, uploads, attrs, fn _stored -> {:error, :wrong} end)

      assert Files.list(ctx.project.id) == []

      bad = Map.put(uploads, "b", [%Upload{name: "b.txt", content: ""}])

      assert {:error, %{"b" => "is empty"}} =
               Files.store_all(ctx.project.id, bad, attrs, &{:ok, &1})

      # The content is still there for another try
      assert {:ok, %{"a" => [file]}} =
               Files.store_all(ctx.project.id, uploads, attrs, &{:ok, &1})

      assert Files.read(file) == {:ok, "one"}
    end
  end

  describe "references" do
    test "are found anywhere in the data", ctx do
      [a, b] = for name <- ~w(a.txt b.txt), do: file_fixture(%{project: ctx.project, name: name})
      [a, b] = Enum.map([a, b], &Files.reference/1)
      data = %{"doc" => a, "list" => [%{"x" => b}, a, "text"], "n" => 1}

      assert Files.references(data) |> Enum.map(& &1["name"]) |> Enum.sort() == ~w(a.txt b.txt)
      assert Files.references(%{"file_id" => "not an id"}) == []
    end

    test "are written again from the database, so nobody can lie about a file", ctx do
      file = file_fixture(%{project: ctx.project})
      lie = %{"file_id" => file.id, "name" => "x.png", "type" => "image/png", "size" => 1}

      assert Files.resolve(ctx.project.id, %{"doc" => [lie]}) ==
               %{"doc" => [Files.reference(file)]}
    end

    test "of another project are not files here", ctx do
      other = file_fixture()
      reference = Files.reference(other)
      assert Files.resolve(ctx.project.id, reference) == reference
      assert Files.missing(ctx.project.id, [reference]) == [reference]
      assert Files.get(ctx.project.id, other.id) == nil
      assert Files.get(ctx.project.id, "x") == nil
    end
  end

  describe "list/2 and counts/2" do
    test "filter by kind and by name", ctx do
      file_fixture(%{project: ctx.project, name: "photo.png", content: png()})
      file_fixture(%{project: ctx.project, name: "invoice.pdf", content: pdf()})
      file_fixture(%{project: ctx.project, name: "notes.txt"})
      file_fixture(%{project: ctx.project, name: "backup.zip", content: "PK"})
      file_fixture()

      assert Files.counts(ctx.project.id) ==
               %{"all" => 4, "image" => 1, "pdf" => 1, "document" => 1, "other" => 1}

      assert [%{name: "photo.png"}] = Files.list(ctx.project.id, kind: "image")
      assert [%{name: "backup.zip"}] = Files.list(ctx.project.id, kind: "other")
      assert [%{name: "invoice.pdf"}] = Files.list(ctx.project.id, search: "INVO")
      assert %{"all" => 1, "pdf" => 1} = Files.counts(ctx.project.id, "invo")
      assert length(Files.list(ctx.project.id)) == 4
      assert Files.used_space(ctx.project.id) == 2 + 10 + byte_size(png()) + byte_size(pdf())
    end
  end

  describe "share/2" do
    test "gives an address that expires, and that can stop at once", ctx do
      file = file_fixture(%{project: ctx.project})
      {file, address} = Files.share(file, 7)
      token = address |> String.split("/d/") |> List.last()

      assert Files.get_shared(token).id == file.id
      # Asking again gives more time to the same address, and never less
      assert {%{link_expires_at: later}, ^address} = Files.share(file, 1)
      assert later == file.link_expires_at

      file = Files.stop_sharing(file)
      assert Files.get_shared(token) == nil

      {file, address} = Files.share(file, 7)
      refute address =~ token

      file
      |> Ecto.Changeset.change(link_expires_at: DateTime.add(DateTime.utc_now(), -1))
      |> Repo.update!()

      assert Files.get_shared(address |> String.split("/d/") |> List.last()) == nil
    end
  end

  describe "clean/0" do
    test "deletes the old files that nothing uses, with their content", ctx do
      attrs = %{project: ctx.project}
      gone = attrs |> file_fixture() |> age_file(2)
      new = file_fixture(attrs)
      kept = attrs |> Map.put(:kept, true) |> file_fixture() |> age_file(2)
      {shared, _address} = attrs |> file_fixture() |> age_file(2) |> Files.share(1)
      used = attrs |> file_fixture() |> age_file(2)

      execution =
        flow_execution_fixture(%{flow: flow_fixture(Map.take(ctx, [:user, :org, :project]))})

      :ok = Files.use_in_execution(execution.id, %{"doc" => Files.reference(used)})

      Files.clean()
      refute Files.get(ctx.project.id, gone.id)
      assert {:error, _gone} = Files.read(gone)

      for file <- [new, kept, shared, used] do
        assert Files.get(ctx.project.id, file.id)
        assert {:ok, _content} = Files.read(file)
      end

      assert %{executions: [%{id: id}], rows: [], documents: []} = Files.uses(used)
      assert id == execution.id
      assert Files.use_counts([used, new]) == %{used.id => 1}

      # The file goes after the last execution that has it
      Repo.delete!(execution)
      Files.clean()
      refute Files.get(ctx.project.id, used.id)
    end

    test "deletes the contents that nobody saved in an hour", ctx do
      old = arrive(ctx.project, ["old"])
      hours_ago = DateTime.add(DateTime.utc_now(), -2, :hour)
      Repo.update_all(Chunk, set: [inserted_at: hours_ago])
      new = arrive(ctx.project, ["new"])

      Files.clean()
      assert {:error, _gone} = store(ctx.project, "old.txt", old)
      assert {:ok, _file} = store(ctx.project, "new.txt", new)
    end
  end

  test "delete/1 takes the content too, and can be repeated", ctx do
    file = file_fixture(%{project: ctx.project})
    assert :ok = Files.delete(file)
    assert :ok = Files.delete(file)
    assert Files.read(file) == {:error, "notes.txt was deleted"}
    assert Files.used_space(ctx.project.id) == 0
  end

  test "a project takes its files and their contents", ctx do
    file = file_fixture(%{project: ctx.project})
    arrive(ctx.project, ["nobody saved it"])
    Repo.delete!(ctx.project)
    refute Repo.reload(file)
    assert Files.used_space(ctx.project.id) == 0
  end

  test "size_text/1" do
    assert Enum.map([12, 1_500, 1_500_000, 25_000_000, 5_000_000_000], &Files.size_text/1) ==
             ["12 B", "2 KB", "1.5 MB", "25 MB", "5 GB"]
  end
end
