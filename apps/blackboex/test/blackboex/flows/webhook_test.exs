defmodule Blackboex.Flows.WebhookTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.Webhook

  @moduletag :unit
  @body ~s({"id":1})

  defp hex(secret, text), do: Base.encode16(mac(secret, text), case: :lower)
  defp mac(secret, text), do: :crypto.mac(:hmac, :sha256, secret, text)

  defp flow(secret \\ "s3cret-value"), do: %Flow{webhook_secret: secret}

  test "each flow has its own secret, encrypted and out of what is printed" do
    [flow, other] = [flow_fixture(), flow_fixture()]
    assert byte_size(flow.webhook_secret) >= 32
    assert flow.webhook_secret != other.webhook_secret
    refute inspect(flow) =~ flow.webhook_secret

    %{rows: [[saved]]} =
      Repo.query!("SELECT webhook_secret FROM flows WHERE id = $1", [Ecto.UUID.dump!(flow.id)])

    refute saved =~ flow.webhook_secret
  end

  describe "allowed?/3" do
    test "accepts the secret, and refuses another one and none" do
      assert Webhook.allowed?(flow(), %{"authorization" => "Bearer s3cret-value"}, @body)
      refute Webhook.allowed?(flow(), %{"authorization" => "Bearer other"}, @body)
      refute Webhook.allowed?(flow(), %{"authorization" => "Basic s3cret-value"}, @body)
      refute Webhook.allowed?(flow(), %{}, @body)
    end

    test "accepts a signature in the usual formats, of this body only" do
      secret = "s3cret-value"
      time = to_string(System.os_time(:second))
      standard = "whsec_" <> Base.encode64("standard-secret")

      for {secret, headers} <- [
            {secret, %{"x-hub-signature-256" => "sha256=" <> hex(secret, @body)}},
            {secret, %{"x-shopify-hmac-sha256" => Base.encode64(mac(secret, @body))}},
            {secret,
             %{"stripe-signature" => "t=#{time},v1=old,v1=#{hex(secret, "#{time}.#{@body}")}"}},
            {secret,
             %{
               "x-slack-request-timestamp" => time,
               "x-slack-signature" => "v0=" <> hex(secret, "v0:#{time}:#{@body}")
             }},
            {standard,
             %{
               "webhook-id" => "msg_1",
               "webhook-timestamp" => time,
               "webhook-signature" =>
                 "v1,old v1," <> Base.encode64(mac("standard-secret", "msg_1.#{time}.#{@body}"))
             }}
          ] do
        assert Webhook.allowed?(flow(secret), headers, @body), inspect(headers)
        refute Webhook.allowed?(flow(secret), headers, @body <> " ")
      end
    end

    test "refuses an old signature, so nobody sends it again later" do
      time = to_string(System.os_time(:second) - 600)
      signature = "t=#{time},v1=#{hex("s3cret-value", "#{time}.#{@body}")}"
      refute Webhook.allowed?(flow(), %{"stripe-signature" => signature}, @body)
    end

    test "refuses garbage" do
      for headers <- [
            %{"stripe-signature" => "garbage"},
            %{"x-slack-signature" => "v0=1"},
            %{"webhook-signature" => "v1,1", "webhook-id" => "1", "webhook-timestamp" => "abc"}
          ],
          do: refute(Webhook.allowed?(flow(), headers, @body))
    end
  end

  test "request/3 leaves out the headers that open something" do
    headers = %{"x-github-event" => "push", "authorization" => "Bearer a", "cookie" => "b"}

    assert Webhook.request("POST", headers, %{"page" => "2"}) == %{
             "method" => "POST",
             "headers" => %{"x-github-event" => "push"},
             "query" => %{"page" => "2"}
           }
  end

  test "the secret can change, or come from the other system" do
    flow = flow_fixture()
    assert {:ok, changed} = Flows.new_webhook_secret(flow)
    assert changed.webhook_secret != flow.webhook_secret

    assert {:ok, %{webhook_secret: "whsec_from_there"}} =
             Flows.set_webhook_secret(flow, " whsec_from_there ")

    assert {:error, _changeset} = Flows.set_webhook_secret(flow, "short")
    assert {:error, _changeset} = Flows.set_webhook_secret(flow, "")
  end
end
