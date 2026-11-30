defmodule ExIEC61850.Config do
  @moduledoc """
  Runtime stack configuration accessors and consistency validation.
  """

  @defaults %{
    debug: false,
    debug_socket: false,
    debug_cotp: false,
    debug_iso_server: false,
    debug_iso_client: false,
    debug_ied_server: true,
    debug_ied_client: false,
    debug_mms_client: false,
    debug_mms_server: false,
    debug_goose_subscriber: false,
    debug_goose_publisher: false,
    debug_sv_subscriber: false,
    debug_sv_publisher: false,
    debug_hal_ethernet: false,
    mms_minimum_pdu_size: 128,
    mms_maximum_pdu_size: 65_000,
    mms_single_threaded: false,
    mms_support_tls: true,
    mms_threadless_stack: false,
    maximum_tcp_client_connections: 100,
    activate_tcp_keepalive: true,
    tcp_keepalive_idle: 5,
    tcp_keepalive_interval: 2,
    tcp_keepalive_cnt: 2,
    cotp_max_tpdu_size: 8192,
    default_max_serv_outstanding_calling: 5,
    default_max_serv_outstanding_called: 5,
    ethernet_interface_id: "eth0",
    include_goose_support: true,
    iec61850_sampled_values_support: true,
    iec61850_edition_1: false,
    goose_stable_state_transmission_interval: 5000,
    goose_event_retransmission_interval: 500,
    goose_event_retransmission_count: 2,
    goose_goid_writable: false,
    goose_datset_writable: false,
    goose_confrev_writable: false,
    goose_ndscom_writable: false,
    goose_dstaddress_writable: false,
    goose_mintime_writable: false,
    goose_maxtime_writable: false,
    goose_fixedoffs_writable: false,
    goose_default_priority: 4,
    goose_default_vlan_id: 0,
    goose_default_appid: 0x1000,
    goose_default_dst_address: <<0x01, 0x0C, 0xCD, 0x01, 0x00, 0x01>>,
    iec61850_control_service: true,
    control_default_sbo_timeout: 15_000,
    iec61850_report_service: true,
    iec61850_brcb_with_resvtms: true,
    iec61850_rcb_allow_only_preconfigured_client: false,
    reporting_default_report_buffer_size: 65_536,
    iec61850_setting_groups: true,
    iec61850_sg_resvtms: 300,
    iec61850_log_service: true,
    iec61850_service_tracking: true,
    iec61850_support_user_read_access_control: true,
    iec61850_support_server_identity: true,
    iec61850_force_memory_alignment: true,
    iec61850_r_goose: false,
    iec61850_r_smv: false,
    iec61850_l2_goose: true,
    iec61850_l2_smv: true,
    iec61850_sntp_client: false,
    default_mms_vendor_name: "ExIEC61850",
    default_mms_model_name: "ExIED",
    default_mms_revision: "0.1.0",
    virtual_filestore_basepath: "./vmd-filestore/",
    mms_max_number_of_open_files_per_connection: 5,
    mms_max_number_of_domain_specific_data_sets: 10,
    mms_max_number_of_association_specific_data_sets: 10,
    mms_max_number_of_vmd_specific_data_sets: 10,
    mms_max_number_of_data_set_members: 100,
    mms_server_max_get_file_tasks: 5,
    mms_server_request_timeout_ms: 2000,
    mms_read_service: true,
    mms_write_service: true,
    mms_get_name_list: true,
    mms_journal_service: true,
    mms_get_variable_access_attributes: true,
    mms_data_set_service: true,
    mms_dynamic_data_sets: true,
    mms_get_data_set_attributes: true,
    mms_status_service: true,
    mms_identify_service: true,
    mms_file_service: true,
    mms_obtain_file_service: true,
    mms_delete_file_service: true,
    mms_rename_file_service: false,
    mms_support_flatted_name_space: true,
    mms_sort_name_list: true,
    mms_raw_message_logging: true,
    set_filestore_basepath_at_runtime: true,
    mms_server_config_services_at_runtime: true,
    connect_timeout_ms: 10_000,
    request_timeout_ms: 5_000,
    telemetry_log_level: :debug
  }

  @spec get(atom()) :: term()
  def get(key) when is_map_key(@defaults, key) do
    Application.get_env(:ex_iec61850, key, Map.fetch!(@defaults, key))
  end

  @spec all() :: map()
  def all do
    Map.new(@defaults, fn {k, v} -> {k, Application.get_env(:ex_iec61850, k, v)} end)
  end

  @doc """
  Validates stack configuration consistency.
  """
  @spec validate!() :: :ok
  def validate! do
    if get(:default_max_serv_outstanding_calling) < 1 do
      raise ArgumentError, "default_max_serv_outstanding_calling must be greater than 0"
    end

    if get(:default_max_serv_outstanding_called) < 1 do
      raise ArgumentError, "default_max_serv_outstanding_called must be greater than 0"
    end

    if get(:iec61850_log_service) and not get(:mms_journal_service) do
      raise ArgumentError, "iec61850_log_service requires mms_journal_service"
    end

    if get(:iec61850_control_service) and not get(:mms_write_service) do
      raise ArgumentError, "iec61850_control_service requires mms_write_service"
    end

    if get(:mms_obtain_file_service) and not get(:mms_file_service) do
      raise ArgumentError, "mms_obtain_file_service requires mms_file_service"
    end

    :ok
  end
end
