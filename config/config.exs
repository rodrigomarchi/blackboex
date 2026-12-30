# This file is responsible for configuring your umbrella
# and **all applications** and their dependencies with the
# help of the Config module.
#
# Note that all applications in your umbrella share the
# same configuration and dependencies, which is why they
# all use the same configuration file. If you want different
# configurations or dependencies per app, it is best to
# move said applications out of the umbrella.
import Config

config :blackboex, :scopes,
  user: [
    default: true,
    module: Blackboex.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: Blackboex.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

# Configure Mix tasks and generators
config :blackboex,
  ecto_repos: [Blackboex.Repo]

config :blackboex_web,
  ecto_repos: [Blackboex.Repo],
  generators: [context_app: :blackboex]

# Configures the endpoint
config :blackboex_web, BlackboexWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: BlackboexWeb.ErrorHTML, json: BlackboexWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Blackboex.PubSub,
  live_view: [signing_salt: "EulPwe/e"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  blackboex_web: [
    args:
      ~w(js/app.js js/api_docs.js js/embed.js --bundle --target=es2022 --format=esm --splitting --chunk-names=chunks/[name]-[hash] --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=. --log-override:equals-new-object=silent),
    cd: Path.expand("../apps/blackboex_web/assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.2.2",
  blackboex_web: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("../apps/blackboex_web", __DIR__)
  ]

# Projects choose any model id, so an id outside the catalog is not a mistake
config :req_llm, warn_unverified_models: false

# Claude Sonnet 5.6 is newer than the llm_db catalog. Without this entry ReqLLM sends
# parameters that the model rejects and records no cost. Remove it when llm_db has the model.
config :llm_db,
  custom: %{
    anthropic: [
      models: %{
        "claude-sonnet-5-6" => %{
          name: "Claude Sonnet 5.6",
          capabilities: %{
            chat: true,
            json: %{schema: true},
            tools: %{enabled: true},
            reasoning: %{
              enabled: true,
              effort: %{supported: true, values: ["low", "medium", "high", "xhigh", "max"]},
              thinking: %{
                supported: true,
                types: ["adaptive"],
                default_type: "adaptive",
                disable_supported: false
              }
            }
          },
          limits: %{context: 1_000_000, output: 128_000},
          modalities: %{input: [:text, :image, :pdf], output: [:text]},
          cost: %{input: 2.0, output: 10.0, cache_read: 0.1, cache_write: 2.5}
        }
      }
    ]
  }

# ExAudit row-level audit tracking
config :ex_audit,
  ecto_repos: [Blackboex.Repo],
  version_schema: Blackboex.Audit.Version,
  tracked_schemas: [
    Blackboex.Apis.Api,
    Blackboex.Apis.ApiKey,
    Blackboex.Organizations.Organization
  ]

# Playground API self-call base URL (override via PLAYGROUND_BASE_URL in prod)
config :blackboex, Blackboex.Playgrounds.Http, base_url: "http://localhost:4010"

# The files of the projects. Sizes are in bytes
config :blackboex, Blackboex.Files,
  base_url: "http://localhost:4010",
  max_size: 25_000_000,
  max_space: 5_000_000_000

# Oban job processing
config :blackboex, Oban,
  repo: Blackboex.Repo,
  queues: [
    analytics: 5,
    flows: 5,
    agents: 10,
    knowledge: 3,
    quality: 3
  ],
  plugins: [
    Oban.Plugins.Pruner,
    {Oban.Plugins.Cron,
     crontab: [
       {"0 * * * *", Blackboex.Apis.MetricRollupWorker},
       {"20 * * * *", Blackboex.Workers.HistoryWorker},
       {"* * * * *", Blackboex.Workers.FlowExecutionWorker},
       {"* * * * *", Blackboex.Agents.KickoffWorker},
       {"*/5 * * * *", Blackboex.Workers.KnowledgeWorker},
       {"@reboot", Blackboex.Workers.SamplesSyncWorker}
     ]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :trace_id, :span_id, :api_id, :user_id]

# PromEx metrics
config :blackboex, Blackboex.PromEx,
  disabled: false,
  manual_metrics_start_delay: :no_delay,
  drop_metrics_groups: []

config :blackboex_web, BlackboexWeb.PromEx,
  disabled: false,
  manual_metrics_start_delay: :no_delay,
  drop_metrics_groups: []

# Swoosh mailer configuration
config :blackboex, Blackboex.Mailer, adapter: Swoosh.Adapters.Local

# Disable Swoosh API client (not needed for Local/Test adapters)
config :swoosh, :api_client, false

# Markdown rendering: native parser with Lumis syntax highlighting
config :mdex, parser: MDExNative
config :mdex_native, syntax_highlighter: :lumis

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Cloak.Ecto vault used for at-rest encryption of `ProjectEnvVar` values
# (generic env vars + LLM integration keys).
#
# The key below is a well-known DEVELOPMENT/TEST-ONLY key — never use it in
# production. `config/runtime.exs` reads the real key from the `CLOAK_KEY`
# environment variable in the `:prod` environment and raises if missing.
config :blackboex, Blackboex.Vault,
  ciphers: [
    default:
      {Cloak.Ciphers.AES.GCM,
       tag: "AES.GCM.V1", key: Base.decode64!("8TxNXdY99VoN3raC3P5/gIxpuQ1FHr9oi3+Qi8zrpDo=")}
  ]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
