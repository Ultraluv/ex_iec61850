defmodule ExIEC61850.IEC61850.Server.MmsMapping.MmsSv do
  @moduledoc "IEC 61850 server Sampled Values control block mapping."

  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  def read_svcb(model, dom, item) do
    sv_name = item |> String.split("$") |> Enum.at(2)

    svcb =
      model.logical_devices
      |> Enum.filter(&((&1.ld_name || &1.name) == dom))
      |> Enum.flat_map(& &1.logical_nodes)
      |> Enum.flat_map(& &1.sv_cbs)
      |> Enum.find(&(&1.name == sv_name))

    case svcb do
      nil ->
        {:error, 10}

      s ->
        {:ok,
         MmsValue.new_structure([
           MmsValue.new_boolean(false),
           MmsValue.new_visible_string(s.sv_id || ""),
           MmsValue.new_visible_string(s.data_set_name || ""),
           MmsValue.new_unsigned(s.conf_rev),
           MmsValue.new_unsigned(s.smp_rate)
         ])}
    end
  end
end
