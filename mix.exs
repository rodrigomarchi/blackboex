defmodule Blackboex.Umbrella.MixProject do
  use Mix.Project

  def project do
    [
      apps_path: "apps",
      version: "0.1.0",
      description:
        "AI-powered API platform — describe an endpoint in natural language and get a live HTTP API",
      licenses: ["MIT"],
      links: %{"GitHub" => "https://github.com/rodrigomarchi/blackboex"},
      start_permanent: Mix.env() == :prod,
      # The dev server compiles modules while it runs, and that needs open protocols
      consolidate_protocols: Mix.env() != :dev,
      deps: deps(),
      aliases: aliases(),
      hex: hex(),
      listeners: [Phoenix.CodeReloader],
      releases: releases(),
      dialyzer: [
        plt_local_path: "priv/plts",
        plt_core_path: "priv/plts",
        plt_add_apps: [:mix, :ex_unit]
      ]
    ]
  end

  # Reviewed advisories that have no fixed version yet. Remove each one when it has.
  defp hex do
    [
      ignore_advisories: [
        # cloak: AES-CTR has no authentication. The vault uses only AES-GCM, which has it
        "CVE-2026-95105",
        # cloak_ecto: PBKDF2 fields ignore the iteration count. No schema has such a field
        "CVE-2026-94206"
      ]
    ]
  end

  defp releases do
    [
      blackboex: [
        applications: [
          blackboex: :permanent,
          blackboex_web: :permanent
        ],
        steps: [:assemble, :tar]
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Dependencies can be Hex packages:
  #
  #   {:mydep, "~> 0.3.0"}
  #
  # Or git/path repositories:
  #
  #   {:mydep, git: "https://github.com/elixir-lang/mydep.git", tag: "0.1.0"}
  #
  # Type "mix help deps" for more examples and options.
  #
  # Dependencies listed here are available only for this project
  # and cannot be accessed from applications inside the apps/ folder.
  defp deps do
    [
      # Required to run "mix format" on ~H/.heex files from the umbrella root
      {:phoenix_live_view, ">= 0.0.0"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_dna, "~> 1.6", only: [:dev, :test], runtime: false},
      {:sobelow, "~> 0.19", only: [:dev, :test], runtime: false}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  #
  # Aliases listed here are available only for this project
  # and cannot be accessed from applications inside the apps/ folder.
  defp aliases do
    [
      # run `mix setup` in all child apps
      setup: ["cmd mix setup"],
      test: [
        "ecto.drop --quiet --force --force-drop",
        "ecto.create --quiet",
        "ecto.migrate --quiet",
        "test"
      ],
      precommit: [
        "compile --warnings-as-errors",
        "deps.unlock --unused",
        "format",
        "cmd npm test --prefix apps/blackboex_web/assets",
        "test"
      ]
    ]
  end
end
