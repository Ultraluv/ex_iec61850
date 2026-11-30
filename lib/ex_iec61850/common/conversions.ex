defmodule ExIEC61850.Common.Conversions do
  @moduledoc "Binary and integer conversion helpers for IEC 61850 data types."

  @spec bytes_to_hex(binary()) :: String.t()
  def bytes_to_hex(bin) when is_binary(bin), do: Base.encode16(bin, case: :lower)

  @spec hex_to_bytes(String.t()) :: {:ok, binary()} | :error
  def hex_to_bytes(hex) when is_binary(hex), do: Base.decode16(hex, case: :mixed)
end
