import Config

# Dedicated MIX_ENV for the browser-driven Playwright suite under top-level
# e2e/. This mirrors test config where useful, but intentionally runs a real
# HTTP server and does not use the Ecto SQL sandbox because Playwright and
# Phoenix run in separate OS processes.
config :blackboex, Blackboex.Repo,
  username: System.get_env("PGUSER", "postgres"),
  password: System.get_env("PGPASSWORD", "postgres"),
  hostname: System.get_env("PGHOST", "localhost"),
  port: String.to_integer(System.get_env("PGPORT", "5435")),
  database: System.get_env("PGDATABASE", "blackboex_e2e"),
  pool_size: String.to_integer(System.get_env("DB_POOL_SIZE", "10"))

config :blackboex_web, BlackboexWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("PORT", "4003"))],
  secret_key_base:
    "e2e_only_secret_key_base_not_for_production_run_mix_phx_gen_secret_to_replace",
  server: true,
  check_origin: false,
  debug_errors: true

config :logger, level: String.to_atom(System.get_env("LOG_LEVEL", "warning"))

config :bcrypt_elixir, :log_rounds, 4

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  enable_expensive_runtime_checks: true

config :phoenix,
  sort_verified_routes_query_params: true

config :blackboex, :features, project_agent: true

config :blackboex, Blackboex.Projects.Samples, materialize_by_default: false

config :blackboex_web, BlackboexWeb.PromEx,
  skip_oban_plugin: true,
  drop_metrics_groups: [
    :oban_init_event_metrics,
    :oban_job_event_metrics,
    :oban_queue_polling_event_metrics
  ]

config :opentelemetry, traces_exporter: :none

config :blackboex, Blackboex.Playgrounds.Api, base_url: "http://localhost:4003"

config :blackboex_web, dev_routes: true
