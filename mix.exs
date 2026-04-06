defmodule Dockhand.MixProject do
  use Mix.Project

  def project do
    [
      app: :dockhand,
      name: "Dockhand",
      version: "0.1.0",
      description: description(),
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      source_url: "https://github.com/lauragrechenko/dockhand",
      homepage_url: "https://github.com/lauragrechenko/dockhand",
      docs: docs(),
      package: package(),
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger]
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:tesla, "~> 1.15"},
      {:hackney, "~> 1.20"},
      {:jason, "~> 1.4"}
    ]
  end

  defp description do
    "A small Elixir library for simple Docker containers and networks in tests."
  end

  defp docs do
    [
      main: "readme",
      extras: ["README.md"]
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{
        "GitHub" => "https://github.com/lauragrechenko/dockhand"
      },
      files: ~w(.formatter.exs lib mix.exs README.md LICENSE)
    ]
  end
end
