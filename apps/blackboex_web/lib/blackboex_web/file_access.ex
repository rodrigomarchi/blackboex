defmodule BlackboexWeb.FileAccess do
  @moduledoc """
  The addresses of files. Who can see the project opens `path/1`. A page without login shows its
  own files with `signed_path/2`, which works for one or two days.
  """

  use Phoenix.VerifiedRoutes, endpoint: BlackboexWeb.Endpoint, router: BlackboexWeb.Router

  alias Blackboex.Accounts.User
  alias Blackboex.Files
  alias Blackboex.Files.StoredFile

  @salt "file"
  @day 86_400

  @doc "Of a file or of its reference, for the people of the project."
  @spec path(StoredFile.t() | Files.ref()) :: String.t()
  def path(%StoredFile{id: id}), do: ~p"/files/#{id}"
  def path(%{"file_id" => id}), do: ~p"/files/#{id}"

  @doc "For a page that anyone can open. The project is part of the key."
  @spec signed_path(Files.ref(), Ecto.UUID.t()) :: String.t()
  def signed_path(%{"file_id" => id}, project_id) do
    # The same address during all the day, so the page does not change by itself
    today = div(System.system_time(:second), @day) * @day
    key = Phoenix.Token.sign(BlackboexWeb.Endpoint, @salt, {project_id, id}, signed_at: today)
    ~p"/files/#{id}?#{[key: key]}"
  end

  @doc "The file, when the key or the person can open it."
  @spec fetch(String.t(), String.t() | nil, User.t() | nil) :: StoredFile.t() | nil
  def fetch(id, key, user) do
    with :error <- by_key(id, key), do: user && Files.get_for_user(user, id)
  end

  defp by_key(id, key) when is_binary(key) do
    case Phoenix.Token.verify(BlackboexWeb.Endpoint, @salt, key, max_age: 2 * @day) do
      {:ok, {project_id, ^id}} -> Files.get(project_id, id)
      _wrong_or_old -> :error
    end
  end

  defp by_key(_id, _no_key), do: :error
end
