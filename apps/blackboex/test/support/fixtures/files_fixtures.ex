defmodule Blackboex.FilesFixtures do
  @moduledoc "Test helpers for the files of a project."

  alias Blackboex.Files
  alias Blackboex.Files.StoredFile
  alias Blackboex.Files.Upload
  alias Blackboex.ProjectsFixtures

  @png Base.decode64!(
         "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
       )

  @doc "The content of a small PNG image."
  @spec png() :: binary()
  def png, do: @png

  @doc "A small content that starts as a PDF does."
  @spec pdf() :: binary()
  def pdf, do: "%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF"

  @doc "Saves a file. Options: `:project`, `:name`, `:content`, `:source`, `:kept` and `:created_by_id`."
  @spec file_fixture(map()) :: StoredFile.t()
  def file_fixture(attrs \\ %{}) do
    {project, attrs} = Map.pop_lazy(attrs, :project, &ProjectsFixtures.project_fixture/0)
    {upload, attrs} = Map.split(attrs, [:name, :content])
    upload = struct!(%Upload{name: "notes.txt", content: "some notes"}, upload)
    {:ok, file} = Files.store(project.id, upload, Map.merge(%{source: "person"}, attrs))
    file
  end

  @doc "Makes a file look as if it arrived some days ago."
  @spec age_file(StoredFile.t(), pos_integer()) :: StoredFile.t()
  def age_file(file, days) do
    time = DateTime.add(DateTime.utc_now(), -days, :day)
    file |> Ecto.Changeset.change(inserted_at: time) |> Blackboex.Repo.update!()
  end
end
