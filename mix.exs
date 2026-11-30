defmodule ExIEC61850.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/Ultraluv/ex_iec61850"

  def project do
    [
      app: :ex_iec61850,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description:
        "Pure Elixir implementation of the IEC 61850 protocol stack (MMS, GOOSE, Sampled Values, R-GOOSE/R-SV, SNTP) with :telemetry instrumentation.",
      package: package(),
      docs: docs()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :ssl, :crypto, :xmerl]
    ]
  end

  defp deps do
    [
      {:telemetry, "~> 1.4"},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:dialyxir, "~> 1.4", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url}
    ]
  end

  defp docs do
    [
      main: "ExIEC61850",
      extras: ["README.md"]
    ]
  end
end
