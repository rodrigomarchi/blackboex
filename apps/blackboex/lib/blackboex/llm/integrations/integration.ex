defmodule Blackboex.LLM.Integrations.Integration do
  @moduledoc """
  The connection of a project to an LLM provider: model, address, credentials and options.

  A project can have many, also with the same provider, and one of them is active.
  """

  use Blackboex.Schema

  alias Blackboex.LLM.ProviderOptions
  alias Blackboex.LLM.Providers

  @type t :: %__MODULE__{}

  @max_value_bytes 16_384

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "llm_integrations" do
    field :name, :string
    field :provider, :string
    field :model, :string
    field :base_url, :string
    field :credentials, Blackboex.Encrypted.Map, redact: true
    field :options, Blackboex.Encrypted.Map, redact: true
    field :active, :boolean, default: false

    belongs_to :organization, Blackboex.Organizations.Organization
    belongs_to :project, Blackboex.Projects.Project

    timestamps(type: :utc_datetime_usec)
  end

  @doc """
  Changeset to create or update an integration.

  An empty secret keeps the stored value, because the form never shows it. `"clear"` lists
  the secrets to remove. Every other field takes the given value.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(integration, attrs) do
    integration
    |> cast(attrs, [:name, :provider, :model, :base_url, :organization_id, :project_id])
    |> update_change(:name, &trim/1)
    |> update_change(:model, &trim/1)
    |> update_change(:base_url, &trim/1)
    |> validate_required([:name, :provider, :model, :organization_id, :project_id])
    |> validate_length(:name, max: 100)
    |> validate_length(:model, max: 255)
    |> validate_change(:base_url, &validate_url/2)
    |> put_provider_fields(attrs)
    |> unique_constraint(:name, name: :llm_integrations_project_id_name_index)
    |> unique_constraint(:active, name: :llm_integrations_one_active_per_project_index)
    |> foreign_key_constraint(:project_id)
    |> foreign_key_constraint(:organization_id)
  end

  defp trim(nil), do: nil
  defp trim(value), do: String.trim(value)

  defp validate_url(:base_url, url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host, userinfo: nil}}
      when scheme in ["http", "https"] and host not in [nil, ""] ->
        []

      _ ->
        [base_url: "must be an http or https address"]
    end
  end

  defp put_provider_fields(changeset, attrs) do
    case Providers.get(get_field(changeset, :provider)) do
      {:ok, provider} ->
        credentials = merge_credentials(changeset.data.credentials || %{}, provider, attrs)
        options = Map.get(attrs, "options", changeset.data.options) || %{}

        changeset
        |> put_change(:credentials, credentials)
        |> put_options(provider, options)
        |> validate_base_url(provider)
        |> validate_credentials(provider, credentials)

      {:error, :unknown_provider} ->
        add_error(changeset, :provider, "is not supported")
    end
  end

  defp merge_credentials(stored, provider, attrs) do
    given = attrs["credentials"] || %{}
    clear = List.wrap(attrs["clear"])

    for %{name: name, type: type} <- provider.fields, key = Atom.to_string(name), into: %{} do
      value = trim(given[key])

      cond do
        value not in [nil, ""] -> {key, value}
        key in clear -> {key, nil}
        type == :text and is_map_key(given, key) -> {key, nil}
        true -> {key, stored[key]}
      end
    end
  end

  defp put_options(changeset, provider, given) do
    names = Enum.map(provider.options, &Atom.to_string(&1.name))

    options =
      for {name, value} <- given,
          name in names,
          trim(value) not in [nil, ""],
          into: %{},
          do: {name, value}

    changeset = put_change(changeset, :options, options)

    case ProviderOptions.cast(provider.key, options) do
      {:ok, _options} ->
        validate_change(changeset, :options, &options_length/2)

      {:error, messages} ->
        Enum.reduce(messages, changeset, &add_error(&2, :options, &1))
    end
  end

  defp options_length(:options, options) do
    too_long? = Enum.any?(options, fn {_name, value} -> byte_size(value) > @max_value_bytes end)
    if too_long?, do: [options: "One of the options is too long"], else: []
  end

  defp validate_base_url(changeset, %{base_url_required: true}),
    do: validate_required(changeset, [:base_url])

  defp validate_base_url(changeset, _provider), do: changeset

  defp validate_credentials(changeset, provider, credentials) do
    provider.fields
    |> Enum.reduce(changeset, &validate_credential(&2, &1, credentials[Atom.to_string(&1.name)]))
    |> validate_any_of(provider, credentials)
    |> validate_provider(provider.key, credentials)
  end

  defp validate_credential(changeset, %{required: true, label: label}, nil),
    do: add_error(changeset, :credentials, "#{label} can't be blank")

  defp validate_credential(changeset, _field, nil), do: changeset

  defp validate_credential(changeset, field, value) do
    cond do
      field.name == :headers and Providers.parse_headers(value) == :error ->
        add_error(changeset, :credentials, "Extra HTTP headers must be written as Name: value")

      byte_size(value) > @max_value_bytes ->
        add_error(changeset, :credentials, "#{field.label} is too long")

      # A line break in a key would add headers to the request
      field.type != :textarea and String.contains?(value, ["\0", "\r", "\n"]) ->
        add_error(changeset, :credentials, "#{field.label} must be a single line")

      true ->
        changeset
    end
  end

  defp validate_any_of(changeset, %{any_of: []}, _credentials), do: changeset

  defp validate_any_of(changeset, provider, credentials) do
    if Enum.any?(provider.any_of, fn names ->
         Enum.all?(names, &credentials[Atom.to_string(&1)])
       end) do
      changeset
    else
      labels = Map.new(provider.fields, &{&1.name, &1.label})

      groups =
        Enum.map_join(provider.any_of, ", or ", fn names ->
          Enum.map_join(names, " and ", &labels[&1])
        end)

      add_error(changeset, :credentials, "Fill in #{groups}")
    end
  end

  defp validate_provider(changeset, :google_vertex, %{"service_account_json" => json})
       when is_binary(json) do
    case Jason.decode(json) do
      {:ok, %{"client_email" => _email, "private_key" => _key}} -> changeset
      _ -> add_error(changeset, :credentials, "Service account JSON is not valid")
    end
  end

  defp validate_provider(changeset, _provider, _credentials), do: changeset
end
