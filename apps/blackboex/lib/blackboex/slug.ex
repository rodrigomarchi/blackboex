defmodule Blackboex.Slug do
  @moduledoc "Slugs of everything that has a name in a URL."

  import Ecto.Changeset

  @alphabet "abcdefghijklmnopqrstuvwxyz0123456789"

  @doc """
  Fills `:slug` from another field when the changeset has none, and validates it.

  With `unique: true` the slug ends with a random part, so two equal names do not collide.
  """
  @spec put(Ecto.Changeset.t(), atom(), keyword()) :: Ecto.Changeset.t()
  def put(changeset, source, opts \\ []) do
    changeset
    |> generate(source, Keyword.get(opts, :unique, false))
    |> validate_required([:slug])
    |> validate_length(:slug, min: 1, max: 100)
    |> validate_format(:slug, ~r/^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/,
      message:
        "must contain only lowercase letters, numbers, and hyphens, and not start/end with a hyphen"
    )
  end

  @doc ~S|"My API!" becomes "my-api". A letter with an accent becomes the letter without it.|
  @spec from_text(String.t()) :: String.t()
  def from_text(text) do
    text
    |> String.normalize(:nfd)
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9\s-]/, "")
    |> String.replace(~r/[\s-]+/, "-")
    |> String.trim("-")
  end

  defp generate(changeset, source, unique?) do
    name = get_change(changeset, source)

    if get_field(changeset, :slug) || is_nil(name),
      do: changeset,
      else: put_change(changeset, :slug, build(name, unique?))
  end

  # A name can be longer than a slug, or have no letter that a slug accepts
  defp build(name, unique?) do
    base = name |> from_text() |> String.slice(0, 90) |> String.trim_trailing("-")

    if unique? or base == "",
      do: String.trim_leading("#{base}-#{Nanoid.generate(6, @alphabet)}", "-"),
      else: base
  end
end
