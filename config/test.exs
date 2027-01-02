import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :blackboex, Blackboex.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  port: 5435,
  database: "blackboex_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :blackboex_web, BlackboexWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "BoLPtjJ7P6fNgjv2yYPoouWOByN6TgaHGYOlN0mmdlCnLituqdrCUMSz10MHKeIX",
  server: false

# Use test adapter for Swoosh mailer
config :blackboex, Blackboex.Mailer, adapter: Swoosh.Adapters.Test

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Use mock LLM client in tests
config :blackboex, :llm_client, Blackboex.LLM.ClientMock

# Oban: manual testing mode (jobs don't auto-execute)
config :blackboex, Oban, testing: :manual

# PromEx: keep enabled (the /metrics endpoint smoke test needs it), but skip
# the Oban plugin in tests. Its TelemetryPoller queries the Repo from a process
# without a sandbox checkout, producing DBConnection.OwnershipError noise on
# every poll. Metrics aren't scraped in tests so we lose nothing.
config :blackboex, Blackboex.PromEx,
  skip_oban_plugin: true,
  drop_metrics_groups: [
    :oban_init_event_metrics,
    :oban_job_event_metrics,
    :oban_queue_polling_event_metrics
  ]

# OpenTelemetry: disable export in tests
config :opentelemetry, traces_exporter: :none

# Registry: shorten the shutdown drain so the shutdown lifecycle tests don't
# burn ~30s each waiting for unrelated sandbox tasks to finish.
config :blackboex, Blackboex.Apis.Registry,
  drain_timeout_ms: 200,
  drain_poll_ms: 25

# Sample workspaces are expensive to materialize and most tests only need the
# default project/membership. Tests that exercise sample sync pass
# `materialize: true` explicitly.
config :blackboex, Blackboex.Samples.Workspace, materialize_by_default: false

# Forms with phx-change need an id for form recovery after a reconnect
config :phoenix_live_view, :test_warnings, missing_form_id: :raise

# Sends the streaming requests of the provider tests to a local server
config :req_llm, finch_request_adapter: Blackboex.ReqLLMFixtures.Redirect

# A provider that is busy is asked again in no time
config :blackboex, :llm_retry_second_ms, 1

# No test reaches the network
config :req, default_options: [adapter: Blackboex.NetworkGuard]

config :blackboex, Blackboex.Files, max_size: 1_000_000, max_space: 100_000_000

config :blackboex, :flow_http_options, plug: Blackboex.FlowHttpStub

# No test asks for the address of a name
config :blackboex, :dns_resolver, Blackboex.FakeDns
config :blackboex, Blackboex.Playgrounds.Http, base_url: "http://localhost:19999"
