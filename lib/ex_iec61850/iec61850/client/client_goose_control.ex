defmodule ExIEC61850.IEC61850.Client.ClientGooseControl do
  @moduledoc "IEC 61850 client GOOSE Control Block (GoCB) reader and writer."

  alias ExIEC61850.IEC61850.Client.IedConnection
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defstruct [
    :object_reference,
    go_ena: false,
    go_id: "",
    dat_set: "",
    conf_rev: 1,
    nds_com: false
  ]

  @type t :: %__MODULE__{}

  def get_gocb_values(conn, gocb_ref) do
    with {:ok, %MmsValue{type: :structure, value: items}} <-
           IedConnection.read_object(conn, gocb_ref, :go) do
      {:ok,
       %__MODULE__{
         object_reference: gocb_ref,
         go_ena: val_at(items, 0, false),
         go_id: val_at(items, 1, ""),
         dat_set: val_at(items, 2, ""),
         conf_rev: val_at(items, 3, 1),
         nds_com: val_at(items, 4, false)
       }}
    end
  end

  def set_go_ena(conn, gocb_ref, ena) when is_boolean(ena),
    do: IedConnection.write_boolean_value(conn, "#{gocb_ref}.GoEna", :go, ena)

  defp val_at(items, idx, default) do
    case Enum.at(items, idx) do
      %MmsValue{value: v} -> v
      _ -> default
    end
  end
end
