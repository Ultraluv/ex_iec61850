defmodule ExIEC61850.IEC61850.Server.Model.ConfigFileParser do
  @moduledoc "Parser for `.cfg` IEC 61850 static model configuration files."

  alias ExIEC61850.IEC61850.Common.FunctionalConstraint

  alias ExIEC61850.IEC61850.Server.Model.{
    DataAttribute,
    DataObject,
    IedModel,
    LogicalDevice,
    LogicalNode
  }

  def create_model_from_config_file(path),
    do: with({:ok, content} <- File.read(path), do: parse_string(content))

  def parse_string(content) when is_binary(content) do
    lines =
      content
      |> String.split(~r/\r?\n/)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))

    state = %{
      model: %IedModel{name: "TEMPLATE"},
      current_ld: nil,
      current_ln: nil,
      current_do: nil
    }

    {:ok, lines |> Enum.reduce(state, &parse_line/2) |> finalize()}
  end

  defp parse_line("MODEL(" <> r, s), do: %{s | model: %{s.model | name: trim_hdr(r)}}

  defp parse_line("LD(" <> r, s) do
    s = s |> flush_do() |> flush_ln()
    n = trim_hdr(r)
    %{s | current_ld: %LogicalDevice{name: n, ld_name: "#{s.model.name}#{n}"}}
  end

  defp parse_line("LN(" <> r, s),
    do: %{(s |> flush_do() |> flush_ln()) | current_ln: %LogicalNode{name: trim_hdr(r)}}

  defp parse_line("DO(" <> r, s) do
    [n | _] = r |> trim_hdr() |> String.split()
    %{flush_do(s) | current_do: %DataObject{name: n}}
  end

  defp parse_line("DA(" <> r, %{current_do: %DataObject{} = dobj} = s) do
    case r |> String.trim_trailing(";") |> String.trim_trailing(")") |> String.split() do
      [n, _c, t, fc | _] ->
        %{
          s
          | current_do: %{
              dobj
              | data_attributes:
                  dobj.data_attributes ++
                    [
                      %DataAttribute{
                        name: n,
                        type: parse_t(t),
                        fc: FunctionalConstraint.from_int(String.to_integer(fc))
                      }
                    ]
            }
        }

      _ ->
        s
    end
  end

  defp parse_line("}", s) do
    cond do
      s.current_do != nil -> flush_do(s)
      s.current_ln != nil -> flush_ln(s)
      s.current_ld != nil -> flush_ld(s)
      true -> s
    end
  end

  defp parse_line(_, s), do: s

  defp trim_hdr(r),
    do:
      r
      |> String.trim()
      |> String.trim_trailing("{")
      |> String.trim()
      |> String.trim_trailing(")")
      |> String.trim()

  defp flush_do(%{current_do: nil} = s), do: s

  defp flush_do(%{current_do: d, current_ln: %LogicalNode{} = ln} = s),
    do: %{s | current_ln: %{ln | data_objects: ln.data_objects ++ [d]}, current_do: nil}

  defp flush_do(s), do: %{s | current_do: nil}
  defp flush_ln(%{current_ln: nil} = s), do: s

  defp flush_ln(%{current_ln: ln, current_ld: %LogicalDevice{} = ld} = s),
    do: %{s | current_ld: %{ld | logical_nodes: ld.logical_nodes ++ [ln]}, current_ln: nil}

  defp flush_ln(s), do: %{s | current_ln: nil}
  defp flush_ld(%{current_ld: nil} = s), do: s

  defp flush_ld(%{current_ld: ld, model: m} = s),
    do: %{s | model: %{m | logical_devices: m.logical_devices ++ [ld]}, current_ld: nil}

  defp finalize(s), do: s |> flush_do() |> flush_ln() |> flush_ld() |> Map.fetch!(:model)

  defp parse_t("0"), do: :boolean
  defp parse_t("3"), do: :int32
  defp parse_t("9"), do: :float32
  defp parse_t("11"), do: :enumerated
  defp parse_t("22"), do: :timestamp
  defp parse_t("23"), do: :quality
  defp parse_t(_), do: :visible_string_255
end
