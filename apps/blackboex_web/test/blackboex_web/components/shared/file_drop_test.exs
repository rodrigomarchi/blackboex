defmodule BlackboexWeb.Components.Shared.FileDropTest do
  use BlackboexWeb.ConnCase, async: true

  import BlackboexWeb.Components.Shared.FileDrop

  alias Phoenix.LiveView.UploadConfig
  alias Phoenix.LiveView.UploadEntry

  @moduletag :unit

  defp entry(ref, name, attrs) do
    struct!(
      %UploadEntry{ref: ref, client_name: name, client_type: "text/plain", client_size: 1},
      Map.merge(%{valid?: true, upload_ref: "up"}, attrs)
    )
  end

  # LiveView keeps a file that a person took out until its process ends
  test "a file that the person took out is no longer there" do
    entries = [entry("0", "kept.txt", %{}), entry("1", "gone.txt", %{cancelled?: true})]
    upload = %UploadConfig{name: :files, ref: "up", entries: entries, max_entries: 2, errors: []}

    html = render_component(&chosen_files/1, upload: upload)
    assert html =~ "kept.txt"
    refute html =~ "gone.txt"

    only_gone = %{upload | entries: tl(entries)}
    refute render_component(&chosen_files/1, upload: only_gone) =~ "chosen-file"
  end
end
