defmodule Mix.Tasks.Iec61850.Gen.Config do
  @shortdoc "Generates an IEC 61850 .cfg model file from an SCL (.icd/.scd/.cid) file"
  @moduledoc """
  Generates an IEC 61850 `.cfg` model file from an SCL file.

  ## Usage

      mix iec61850.gen.config tools/model_generator/sample_model.icd --output model.cfg
  """

  use Mix.Task

  alias ExIEC61850.IEC61850.Common.FunctionalConstraint
  alias ExIEC61850.IEC61850.Server.Model.SclParser

  @impl Mix.Task
  def run(args) do
    {opts, positional, _} = OptionParser.parse(args, strict: [output: :string])

    case positional do
      [scl_path | _] ->
        output_path = Keyword.get(opts, :output, "model.cfg")

        case SclParser.parse_file(scl_path) do
          {:ok, model} ->
            cfg = render_cfg(model)
            File.mkdir_p!(Path.dirname(output_path))
            File.write!(output_path, cfg)
            Mix.shell().info("Generated #{output_path}")

          {:error, reason} ->
            Mix.raise("Failed to parse SCL file #{scl_path}: #{inspect(reason)}")
        end

      [] ->
        Mix.raise("Usage: mix iec61850.gen.config <scl_file> [--output model.cfg]")
    end
  end

  defp render_cfg(model) do
    lds =
      Enum.map_join(model.logical_devices, "\n", fn ld ->
        lns =
          Enum.map_join(ld.logical_nodes, "\n", fn ln ->
            dos =
              Enum.map_join(ln.data_objects, "\n", fn dobj ->
                das =
                  Enum.map_join(dobj.data_attributes, "\n", fn da ->
                    "        DA(#{da.name} #{da.element_count} #{type_to_int(da.type)} #{FunctionalConstraint.to_int(da.fc)} #{da.trg_ops || 0} #{da.s_addr || 0});"
                  end)

                "      DO(#{dobj.name} #{dobj.element_count}){\n#{das}\n      }"
              end)

            "    LN(#{ln.name}){\n#{dos}\n    }"
          end)

        "  LD(#{ld.name}){\n#{lns}\n  }"
      end)

    "MODEL(#{model.name}){\n#{lds}\n}\n"
  end

  defp type_to_int(:boolean), do: 0
  defp type_to_int(:int8), do: 1
  defp type_to_int(:int16), do: 2
  defp type_to_int(:int32), do: 3
  defp type_to_int(:int64), do: 4
  defp type_to_int(:int128), do: 5
  defp type_to_int(:int8u), do: 6
  defp type_to_int(:int16u), do: 7
  defp type_to_int(:int32u), do: 8
  defp type_to_int(:float32), do: 9
  defp type_to_int(:float64), do: 10
  defp type_to_int(:enumerated), do: 11
  defp type_to_int(:codedenum), do: 12
  defp type_to_int(:timestamp), do: 22
  defp type_to_int(:quality), do: 23
  defp type_to_int(_), do: 19
end
