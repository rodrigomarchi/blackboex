defmodule Blackboex.Accounts do
  @moduledoc """
  The Accounts context.
  """

  alias Blackboex.Accounts.{User, UserNotifier, UserQueries, UserToken}
  alias Blackboex.Audit
  alias Blackboex.Organizations.{Membership, Organization}
  alias Blackboex.Repo
  alias Blackboex.Samples

  # Whitelisted top-level keys for user preferences. Add new roots here as features require them.
  @preferences_allowed_roots ~w(sidebar_tree)

  ## Database getters

  @doc """
  Gets a user by email.

  ## Examples

      iex> get_user_by_email("foo@example.com")
      %User{}

      iex> get_user_by_email("unknown@example.com")
      nil

  """
  @spec get_user_by_email(String.t()) :: User.t() | nil
  def get_user_by_email(email) when is_binary(email) do
    Repo.get_by(User, email: email)
  end

  @doc """
  Gets a user by email and password.

  ## Examples

      iex> get_user_by_email_and_password("foo@example.com", "correct_password")
      %User{}

      iex> get_user_by_email_and_password("foo@example.com", "invalid_password")
      nil

  """
  @spec get_user_by_email_and_password(String.t(), String.t()) :: User.t() | nil
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = Repo.get_by(User, email: email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  Gets a single user.

  Returns nil if the User does not exist.

  ## Examples

      iex> get_user(123)
      %User{}

      iex> get_user(456)
      nil

  """
  @spec get_user(integer()) :: User.t() | nil
  def get_user(id), do: Repo.get(User, id)

  @doc """
  Persists the user's last-visited organization and optional project.
  Skips the write when the fields already match, to avoid churn.
  """
  @spec touch_last_visited(User.t(), Ecto.UUID.t() | nil, Ecto.UUID.t() | nil) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def touch_last_visited(%User{} = user, organization_id, project_id) do
    if user.last_organization_id == organization_id and user.last_project_id == project_id do
      {:ok, user}
    else
      user
      |> User.last_visited_changeset(%{
        last_organization_id: organization_id,
        last_project_id: project_id
      })
      |> Repo.update()
    end
  end

  ## User preferences

  @doc """
  Writes a leaf value in the user's `preferences` JSONB blob at the given string-key path.
  The first path segment must be in `@preferences_allowed_roots`; empty or unlisted roots
  return `{:error, :forbidden}`. Missing intermediate keys are created automatically.
  """
  @spec update_user_preference(User.t(), [String.t()], term()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t() | :forbidden}
  def update_user_preference(%User{} = user, path, value) do
    with [root | _] <- path,
         true <- root in @preferences_allowed_roots do
      access_path = Enum.map(path, &Access.key(&1, %{}))
      new_prefs = put_in(user.preferences, access_path, value)

      user
      |> User.preferences_changeset(%{preferences: new_prefs})
      |> Repo.update()
    else
      _ -> {:error, :forbidden}
    end
  end

  @doc """
  Reads a value from the user's `preferences` JSONB blob at the given string-key path.
  Returns `default` when the path does not exist or any intermediate key is missing.
  """
  @spec get_user_preference(User.t(), [String.t()], default) :: term() | default
        when default: var
  def get_user_preference(%User{preferences: prefs}, path, default) do
    case Enum.reduce_while(path, prefs, &descend_preferences/2) do
      :__not_found__ -> default
      value -> value
    end
  end

  defp descend_preferences(key, acc) when is_map(acc) do
    case Map.fetch(acc, key) do
      {:ok, val} -> {:cont, val}
      :error -> {:halt, :__not_found__}
    end
  end

  defp descend_preferences(_key, _acc), do: {:halt, :__not_found__}

  ## User registration

  @doc """
  Registers a user.

  ## Examples

      iex> register_user(%{field: value})
      {:ok, %User{}}

      iex> register_user(%{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  @spec register_user(map(), keyword()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t() | :registration_failed}
  def register_user(attrs, opts \\ []) do
    samples_opts = Keyword.take(opts, [:materialize])

    Repo.transact(fn ->
      with {:ok, user} <- Repo.insert(User.email_changeset(%User{}, attrs)),
           {:ok, _workspace} <- create_personal_workspace(user, samples_opts) do
        {:ok, user}
      end
    end)
  end

  defp create_personal_workspace(user, samples_opts) do
    org_changeset =
      Organization.changeset(%Organization{}, %{name: personal_org_name(user.email)})

    with {:ok, org} <- Repo.insert(org_changeset),
         {:ok, _membership} <- insert_owner_membership(user, org),
         {:ok, workspace} <- Samples.provision_for_org(org, user, samples_opts) do
      {:ok, workspace}
    else
      {:error, _reason} -> {:error, :registration_failed}
    end
  end

  defp insert_owner_membership(user, org) do
    %Membership{}
    |> Membership.changeset(%{user_id: user.id, organization_id: org.id, role: :owner})
    |> Repo.insert()
  end

  defp personal_org_name(email) do
    prefix = email |> String.split("@") |> hd()
    suffix = :crypto.strong_rand_bytes(3) |> Base.url_encode64(padding: false)
    "#{prefix}-#{suffix}"
  end

  ## Settings

  @doc """
  Checks whether the user is in sudo mode.

  The user is in sudo mode when the last authentication was done no further
  than 20 minutes ago. The limit can be given as second argument in minutes.
  """
  @spec sudo_mode?(User.t() | nil, integer()) :: boolean()
  def sudo_mode?(user, minutes \\ -20)

  def sudo_mode?(%User{authenticated_at: ts}, minutes) when is_struct(ts, DateTime) do
    DateTime.after?(ts, DateTime.utc_now() |> DateTime.add(minutes, :minute))
  end

  def sudo_mode?(_user, _minutes), do: false

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user email.

  See `Blackboex.Accounts.User.email_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_email(user)
      %Ecto.Changeset{data: %User{}}

  """
  @spec change_user_email(User.t(), map(), keyword()) :: Ecto.Changeset.t()
  def change_user_email(user, attrs \\ %{}, opts \\ []) do
    User.email_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user email using the given token.

  If the token matches, the user email is updated and the token is deleted.
  """
  @spec update_user_email(User.t(), String.t()) ::
          {:ok, User.t()} | {:error, :transaction_aborted}
  def update_user_email(user, token) do
    context = "change:#{user.email}"

    Repo.transact(fn ->
      with {:ok, query} <- UserToken.verify_change_email_token_query(token, context),
           %UserToken{sent_to: email} <- Repo.one(query),
           {:ok, user} <- Repo.update(User.email_changeset(user, %{email: email})),
           {_count, _result} <-
             Repo.delete_all(UserQueries.user_tokens_by_context(user.id, context)) do
        {:ok, Audit.record(user, "email.changed", by: user, name: email)}
      else
        _ -> {:error, :transaction_aborted}
      end
    end)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user password.

  See `Blackboex.Accounts.User.password_changeset/3` for a list of supported options.

  ## Examples

      iex> change_user_password(user)
      %Ecto.Changeset{data: %User{}}

  """
  @spec change_user_password(User.t(), map(), keyword()) :: Ecto.Changeset.t()
  def change_user_password(user, attrs \\ %{}, opts \\ []) do
    User.password_changeset(user, attrs, opts)
  end

  @doc """
  Updates the user password.

  Returns a tuple with the updated user, as well as a list of expired tokens.

  ## Examples

      iex> update_user_password(user, %{password: ...})
      {:ok, {%User{}, [...]}}

      iex> update_user_password(user, %{password: "too short"})
      {:error, %Ecto.Changeset{}}

  """
  @spec update_user_password(User.t(), map()) ::
          {:ok, {User.t(), [UserToken.t()]}} | {:error, Ecto.Changeset.t()}
  def update_user_password(user, attrs) do
    with {:ok, {user, _tokens}} = changed <-
           user |> User.password_changeset(attrs) |> update_user_and_delete_all_tokens() do
      Audit.record(user, "password.changed", by: user)
      changed
    end
  end

  @doc "Deletes the logins and the links by email that nobody can use anymore."
  @spec delete_old_tokens() :: :ok
  def delete_old_tokens do
    Repo.delete_all(UserToken.expired_query())
    :ok
  end

  ## Session

  @doc """
  Generates a session token.
  """
  @spec generate_user_session_token(User.t()) :: binary()
  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    Repo.insert!(user_token)
    token
  end

  @doc """
  Gets the user with the given signed token.

  If the token is valid `{user, token_inserted_at}` is returned, otherwise `nil` is returned.
  """
  @spec get_user_by_session_token(binary()) :: {User.t(), DateTime.t()} | nil
  def get_user_by_session_token(token) do
    {:ok, query} = UserToken.verify_session_token_query(token)
    Repo.one(query)
  end

  @doc """
  Gets the user with the given magic link token.
  """
  @spec get_user_by_magic_link_token(String.t()) :: User.t() | nil
  def get_user_by_magic_link_token(token) do
    with {:ok, query} <- UserToken.verify_magic_link_token_query(token),
         {user, _token} <- Repo.one(query) do
      user
    else
      _ -> nil
    end
  end

  @doc """
  Logs the user in by magic link.

  There are three cases to consider:

  1. The user has already confirmed their email. They are logged in
     and the magic link is expired.

  2. The user has not confirmed their email and no password is set.
     In this case, the user gets confirmed, logged in, and all tokens -
     including session ones - are expired. In theory, no other tokens
     exist but we delete all of them for best security practices.

  3. The user has not confirmed their email but a password is set.
     This cannot happen in the default implementation but may be the
     source of security pitfalls. See the "Mixing magic link and password registration" section of
     `mix help phx.gen.auth`.
  """
  @spec login_user_by_magic_link(String.t()) ::
          {:ok, {User.t(), [UserToken.t()]}} | {:error, :not_found | Ecto.Changeset.t()}
  def login_user_by_magic_link(token) do
    {:ok, query} = UserToken.verify_magic_link_token_query(token)

    case Repo.one(query) do
      # Prevent session fixation attacks by disallowing magic links for unconfirmed users with password
      {%User{confirmed_at: nil, hashed_password: hash}, _token} when not is_nil(hash) ->
        raise """
        magic link log in is not allowed for unconfirmed users with a password set!

        This cannot happen with the default implementation, which indicates that you
        might have adapted the code to a different use case. Please make sure to read the
        "Mixing magic link and password registration" section of `mix help phx.gen.auth`.
        """

      {%User{confirmed_at: nil} = user, _token} ->
        user
        |> User.confirm_changeset()
        |> update_user_and_delete_all_tokens()

      {user, token} ->
        Repo.delete!(token)
        {:ok, {user, []}}

      nil ->
        {:error, :not_found}
    end
  end

  @doc ~S"""
  Delivers the update email instructions to the given user.

  ## Examples

      iex> deliver_user_update_email_instructions(user, current_email, &url(~p"/users/settings/confirm-email/#{&1}"))
      {:ok, %{to: ..., body: ...}}

  """
  @spec deliver_user_update_email_instructions(User.t(), String.t(), (String.t() -> String.t())) ::
          {:ok, Swoosh.Email.t()} | {:error, term()}
  def deliver_user_update_email_instructions(%User{} = user, current_email, update_email_url_fun)
      when is_function(update_email_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "change:#{current_email}")

    Repo.insert!(user_token)
    UserNotifier.deliver_update_email_instructions(user, update_email_url_fun.(encoded_token))
  end

  @doc """
  Delivers the magic link login instructions to the given user.
  """
  @spec deliver_login_instructions(User.t(), (String.t() -> String.t())) ::
          {:ok, Swoosh.Email.t()} | {:error, term()}
  def deliver_login_instructions(%User{} = user, magic_link_url_fun)
      when is_function(magic_link_url_fun, 1) do
    {encoded_token, user_token} = UserToken.build_email_token(user, "login")
    Repo.insert!(user_token)
    UserNotifier.deliver_login_instructions(user, magic_link_url_fun.(encoded_token))
  end

  @doc """
  Deletes the signed token with the given context.
  """
  @spec delete_user_session_token(binary()) :: :ok
  def delete_user_session_token(token) do
    token |> UserQueries.session_token() |> Repo.delete_all()
    :ok
  end

  ## Token helper

  defp update_user_and_delete_all_tokens(changeset) do
    Repo.transact(fn ->
      with {:ok, user} <- Repo.update(changeset) do
        tokens_to_expire = Repo.all_by(UserToken, user_id: user.id)

        Repo.delete_all(UserQueries.user_tokens_by_ids(Enum.map(tokens_to_expire, & &1.id)))

        {:ok, {user, tokens_to_expire}}
      end
    end)
  end
end
