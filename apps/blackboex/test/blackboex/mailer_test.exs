defmodule Blackboex.MailerTest do
  use ExUnit.Case, async: false

  @moduletag :unit

  alias Blackboex.Mailer

  setup do
    original = Application.get_env(:blackboex, Mailer)
    on_exit(fn -> Application.put_env(:blackboex, Mailer, original) end)
  end

  test "is not configured when emails only go to the log" do
    Application.put_env(:blackboex, Mailer, adapter: Swoosh.Adapters.Logger)
    refute Mailer.configured?()
  end

  test "is configured with an SMTP server and uses the given sender" do
    Application.put_env(:blackboex, Mailer, adapter: Swoosh.Adapters.SMTP, from: "me@example.com")
    assert Mailer.configured?()
    assert Mailer.from() == {"Blackboex", "me@example.com"}
  end
end
