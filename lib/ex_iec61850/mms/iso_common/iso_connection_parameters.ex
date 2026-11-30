defmodule ExIEC61850.Mms.IsoCommon.IsoConnectionParameters do
  @moduledoc "Connection parameters for ISO/MMS TCP, TLS, selector addressing, and ACSE authentication."

  @type auth_mechanism :: :none | :password | :certificate | :tls

  defstruct hostname: "localhost",
            tcp_port: 102,
            auth_mechanism: :none,
            password: nil,
            tls_options: nil,
            local_ap_title: [1, 1, 1, 999, 1],
            remote_ap_title: [1, 1, 1, 999],
            local_ae_qualifier: 12,
            remote_ae_qualifier: 12,
            local_psel: <<0x00, 0x00, 0x00, 0x01>>,
            remote_psel: <<0x00, 0x00, 0x00, 0x01>>,
            local_ssel: <<0x00, 0x01>>,
            remote_ssel: <<0x00, 0x01>>,
            local_tsel: <<0x00, 0x01>>,
            remote_tsel: <<0x00, 0x01>>

  @type t :: %__MODULE__{}
end
