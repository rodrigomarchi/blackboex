defmodule BlackboexWeb.UploadToProjectTest do
  use Blackboex.DataCase, async: true

  @moduletag :unit

  alias Blackboex.Files
  alias Blackboex.Files.Chunk
  alias BlackboexWeb.UploadToProject

  setup do
    project = project_fixture()
    writer = UploadToProject.writer(project.id)
    {_module, options} = writer.(:files, %{client_size: 6}, nil)
    %{project: project, options: options}
  end

  defp send_pieces(options) do
    {:ok, content} = UploadToProject.init(options)
    {:ok, content} = UploadToProject.write_chunk("one", content)
    {:ok, content} = UploadToProject.write_chunk("two", content)
    content
  end

  test "saves each piece in the project as it arrives", %{project: project, options: options} do
    content = send_pieces(options)
    assert Files.used_space(project.id) == 6
    {:ok, content} = UploadToProject.close(content, :done)
    %{content: content} = UploadToProject.meta(content)

    upload = %Files.Upload{name: "a.txt", content: content}
    {:ok, file} = Files.store(project.id, upload, %{source: "form"})
    assert Files.read(file) == {:ok, "onetwo"}
  end

  test "deletes the pieces when the person gives up, or leaves", %{options: options} do
    for reason <- [:cancel, {:error, :closed}] do
      {:ok, _content} = options |> send_pieces() |> UploadToProject.close(reason)
      refute Repo.exists?(Chunk)
    end
  end

  test "does not start when the project has no space", %{options: options} do
    assert {:error, :no_space} = UploadToProject.init(%{options | size: Files.max_space() + 1})
  end
end
