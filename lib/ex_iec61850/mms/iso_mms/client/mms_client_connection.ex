defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientConnection do
  @moduledoc """
  MMS Client Connection `GenServer`.
  Delegates transport/ISO handshake to `IsoClientConnection` and PDU codecs to `MmsClient*` modules.
  """

  use GenServer

  alias ExIEC61850.Mms.Asn1.BerDecode
  alias ExIEC61850.Mms.IsoClient.IsoClientConnection
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters

  alias ExIEC61850.Mms.IsoMms.Client.{
    MmsClientFiles,
    MmsClientGetNamelist,
    MmsClientGetVarAccess,
    MmsClientIdentify,
    MmsClientInitiate,
    MmsClientJournals,
    MmsClientNamedVariableList,
    MmsClientRead,
    MmsClientStatus,
    MmsClientWrite
  }

  alias ExIEC61850.Mms.IsoMms.Common.{MmsCommonMsg, MmsValue}
  alias ExIEC61850.Telemetry

  defstruct [
    :iso,
    :params,
    :report_handler,
    :closed_handler,
    state: :closed,
    invoke_id: 1,
    pending: %{},
    connect_timeout: 10_000
  ]

  def create(opts \\ []), do: GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))
  def start_link(opts \\ []), do: create(opts)
  def connect(pid, host, port \\ 102), do: GenServer.call(pid, {:connect, host, port}, 15_000)
  def close(pid), do: GenServer.call(pid, :close)
  def get_state(pid), do: GenServer.call(pid, :get_state)

  def set_report_handler(pid, fun) when is_function(fun, 1),
    do: GenServer.call(pid, {:set_report_handler, fun})

  def set_connection_closed_handler(pid, handler)
      when is_function(handler, 1) or is_tuple(handler) or is_nil(handler),
      do: GenServer.call(pid, {:set_closed_handler, handler})

  def identify(pid), do: call_svc(pid, :identify, &MmsClientIdentify.encode_request/1)

  def get_vmd_status(pid, ext? \\ false),
    do: call_svc(pid, :status, &MmsClientStatus.encode_request(&1, ext?))

  def get_name_list(pid, obj_class, scope, continue_after \\ nil) do
    case call_svc(
           pid,
           :get_name_list,
           &MmsClientGetNamelist.encode_request(&1, obj_class, scope, continue_after)
         ) do
      {:ok, %{names: names, more_follows: false}} ->
        {:ok, names}

      {:ok, %{names: names, more_follows: true}} ->
        case get_name_list(pid, obj_class, scope, List.last(names)) do
          {:ok, more} -> {:ok, names ++ more}
          err -> err
        end

      err ->
        err
    end
  end

  def read_value(pid, dom, item) do
    case read_multiple_variables(pid, [{dom, item}]) do
      {:ok, [{:ok, v}]} -> {:ok, v}
      {:ok, [{:error, code}]} -> {:error, code}
      err -> err
    end
  end

  def read_multiple_variables(pid, vars) do
    case call_svc(pid, :read, &MmsClientRead.encode_read_variables(&1, vars)) do
      {:ok, %{results: results}} -> {:ok, results}
      err -> err
    end
  end

  def read_variable_list_values(pid, dom, list_name) do
    case call_svc(pid, :read, &MmsClientRead.encode_read_variable_list(&1, dom, list_name)) do
      {:ok, %{results: results}} -> {:ok, results}
      err -> err
    end
  end

  def write_value(pid, dom, item, %MmsValue{} = value) do
    case write_multiple_variables(pid, [{dom, item}], [value]) do
      {:ok, [:ok]} -> :ok
      {:ok, [{:error, code}]} -> {:error, code}
      err -> err
    end
  end

  def write_multiple_variables(pid, vars, values) do
    case call_svc(pid, :write, &MmsClientWrite.encode_write_variables(&1, vars, values)) do
      {:ok, %{results: results}} -> {:ok, results}
      err -> err
    end
  end

  def get_variable_access_attributes(pid, dom, item) do
    case call_svc(pid, :get_var_access, &MmsClientGetVarAccess.encode_request(&1, dom, item)) do
      {:ok, %{type_spec: spec}} -> {:ok, spec}
      err -> err
    end
  end

  def define_named_variable_list(pid, dom, name, vars) do
    case call_svc(
           pid,
           :define_nvl,
           &MmsClientNamedVariableList.encode_define(&1, dom, name, vars)
         ) do
      {:ok, _} -> :ok
      err -> err
    end
  end

  def get_named_variable_list_attributes(pid, dom, name) do
    call_svc(
      pid,
      :get_nvl_attrs,
      &MmsClientNamedVariableList.encode_get_attributes(&1, dom, name)
    )
  end

  def delete_named_variable_list(pid, dom, name) do
    case call_svc(pid, :delete_nvl, &MmsClientNamedVariableList.encode_delete(&1, dom, name)) do
      {:ok, _} -> :ok
      err -> err
    end
  end

  def file_open(pid, filename, pos \\ 0),
    do: call_svc(pid, :file_open, &MmsClientFiles.encode_file_open(&1, filename, pos))

  def file_read(pid, frsm_id),
    do: call_svc(pid, :file_read, &MmsClientFiles.encode_file_read(&1, frsm_id))

  def file_close(pid, frsm_id),
    do:
      with(
        {:ok, _} <- call_svc(pid, :file_close, &MmsClientFiles.encode_file_close(&1, frsm_id)),
        do: :ok
      )

  def file_delete(pid, filename),
    do:
      with(
        {:ok, _} <- call_svc(pid, :file_delete, &MmsClientFiles.encode_file_delete(&1, filename)),
        do: :ok
      )

  def file_directory(pid, path \\ ""),
    do: call_svc(pid, :file_directory, &MmsClientFiles.encode_file_directory(&1, path))

  def obtain_file(pid, src, dst),
    do:
      with(
        {:ok, _} <- call_svc(pid, :obtain_file, &MmsClientFiles.encode_obtain_file(&1, src, dst)),
        do: :ok
      )

  def read_journal(pid, dom, log_name, opts \\ %{}),
    do:
      call_svc(
        pid,
        :read_journal,
        &MmsClientJournals.encode_read_journal(&1, dom, log_name, opts)
      )

  defp call_svc(pid, svc, encoder_fn),
    do: GenServer.call(pid, {:request, svc, encoder_fn}, 10_000)

  @impl true
  def init(opts),
    do: {:ok, %__MODULE__{params: Keyword.get(opts, :params, %IsoConnectionParameters{})}}

  @impl true
  def handle_call({:connect, host, port}, _from, state) do
    params = %{state.params | hostname: host, tcp_port: port}

    with {:ok, iso, mms_init_resp} <-
           IsoClientConnection.connect(
             params,
             MmsClientInitiate.encode_request(),
             state.connect_timeout
           ),
         {:ok, :initiate_response} <- MmsClientInitiate.decode_response(mms_init_resp) do
      {:reply, :ok, %{state | iso: iso, params: params, state: :connected}}
    else
      {:error, reason} -> {:reply, {:error, reason}, %{state | state: :closed}}
    end
  end

  def handle_call(:close, _from, %{iso: nil} = state),
    do: {:reply, :ok, %{state | state: :closed}}

  def handle_call(:close, _from, state) do
    IsoClientConnection.close(state.iso)
    {:reply, :ok, %{state | iso: nil, state: :closed, pending: %{}}}
  end

  def handle_call(:get_state, _from, state), do: {:reply, state.state, state}

  def handle_call({:set_report_handler, fun}, _from, state),
    do: {:reply, :ok, %{state | report_handler: fun}}

  def handle_call({:set_closed_handler, fun}, _from, state),
    do: {:reply, :ok, %{state | closed_handler: fun}}

  def handle_call({:request, _, _}, _from, %{state: s} = state) when s != :connected,
    do: {:reply, {:error, :not_connected}, state}

  def handle_call({:request, svc, encoder_fn}, from, state) do
    inv_id = state.invoke_id
    pdu = encoder_fn.(inv_id)

    case IsoClientConnection.send_mms_payload(state.iso, pdu) do
      :ok ->
        Telemetry.execute([:ex_iec61850, :mms, :pdu, :sent], %{bytes: byte_size(pdu)}, %{
          service: svc,
          invoke_id: inv_id
        })

        {:noreply,
         %{state | invoke_id: inv_id + 1, pending: Map.put(state.pending, inv_id, from)}}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  @impl true
  def handle_info({tag, sock, data}, %{iso: %{socket: sock}} = state) when tag in [:tcp, :ssl] do
    {new_iso, mms_pdus} = IsoClientConnection.feed_bytes(state.iso, data)
    new_state = Enum.reduce(mms_pdus, %{state | iso: new_iso}, &handle_mms_pdu/2)
    {:noreply, new_state}
  end

  def handle_info({closed_tag, sock}, %{iso: %{socket: sock}} = state)
      when closed_tag in [:tcp_closed, :ssl_closed] do
    notify_closed(state, :connection_lost)
    {:noreply, %{state | iso: nil, state: :closed, pending: %{}}}
  end

  def handle_info({err_tag, sock, reason}, %{iso: %{socket: sock}} = state)
      when err_tag in [:tcp_error, :ssl_error] do
    notify_closed(state, reason)
    {:noreply, %{state | iso: nil, state: :closed, pending: %{}}}
  end

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  defp notify_closed(state, reason) do
    Enum.each(state.pending, fn {_id, from} -> GenServer.reply(from, {:error, reason}) end)

    Telemetry.execute([:ex_iec61850, :client, :connection, :closed], %{count: 1}, %{
      reason: reason
    })

    case state.closed_handler do
      {mod, fun, extra} -> apply(mod, fun, [reason | extra])
      fun when is_function(fun, 1) -> fun.(reason)
      _ -> :ok
    end
  end

  defp handle_mms_pdu(mms_bin, state) do
    with {:ok, %{class: :context_specific, tag: pdu_tag, value: body}, _} <-
           BerDecode.decode_tlv(mms_bin) do
      Telemetry.execute([:ex_iec61850, :mms, :pdu, :received], %{bytes: byte_size(mms_bin)}, %{
        pdu_tag: pdu_tag
      })

      case pdu_tag do
        1 -> handle_confirmed_response(body, state)
        2 -> handle_confirmed_error(body, state)
        3 -> handle_unconfirmed(body, state)
        _ -> state
      end
    else
      _ -> state
    end
  end

  defp handle_confirmed_response(body, state) do
    with {:ok, %{tag: 2, value: inv_bytes}, rest} <- BerDecode.decode_tlv(body),
         {:ok, %{tag: svc_tag, value: svc_body}, _} <- BerDecode.decode_tlv(rest) do
      inv_id = BerDecode.decode_unsigned(inv_bytes)
      result = decode_service_resp(svc_tag, svc_body)

      case Map.pop(state.pending, inv_id) do
        {nil, pending} ->
          %{state | pending: pending}

        {from, pending} ->
          GenServer.reply(from, {:ok, result})
          %{state | pending: pending}
      end
    else
      _ -> state
    end
  end

  defp handle_confirmed_error(body, state) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: inv_bytes} <- Enum.find(items, &(&1.tag == 0)) do
      inv_id = BerDecode.decode_unsigned(inv_bytes)

      case Map.pop(state.pending, inv_id) do
        {nil, pending} ->
          %{state | pending: pending}

        {from, pending} ->
          GenServer.reply(from, {:error, :confirmed_error})
          %{state | pending: pending}
      end
    else
      _ -> state
    end
  end

  defp handle_unconfirmed(body, state) do
    with {:ok, %{tag: 0, value: info_body}, _} <- BerDecode.decode_tlv(body),
         {:ok, items} <- BerDecode.decode_all(info_body),
         %{value: res_bytes} <- Enum.find(items, &(&1.class == :context_specific and &1.tag == 0)) do
      vals = MmsCommonMsg.decode_access_results(res_bytes)
      if is_function(state.report_handler, 1), do: state.report_handler.(vals)
    end

    state
  end

  defp decode_service_resp(0, b), do: MmsClientStatus.decode_response(b)
  defp decode_service_resp(1, b), do: MmsClientGetNamelist.decode_response(b)
  defp decode_service_resp(2, b), do: MmsClientIdentify.decode_response(b)
  defp decode_service_resp(4, b), do: MmsClientRead.decode_response(b)
  defp decode_service_resp(5, b), do: MmsClientWrite.decode_response(b)
  defp decode_service_resp(6, b), do: MmsClientGetVarAccess.decode_response(b)

  defp decode_service_resp(12, b),
    do: MmsClientNamedVariableList.decode_get_attributes_response(b)

  defp decode_service_resp(65, b), do: MmsClientJournals.decode_read_journal(b)
  defp decode_service_resp(72, b), do: MmsClientFiles.decode_file_open(b)
  defp decode_service_resp(73, b), do: MmsClientFiles.decode_file_read(b)
  defp decode_service_resp(77, b), do: MmsClientFiles.decode_file_directory(b)
  defp decode_service_resp(_, _), do: %{}
end
