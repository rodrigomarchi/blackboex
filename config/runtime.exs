import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# Start the Phoenix endpoint server when PHX_SERVER=true (used by releases/Docker)
if System.get_env("PHX_SERVER") do
  config :blackboex_web, BlackboexWeb.Endpoint, server: true
end

port = String.to_integer(System.get_env("PORT", "4010"))
config :blackboex_web, BlackboexWeb.Endpoint, http: [port: port]

# LLM providers and their keys belong to each project (`Blackboex.LLM.Integrations`).
# The instance has none, and it never uses the ones in the environment.

# Structured JSON logging in production
if config_env() == :prod do
  config :logger, :default_handler, formatter: {LoggerJSON.Formatters.Basic, []}

  config :phoenix, :logger, false
end

# OpenTelemetry: traces are exported only when a collector is configured
if config_env() == :prod do
  if otlp_endpoint = System.get_env("OTEL_EXPORTER_OTLP_ENDPOINT") do
    config :opentelemetry,
      resource: %{
        "service.name" => "blackboex",
        "deployment.environment" => "production"
      },
      span_processor: :batch,
      traces_exporter: :otlp,
      sampler: {:parent_based, %{root: {:trace_id_ratio_based, 0.1}}}

    config :opentelemetry_exporter,
      otlp_protocol: :http_protobuf,
      otlp_endpoint: otlp_endpoint
  else
    config :opentelemetry, traces_exporter: :none
  end
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :blackboex, Blackboex.Repo,
    ssl: System.get_env("DATABASE_SSL", "true") in ["true", "1"],
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  # Public URL of the instance: used in links and to validate the origin of
  # LiveView connections. An https URL means a reverse proxy terminates TLS.
  app_url =
    case {System.get_env("APP_URL"), System.get_env("PHX_HOST")} do
      {url, _host} when url not in [nil, ""] -> URI.parse(url)
      {_url, host} when host not in [nil, ""] -> URI.parse("https://#{host}")
      _ -> URI.parse("http://localhost:#{port}")
    end

  if app_url.scheme not in ["http", "https"] or app_url.host in [nil, ""] do
    raise "APP_URL must be a full URL, for example https://blackboex.example.com"
  end

  # Over plain http the origin only has to match the address in the browser, so the
  # instance works by IP address or host name. CHECK_ORIGIN (comma-separated)
  # overrides the default, for an instance that answers on more than one domain.
  check_origin =
    case {System.get_env("CHECK_ORIGIN", ""), app_url.scheme} do
      {"", "https"} -> ["https://#{app_url.authority}"]
      {"", "http"} -> :conn
      {list, _scheme} -> list |> String.split(",", trim: true) |> Enum.map(&String.trim/1)
    end

  config :blackboex, :public_url, app_url |> URI.to_string() |> String.trim_trailing("/")

  # Playgrounds call the APIs and flows of this same instance
  config :blackboex, Blackboex.Playgrounds.Http,
    base_url: System.get_env("PLAYGROUND_BASE_URL") || "http://localhost:#{port}"

  # Hosts of the private network that flows and playgrounds can call (comma-separated)
  config :blackboex,
         :private_hosts,
         "PRIVATE_HOSTS"
         |> System.get_env("")
         |> String.split(",", trim: true)
         |> Enum.map(&String.trim/1)

  # The limits of the files are in megabytes
  megabytes = fn name, default ->
    String.to_integer(System.get_env(name) || default) * 1_000_000
  end

  config :blackboex, Blackboex.Files,
    max_size: megabytes.("MAX_FILE_MB", "25"),
    max_space: megabytes.("MAX_PROJECT_FILES_MB", "5000")

  config :blackboex_web, BlackboexWeb.Endpoint,
    url: [scheme: app_url.scheme, host: app_url.host, port: app_url.port],
    check_origin: check_origin,
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      # Graceful shutdown: allow 30s for in-flight requests to complete on deploy.
      # In Bandit 1.10+ this lives under :thousand_island_options, not the
      # top-level http keys.
      thousand_island_options: [shutdown_timeout: 30_000]
    ],
    secret_key_base: secret_key_base

  config :blackboex, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  # Use real LLM client in production
  config :blackboex, :llm_client, Blackboex.LLM.ReqLLMClient

  # At-rest encryption key for project env vars / LLM keys. Must be a
  # base64-encoded 32-byte random value. Generate once with:
  #
  #   iex> :crypto.strong_rand_bytes(32) |> Base.encode64()
  #
  # Rotate by adding a new cipher at the top of the list with a fresh tag
  # and running `mix cloak.migrate.ecto`; the old cipher must remain for
  # decryption until all rows are re-encrypted.
  cloak_key =
    System.get_env("CLOAK_KEY") ||
      raise """
      environment variable CLOAK_KEY is missing.
      It must be a base64-encoded 32-byte random value used by
      `Blackboex.Vault` to encrypt project env vars and LLM API keys.
      Generate one with: `iex> :crypto.strong_rand_bytes(32) |> Base.encode64()`
      """

  config :blackboex, Blackboex.Vault,
    ciphers: [
      default: {Cloak.Ciphers.AES.GCM, tag: "AES.GCM.V1", key: Base.decode64!(cloak_key)}
    ]

  # Email is optional. Without SMTP_HOST, messages are written to the server log.
  mail_from = System.get_env("MAIL_FROM") || "blackboex@#{app_url.host}"

  case System.get_env("SMTP_HOST", "") do
    "" ->
      config :blackboex, Blackboex.Mailer,
        adapter: Swoosh.Adapters.Logger,
        level: :info,
        log_full_email: true,
        from: mail_from

    smtp_host ->
      smtp_port = String.to_integer(System.get_env("SMTP_PORT") || "587")
      smtp_username = System.get_env("SMTP_USERNAME", "")
      implicit_tls? = smtp_port == 465

      tls_options = [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        server_name_indication: String.to_charlist(smtp_host),
        depth: 99,
        customize_hostname_check: [
          match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
        ]
      ]

      starttls =
        if implicit_tls? or System.get_env("SMTP_TLS") == "false", do: :never, else: :always

      config :blackboex, Blackboex.Mailer,
        adapter: Swoosh.Adapters.SMTP,
        relay: smtp_host,
        port: smtp_port,
        username: smtp_username,
        password: System.get_env("SMTP_PASSWORD", ""),
        auth: if(smtp_username == "", do: :never, else: :always),
        ssl: implicit_tls?,
        tls: starttls,
        tls_options: tls_options,
        sockopts: if(implicit_tls?, do: tls_options, else: []),
        from: mail_from
  end
end
