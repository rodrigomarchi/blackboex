defmodule Blackboex.Repo.Migrations.HashSampleIdsWithSha256 do
  use Ecto.Migration

  # `Blackboex.Samples.Id` moved from MD5 to SHA-256. The samples that already exist get
  # the new id, so the next sync updates them instead of creating them again.
  @samples [
    {"apis", "api",
     ~w(shipping-quote brazilian-tax-calculator document-validator credit-scoring price-table currency-converter compound-interest eligibility-checker github-webhook slack-event-handler oauth-callback form-submission openai-stub payment-gateway notification-mock error-simulation crud-resource product-catalog health-check)},
    {"flows", "flow",
     ~w(hello_world notification all_nodes_demo data_pipeline order_processor batch_processor http_enrichment approval_workflow rest_api_crud api_status_checker advanced_features lead_scoring webhook_processor support_ticket_router escalation_approval data_enrichment_chain incident_alert_pipeline customer_onboarding webhook_idempotent abandoned_cart_recovery llm_router approval_with_timeout saga_compensation notification_fanout sla_monitor async_job_poller github_ci_responder sub_flow_orchestrator echo_transform)},
    {"pages", "page",
     ~w(welcome apis api_test_publish flows flow_webhooks playgrounds pages_doc project_workflow next_steps)},
    {"playgrounds", "playground",
     ~w(enum_basics call_echo_flow pipe_operator pattern_matching with_clauses comprehensions map_keyword streams_lazy string_manipulation date_time_math regex_validation range_basics tuple_basics read_env_vars http_get http_post_json jason_parsing error_handling base64_encoding atom_safety)}
  ]

  def up, do: rehash(&md5/1, &sha256/1)
  def down, do: rehash(&sha256/1, &md5/1)

  defp rehash(from, to) do
    for {table, kind, ids} <- @samples, id <- ids do
      name = "blackboex-sample:#{kind}:#{id}"
      execute("UPDATE #{table} SET sample_uuid = #{to.(name)} WHERE sample_uuid = #{from.(name)}")
    end
  end

  defp md5(name), do: "md5('#{name}')::uuid"
  defp sha256(name), do: "substr(encode(sha256('#{name}'), 'hex'), 1, 32)::uuid"
end
