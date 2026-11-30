defmodule ExIEC61850.IEC61850.Client.ClientDataSet do
  @moduledoc "IEC 61850 client DataSet container."
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  defstruct [:reference, :values]
  @type t :: %__MODULE__{}

  def get_reference(%__MODULE__{reference: ref}), do: ref
  def get_values(%__MODULE__{values: vals}), do: vals

  def get_data_set_size(%__MODULE__{values: %MmsValue{type: :array, value: items}}),
    do: length(items)

  def get_data_set_size(_), do: 0
end
