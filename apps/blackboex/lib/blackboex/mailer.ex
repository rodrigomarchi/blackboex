defmodule Blackboex.Mailer do
  @moduledoc """
  Sends transactional emails.

  Email is optional. Without `SMTP_HOST` in production, messages are written to the
  server log (`Swoosh.Adapters.Logger`) and `configured?/0` returns `false`.
  """
  use Swoosh.Mailer, otp_app: :blackboex

  @doc "Whether emails reach their recipients instead of only the server log."
  @spec configured?() :: boolean()
  def configured? do
    config()[:adapter] != Swoosh.Adapters.Logger
  end

  @doc "Sender of every email. Set with `MAIL_FROM`."
  @spec from() :: {String.t(), String.t()}
  def from, do: {"Blackboex", config()[:from] || "blackboex@localhost"}

  defp config, do: Application.get_env(:blackboex, __MODULE__, [])
end
