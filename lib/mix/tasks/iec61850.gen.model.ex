defmodule Mix.Tasks.Iec61850.Gen.Model do
  @shortdoc "Generates an Elixir IedModel module from an SCL (.icd/.scd/.cid) file"
  @moduledoc """
  Generates an Elixir `IedModel` module from an IEC 61850 SCL file.

  ## Usage

      mix iec61850.gen.model tools/model_generator/sample_model.icd --module MyApp.StaticModel --output lib/my_app/static_model.ex
  """

  use Mix.Task

  alias ExIEC61850.IEC61850.Server.Model.SclParser

  @impl Mix.Task
  def run(args) do
    {opts, positional, _} =
      OptionParser.parse(args, strict: [module: :string, output: :string])

    case positional do
      [scl_path | _] ->
        module_name = Keyword.get(opts, :module, "ExIEC61850.GeneratedModel")
        output_path = Keyword.get(opts, :output, "lib/generated_model.ex")

        case SclParser.parse_file(scl_path) do
          {:ok, model} ->
            code = """
            defmodule #{module_name} do
              @moduledoc "Generated from #{Path.basename(scl_path)} by `mix iec61850.gen.model`."

              @model #{inspect(model, limit: :infinity, printable_limit: :infinity)}

              @spec model() :: ExIEC61850.IEC61850.Server.Model.IedModel.t()
              def model, do: @model
            end
            """

            File.mkdir_p!(Path.dirname(output_path))
            File.write!(output_path, code)
            Mix.shell().info("Generated #{output_path} (#{module_name})")

          {:error, reason} ->
            Mix.raise("Failed to parse SCL file #{scl_path}: #{inspect(reason)}")
        end

      [] ->
        Mix.raise("Usage: mix iec61850.gen.model <scl_file> [--module Name] [--output path]")
    end
  end
end
