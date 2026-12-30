defmodule Blackboex.TwoSteps do
  @moduledoc """
  Login in two steps: after the password, or the link by email, a person writes a code of an app in
  their phone. Without the phone, they use one of the recovery codes that they kept.
  """

  import Ecto.Query

  alias Blackboex.Accounts.{User, UserNotifier}
  alias Blackboex.Audit
  alias Blackboex.Organizations.{Membership, Organization}
  alias Blackboex.Repo
  alias Blackboex.TwoSteps.{Codes, Device}

  @max_failures 5
  @pause_minutes 15

  @type problem :: :wrong_code | :too_many

  # ── One person ───────────────────────────────────────────────

  @spec on?(User.t()) :: boolean()
  def on?(%User{id: id}), do: Repo.exists?(where(Device, user_id: ^id))

  @doc "Since when, and how many recovery codes are left. `nil` when it is off."
  @spec status(User.t()) :: %{since: DateTime.t(), recovery_codes: non_neg_integer()} | nil
  def status(%User{id: id}) do
    if device = Repo.get(Device, id),
      do: %{since: device.inserted_at, recovery_codes: length(device.recovery_codes)}
  end

  @doc "A new secret, with what an app reads from a picture and what a person can type."
  @spec prepare(User.t()) :: %{secret: binary(), uri: String.t(), text: String.t()}
  def prepare(%User{email: email}) do
    secret = Codes.new_secret()
    %{secret: secret, uri: Codes.uri(secret, email), text: Codes.text(secret)}
  end

  @doc "The code proves that the app has the secret. Gives the recovery codes, which nobody can read again."
  @spec turn_on(User.t(), binary(), String.t()) ::
          {:ok, [String.t()]} | {:error, :wrong_code | :already_on}
  def turn_on(%User{id: id}, secret, code) do
    case Codes.find_period(secret, clean(code), 0) do
      nil ->
        {:error, :wrong_code}

      period ->
        codes = Codes.new_recovery_codes()
        hashes = Enum.map(codes, &Codes.hash/1)
        device = %Device{user_id: id, secret: secret, last_period: period, recovery_codes: hashes}

        # Somebody can turn it on in two tabs at the same time
        device
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.unique_constraint(:user_id, name: :login_devices_pkey)
        |> Repo.insert()
        |> case do
          {:ok, _device} ->
            audit("two_steps.on", id)
            {:ok, codes}

          {:error, _changeset} ->
            {:error, :already_on}
        end
    end
  end

  @doc """
  Checks a code of the app, or a recovery code. Each one works once. After #{@max_failures} wrong
  ones it waits #{@pause_minutes} minutes, also for a good one.
  """
  @spec check(User.t(), String.t()) ::
          {:ok, :app | {:recovery, left :: non_neg_integer()}} | {:error, problem()}
  def check(%User{id: id}, code) do
    # A wrong code is also something to save, so it does not go back
    {:ok, result} =
      Repo.transaction(fn ->
        Device |> where(user_id: ^id) |> lock("FOR UPDATE") |> Repo.one() |> use_code(code)
      end)

    result
  end

  defp waits?(%{failures: failures, failed_at: failed_at}) do
    failures >= @max_failures and
      DateTime.diff(DateTime.utc_now(), failed_at, :minute) < @pause_minutes
  end

  defp use_code(nil, _code), do: {:error, :wrong_code}

  defp use_code(device, code),
    do: if(waits?(device), do: {:error, :too_many}, else: try_code(device, code))

  defp try_code(device, code) do
    period = Codes.find_period(device.secret, clean(code), device.last_period)
    left = device.recovery_codes -- [Codes.hash(code)]

    cond do
      period != nil ->
        change(device, last_period: period, failures: 0)
        {:ok, :app}

      left != device.recovery_codes ->
        change(device, recovery_codes: left, failures: 0)
        {:ok, {:recovery, length(left)}}

      true ->
        # After the pause, a person has all the tries again
        failures = if device.failures >= @max_failures, do: 1, else: device.failures + 1
        change(device, failures: failures, failed_at: DateTime.utc_now())
        {:error, :wrong_code}
    end
  end

  defp change(device, changes), do: device |> Ecto.Changeset.change(changes) |> Repo.update!()

  defp clean(code), do: String.replace(code, ~r/\D/, "")

  @doc "The codes from before stop working."
  @spec new_recovery_codes(User.t(), String.t()) :: {:ok, [String.t()]} | {:error, problem()}
  def new_recovery_codes(%User{id: id} = user, code) do
    with {:ok, _used} <- check(user, code) do
      codes = Codes.new_recovery_codes()
      Device |> Repo.get!(id) |> change(recovery_codes: Enum.map(codes, &Codes.hash/1))
      audit("two_steps.new_recovery_codes", id)
      {:ok, codes}
    end
  end

  @spec turn_off(User.t(), String.t()) :: :ok | {:error, problem()}
  def turn_off(%User{id: id} = user, code) do
    with {:ok, _used} <- check(user, code) do
      delete(id)
      audit("two_steps.off", id)
    end
  end

  defp delete(user_id), do: Repo.delete_all(where(Device, user_id: ^user_id))

  # ── An organization ──────────────────────────────────────────

  @doc "Whether the organization lets this person in."
  @spec allowed?(Organization.t(), User.t()) :: boolean()
  def allowed?(%Organization{require_two_steps: false}, _user), do: true
  def allowed?(%Organization{}, user), do: on?(user)

  @doc "The organizations of a person that need it, by name."
  @spec required_by(User.t()) :: [String.t()]
  def required_by(%User{id: id}) do
    Repo.all(
      from o in Organization,
        join: m in assoc(o, :memberships),
        where: m.user_id == ^id and o.require_two_steps,
        order_by: o.name,
        select: o.name
    )
  end

  @doc "The ids of the members that have it on."
  @spec members_on(Organization.t()) :: MapSet.t(integer())
  def members_on(%Organization{id: id}) do
    from(d in Device,
      join: m in Membership,
      on: m.user_id == d.user_id,
      where: m.organization_id == ^id,
      select: d.user_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc "Who requires it must have it, or they would lock themselves out."
  @spec set_required(Organization.t(), User.t(), boolean()) ::
          {:ok, Organization.t()} | {:error, :turn_on_first}
  def set_required(%Organization{} = organization, %User{} = by, required?) do
    if required? and not on?(by) do
      {:error, :turn_on_first}
    else
      organization =
        organization |> Ecto.Changeset.change(require_two_steps: required?) |> Repo.update!()

      action = if required?, do: "two_steps.required", else: "two_steps.optional"

      audit(action, by.id, %{
        organization_id: organization.id,
        resource_type: "organization",
        resource_id: organization.id
      })

      {:ok, organization}
    end
  end

  @doc """
  Whether an owner can turn it off for a person who lost the phone. It opens the way to everything
  that the person has, so the owner must be one in each organization that the person shares with
  others. An admin of the server always can.
  """
  @spec can_turn_off_for?(User.t(), User.t()) :: boolean()
  def can_turn_off_for?(%User{id: id}, %User{id: id}), do: false
  def can_turn_off_for?(%User{is_platform_admin: true}, _person), do: true

  def can_turn_off_for?(%User{id: owner_id}, %User{id: person_id}) do
    organizations =
      from(m in Membership,
        join: theirs in Membership,
        on: theirs.organization_id == m.organization_id and theirs.user_id == ^person_id,
        select: {m.organization_id, {m.user_id, m.role}}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Map.values()

    {owned, others} = Enum.split_with(organizations, &({owner_id, :owner} in &1))
    owned != [] and Enum.all?(others, &(length(&1) == 1))
  end

  @spec turn_off_for(Organization.t(), User.t(), User.t()) :: :ok | {:error, :not_allowed}
  def turn_off_for(%Organization{} = organization, %User{} = owner, %User{} = person) do
    if can_turn_off_for?(owner, person) do
      delete(person.id)
      UserNotifier.deliver_two_steps_turned_off(person, owner)

      audit("two_steps.off_by_owner", owner.id, %{
        organization_id: organization.id,
        resource_type: "user",
        resource_id: to_string(person.id),
        metadata: %{"email" => person.email}
      })
    else
      {:error, :not_allowed}
    end
  end

  defp audit(action, user_id, attrs \\ %{}) do
    attrs = Map.merge(%{resource_type: "user", resource_id: to_string(user_id)}, attrs)
    Audit.log_async(action, Map.put(attrs, :user_id, user_id))
  end
end
