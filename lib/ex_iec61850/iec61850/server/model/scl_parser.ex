defmodule ExIEC61850.IEC61850.Server.Model.SclParser do
  @moduledoc "SCL (`.icd`/`.scd`/`.cid`) XML parser for building IEC 61850 IED models."

  require Record
  alias ExIEC61850.IEC61850.Common.FunctionalConstraint

  alias ExIEC61850.IEC61850.Server.Model.{
    DataAttribute,
    DataObject,
    DataSet,
    DataSetEntry,
    GSEControlBlock,
    IedModel,
    LogicalDevice,
    LogicalNode,
    ReportControlBlock,
    SVControlBlock
  }

  Record.defrecord(:xmlElement, Record.extract(:xmlElement, from_lib: "xmerl/include/xmerl.hrl"))

  Record.defrecord(
    :xmlAttribute,
    Record.extract(:xmlAttribute, from_lib: "xmerl/include/xmerl.hrl")
  )

  def parse_file(path), do: with({:ok, xml} <- File.read(path), do: parse_string(xml))

  def parse_string(xml) when is_binary(xml) do
    {doc, _} = :xmerl_scan.string(String.to_charlist(xml), quiet: true)
    tpl = parse_templates(doc)

    case find_els(doc, :IED) do
      [ied | _] ->
        name = attr(ied, :name, "IED")
        {:ok, %IedModel{name: name, logical_devices: parse_lds(ied, name, tpl)}}

      [] ->
        {:error, :no_ied_element}
    end
  catch
    :exit, r -> {:error, r}
  end

  defp parse_lds(ied, ied_name, tpl) do
    for ap <- find_els(ied, :AccessPoint),
        srv <- find_els(ap, :Server),
        ld <- find_els(srv, :LDevice) do
      inst = attr(ld, :inst, "LD0")
      ld_name = "#{ied_name}#{inst}"
      lns = Enum.map(find_els(ld, :LN0) ++ find_els(ld, :LN), &parse_ln(&1, ld_name, tpl))
      %LogicalDevice{name: inst, ld_name: ld_name, logical_nodes: lns}
    end
  end

  defp parse_ln(ln, ld_name, tpl) do
    ln_name = "#{attr(ln, :prefix, "")}#{attr(ln, :lnClass, "LLN0")}#{attr(ln, :inst, "")}"

    dos =
      case find_els(ln, :DOI) do
        [] ->
          from_tpl(attr(ln, :lnType, ""), tpl)

        dois ->
          Enum.map(dois, fn d ->
            %DataObject{
              name: attr(d, :name, "DO"),
              data_attributes:
                Enum.map(
                  find_els(d, :DAI),
                  &%DataAttribute{
                    name: attr(&1, :name, "val"),
                    fc: :st,
                    type: :visible_string_255
                  }
                )
            }
          end)
      end

    ds =
      Enum.map(find_els(ln, :DataSet), fn d ->
        entries =
          Enum.map(find_els(d, :FCDA), fn f ->
            da = attr(f, :daName, "")

            var =
              "#{attr(f, :ldInst, ld_name)}/#{attr(f, :prefix, "")}#{attr(f, :lnClass, "")}#{attr(f, :lnInst, "")}.#{attr(f, :doName, "")}" <>
                if(da == "", do: "", else: ".#{da}")

            %DataSetEntry{variable_name: var}
          end)

        %DataSet{logical_device_name: ld_name, name: attr(d, :name, "DS"), entries: entries}
      end)

    rcbs =
      Enum.map(
        find_els(ln, :ReportControl),
        &%ReportControlBlock{
          name: attr(&1, :name, "RCB"),
          rpt_id: attr(&1, :rptID, ""),
          data_set_name: attr(&1, :datSet, ""),
          buffered?: attr(&1, :buffered, "false") == "true",
          conf_rev: String.to_integer(attr(&1, :confRev, "1"))
        }
      )

    gcbs =
      Enum.map(
        find_els(ln, :GSEControl),
        &%GSEControlBlock{
          name: attr(&1, :name, "GCB"),
          app_id: attr(&1, :appID, ""),
          data_set_name: attr(&1, :datSet, ""),
          conf_rev: String.to_integer(attr(&1, :confRev, "1"))
        }
      )

    svs =
      Enum.map(
        find_els(ln, :SampledValueControl),
        &%SVControlBlock{
          name: attr(&1, :name, "SVCB"),
          sv_id: attr(&1, :smvID, ""),
          data_set_name: attr(&1, :datSet, ""),
          conf_rev: String.to_integer(attr(&1, :confRev, "1"))
        }
      )

    %LogicalNode{
      name: ln_name,
      data_objects: dos,
      data_sets: ds,
      rcbs: rcbs,
      gcbs: gcbs,
      sv_cbs: svs
    }
  end

  defp parse_templates(doc) do
    case find_els(doc, :DataTypeTemplates) do
      [dtt | _] ->
        lnts =
          for l <- find_els(dtt, :LNodeType),
              into: %{},
              do:
                {attr(l, :id, ""),
                 Enum.map(find_els(l, :DO), &{attr(&1, :name, ""), attr(&1, :type, "")})}

        dots =
          for d <- find_els(dtt, :DOType),
              into: %{},
              do:
                {attr(d, :id, ""),
                 Enum.map(
                   find_els(d, :DA),
                   &%{
                     name: attr(&1, :name, ""),
                     fc: FunctionalConstraint.from_string(attr(&1, :fc, "ST")),
                     btype: btype(attr(&1, :bType, "BOOLEAN"))
                   }
                 )}

        %{lnts: lnts, dots: dots}

      [] ->
        %{lnts: %{}, dots: %{}}
    end
  end

  defp from_tpl(id, %{lnts: lnts, dots: dots}) do
    lnts
    |> Map.get(id, [])
    |> Enum.map(fn {dn, dt} ->
      %DataObject{
        name: dn,
        data_attributes:
          Enum.map(
            Map.get(dots, dt, []),
            &%DataAttribute{name: &1.name, fc: &1.fc, type: &1.btype}
          )
      }
    end)
  end

  defp btype("BOOLEAN"), do: :boolean
  defp btype("INT32"), do: :int32
  defp btype("FLOAT32"), do: :float32
  defp btype("Enum"), do: :enumerated
  defp btype("Quality"), do: :quality
  defp btype("Timestamp"), do: :timestamp
  defp btype(_), do: :visible_string_255

  defp find_els(el, tag),
    do:
      el
      |> xmlElement(:content)
      |> Enum.filter(&(Record.is_record(&1, :xmlElement) and xmlElement(&1, :name) == tag))

  defp attr(el, key, def_v),
    do:
      case(Enum.find(xmlElement(el, :attributes), &(xmlAttribute(&1, :name) == key)),
        do: (
          nil -> def_v
          a -> List.to_string(xmlAttribute(a, :value))
        )
      )
end
