defmodule Blackboex.MixProject do
  use Mix.Project

  def project do
    [
      app: :blackboex,
      version: "0.1.0",
      description: "Domain application for Blackboex — business logic, schemas, and workers",
      licenses: ["MIT"],
      links: %{"GitHub" => "https://github.com/rodrigomarchi/blackboex"},
      build_path: "../../_build",
      config_path: "../../config/config.exs",
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      # The dev server compiles modules while it runs, and that needs open protocols
      consolidate_protocols: Mix.env() != :dev,
      aliases: aliases(),
      deps: deps()
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Blackboex.Application, []},
      extra_applications: [:logger, :runtime_tools, :ex_rated]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:bcrypt_elixir, "~> 4.0"},
      {:dns_cluster, "~> 0.3.1"},
      {:phoenix_pubsub, "~> 2.1"},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, ">= 0.0.0"},
      {:jason, "~> 1.2"},
      {:mime, "~> 2.0"},
      {:swoosh, "~> 1.5"},
      {:gen_smtp, "~> 1.2"},
      {:let_me, "~> 3.0"},
      {:req_llm, "~> 1.7"},
      # Signs the requests of Amazon Bedrock with IAM credentials
      {:ex_aws_auth, "~> 1.6"},
      {:instructor_lite, "~> 1.2"},
      {:req, "~> 0.5"},
      {:plug, "~> 1.16"},
      {:ex_rated, "~> 2.1"},
      {:oban, "~> 2.24"},
      {:prom_ex, "~> 1.11"},
      {:ex_audit, "~> 0.10"},
      {:opentelemetry_api, "~> 1.5"},
      {:opentelemetry_ecto, "~> 1.2"},
      {:logger_json, "~> 7.0"},
      {:open_api_spex, "~> 3.22"},
      {:ex_json_schema, "~> 0.11"},
      {:ymlr, "~> 5.1"},
      {:bandit, "~> 1.5", only: :test},
      {:mox, "~> 1.0", only: :test},
      # Required so the custom Credo check
      # `Credo.Check.Custom.AnthropicCacheTtl` (under
      # `lib/blackboex/credo_checks/`) can compile in this app. Credo is
      # also declared at the umbrella root for the `mix credo` task.
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:nanoid, "~> 2.1"},
      {:cloak_ecto, "~> 1.3"}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run #{__DIR__}/priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: [
        "ecto.drop --quiet --force --force-drop",
        "ecto.create --quiet",
        "ecto.migrate --quiet",
        "test"
      ]
    ]
  end
end
