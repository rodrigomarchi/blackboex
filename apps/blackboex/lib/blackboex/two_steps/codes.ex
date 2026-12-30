defmodule Blackboex.TwoSteps.Codes do
  @moduledoc """
  The codes themselves: the ones of an app (TOTP, RFC 6238: 6 numbers that change every 30 seconds)
  and the ones to recover the access.
  """

  import Bitwise

  @period 30
  @digits 6
  @recovery_codes 10
  # 32 of them, without the ones that people confuse
  @alphabet "abcdefghjkmnpqrstuvwxyz023456789"

  @spec new_secret() :: binary()
  def new_secret, do: :crypto.strong_rand_bytes(20)

  @doc "The code of an app at a moment."
  @spec code(binary(), DateTime.t()) :: String.t()
  def code(secret, at \\ DateTime.utc_now()), do: code_of(secret, period(at))

  @doc """
  The period of a code, or `nil` when it is wrong. A clock can be one period late or early, and a
  period that was already used does not count.
  """
  @spec find_period(binary(), String.t(), integer(), DateTime.t()) :: integer() | nil
  def find_period(secret, code, last_period, at \\ DateTime.utc_now()) do
    now = period(at)

    Enum.find([now, now - 1, now + 1], fn period ->
      period > last_period and Plug.Crypto.secure_compare(code_of(secret, period), code)
    end)
  end

  defp period(at), do: div(DateTime.to_unix(at), @period)

  defp code_of(secret, period) do
    hash = :crypto.mac(:hmac, :sha, secret, <<period::64>>)
    offset = :binary.last(hash) &&& 15
    <<_::binary-size(^offset), _::1, number::31, _::binary>> = hash

    number
    |> rem(10 ** @digits)
    |> Integer.to_string()
    |> String.pad_leading(@digits, "0")
  end

  @doc "What an app reads from the picture."
  @spec uri(binary(), String.t()) :: String.t()
  def uri(secret, email) do
    # The picture has a limit of size
    email = email |> String.slice(0, 40) |> URI.encode(&URI.char_unreserved?/1)
    "otpauth://totp/Blackboex:#{email}?secret=#{text(secret)}&issuer=Blackboex"
  end

  @doc "The secret for a person who types it."
  @spec text(binary()) :: String.t()
  def text(secret), do: Base.encode32(secret, padding: false)

  @spec new_recovery_codes() :: [String.t()]
  def new_recovery_codes, do: for(_ <- 1..@recovery_codes, do: "#{letters(5)}-#{letters(5)}")

  defp letters(count),
    do: for(<<byte <- :crypto.strong_rand_bytes(count)>>, into: "", do: letter(rem(byte, 32)))

  defp letter(index), do: binary_part(@alphabet, index, 1)

  @doc "They have 50 random bits and few tries, so a fast hash is enough."
  @spec hash(String.t()) :: binary()
  def hash(recovery_code) do
    letters = recovery_code |> String.downcase() |> String.replace(~r/[^a-z0-9]/, "")
    :crypto.hash(:sha256, letters)
  end
end
