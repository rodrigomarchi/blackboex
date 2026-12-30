defmodule Blackboex.TwoSteps.Device do
  @moduledoc """
  The app of codes of a person. Without a row, they log in only with the password or the link.

  - `secret` is what the app and the server share
  - `recovery_codes` has the hash of each one that is left
  - `last_period` is the one of the last code that was used, so a code works once
  - `failures` counts the wrong codes since the last good one, and `failed_at` is the last
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key false
  schema "login_devices" do
    belongs_to :user, Blackboex.Accounts.User, primary_key: true
    field :secret, Blackboex.Encrypted.Binary, redact: true
    field :recovery_codes, {:array, :binary}, default: [], redact: true
    field :last_period, :integer
    field :failures, :integer, default: 0
    field :failed_at, :utc_datetime_usec

    timestamps(type: :utc_datetime_usec)
  end
end
