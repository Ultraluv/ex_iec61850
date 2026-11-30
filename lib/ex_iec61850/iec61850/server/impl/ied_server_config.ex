defmodule ExIEC61850.IEC61850.Server.Impl.IedServerConfig do
  @moduledoc "Configuration struct for `ExIEC61850.IEC61850.Server.Impl.IedServer`."

  defstruct report_buffer_size: 65_536,
            report_buffer_size_urcb: 65_536,
            file_service_base_path: "./vmd-filestore/",
            enable_file_service: true,
            enable_dynamic_data_set_service: true,
            max_mms_connections: 100,
            enable_log_service: true,
            edition: :edition_2,
            tls_options: nil,
            authenticator: nil

  @type t :: %__MODULE__{}

  def create(opts \\ []), do: struct(__MODULE__, opts)
end
