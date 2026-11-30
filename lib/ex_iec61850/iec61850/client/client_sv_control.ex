defmodule ExIEC61850.IEC61850.Client.ClientSvControl do
  @moduledoc "IEC 61850 client Sampled Values Control Block (SvCB) reader and writer."

  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defstruct [:object_reference, sv_ena: false, sv_id: "", dat_set: "", conf_rev: 1, smp_rate: 80]
  @type t :: %__MODULE__{}

  def get_svcb_values(conn, svcb_ref, fc \\ :ms) do
    with {:ok, %MmsValue{type: :structure, value: items}} <-
           IedConnection.read_object(conn, svcb_ref, fc) do
      {:ok,
       %__MODULE__{
         object_reference: svcb_ref,
         sv_ena: val_at(items, 0, false),
         sv_id: val_at(items, 1, ""),
         dat_set: val_at(items, 2, ""),
         conf_rev: val_at(items, 3, 1),
         smp_rate: val_at(items, 4, 80)
       }}
    end
  end

  def set_sv_ena(conn, svcb_ref, ena, fc \\ :ms) when is_boolean(ena),
    do: IedConnection.write_boolean_value(conn, "#{svcb_ref}.SvEna", fc, ena)

  defp val_at(items, idx, default) do
    case Enum.at(items, idx) do
      %MmsValue{value: v} -> v
      _ -> default
    end
  end
end
