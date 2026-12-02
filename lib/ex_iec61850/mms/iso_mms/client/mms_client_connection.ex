defmodule ExIEC61850.Mms.IsoMms.Client.MmsClientConnection do
  @moduledoc """
  MMS Client Connection `GenServer`.
  Delegates transport/ISO handshake to `IsoClientConnection` and PDU codecs to `MmsClient*` modules.
  """

  use GenServer

  alias ExIEC61850.IEC61850.Client.ClientReport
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

  @request_timeout 10_000
  @late_response_limit 1024

  defstruct [
    :iso,
    :params,
    :report_handler,
    :closed_handler,
    :session_id,
    timed_out: MapSet.new(),
    report_handlers: %{},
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

  @doc false
  def get_connection_metadata(pid), do: GenServer.call(pid, :connection_metadata)

  def set_report_handler(pid, fun) when is_function(fun, 1),
    do: GenServer.call(pid, {:set_report_handler, fun})

  def register_report_handler(pid, rpt_id, rcb_ref, handler),
    do: GenServer.call(pid, {:register_report_handler, rpt_id, rcb_ref, handler})

  def unregister_report_handler(pid, rcb_ref),
    do: GenServer.call(pid, {:unregister_report_handler, rcb_ref})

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
    do:
      GenServer.call(
        pid,
        {:request, svc, encoder_fn, System.monotonic_time(:millisecond) + @request_timeout},
        @request_timeout + 5_000
      )

  @impl true
  def init(opts),
    do: {:ok, %__MODULE__{params: Keyword.get(opts, :params, %IsoConnectionParameters{})}}

  @impl true
  def handle_call({:connect, host, port}, _from, state) do
    state = if state.iso, do: disconnect(state, :replaced), else: state
    params = %{state.params | hostname: host, tcp_port: port}
    state = %{state | params: params, session_id: make_ref()}
    started = System.monotonic_time()

    result =
      case IsoClientConnection.connect_with_stage(
             params,
             MmsClientInitiate.encode_request(),
             state.connect_timeout
           ) do
        {:ok, iso, response} ->
          case MmsClientInitiate.decode_response(response) do
            {:ok, :initiate_response} ->
              {:ok, iso}

            {:error, reason} ->
              IsoClientConnection.close(iso)
              {:error, :mms_initiate, reason}
          end

        error ->
          error
      end

    {reply, state, outcome} =
      case result do
        {:ok, iso} ->
          {:ok, %{state | iso: iso, state: :connected}, %{result: :ok, stage: :associated}}

        {:error, stage, reason} ->
          {{:error, reason}, state, %{result: :error, stage: stage, reason: reason}}
      end

    Telemetry.execute(
      [:ex_iec61850, :client, :connection, :attempt],
      %{duration: System.monotonic_time() - started},
      Map.merge(connection_metadata(state), outcome)
    )

    {:reply, reply, state}
  end

  def handle_call(:close, _from, state), do: {:reply, :ok, disconnect(state, :local_close)}

  def handle_call(:get_state, _from, state), do: {:reply, state.state, state}

  def handle_call({:set_report_handler, fun}, _from, state),
    do: {:reply, :ok, %{state | report_handler: fun}}

  def handle_call({:register_report_handler, id, ref, handler}, _from, state) do
    {result, handlers} =
      case Map.get(state.report_handlers, id) do
        {other, _} when other != ref ->
          {{:error, :report_id_conflict}, state.report_handlers}

        _ ->
          handlers = remove_report_handler(state.report_handlers, ref)
          {:ok, Map.put(handlers, id, {ref, handler})}
      end

    rcb_event(state, %{operation: :register, rcb_reference: ref, rpt_id: id}, result)
    {:reply, result, %{state | report_handlers: handlers}}
  end

  def handle_call({:unregister_report_handler, ref}, _from, state) do
    rcb_event(state, %{operation: :unregister, rcb_reference: ref}, :ok)
    {:reply, :ok, %{state | report_handlers: remove_report_handler(state.report_handlers, ref)}}
  end

  def handle_call({:set_closed_handler, fun}, _from, state),
    do: {:reply, :ok, %{state | closed_handler: fun}}

  def handle_call(:connection_metadata, _from, state),
    do: {:reply, connection_metadata(state), state}

  def handle_call({:request, svc, encoder_fn, deadline}, from, state) do
    request = %{from: from, service: svc, started: System.monotonic_time()}
    remaining = deadline - System.monotonic_time(:millisecond)

    cond do
      state.state != :connected ->
        request_stop(state, nil, request, :not_connected, %{reason: :not_connected})
        {:reply, {:error, :not_connected}, state}

      remaining <= 0 ->
        request_stop(state, nil, request, :timeout, %{reason: :timeout})
        {:reply, {:error, :timeout}, state}

      true ->
        send_request(state, encoder_fn, request, remaining)
    end
  end

  defp send_request(state, encoder_fn, request, remaining) do
    inv_id = state.invoke_id
    state = %{state | invoke_id: inv_id + 1}
    pdu = encoder_fn.(inv_id)
    timer = Process.send_after(self(), {:request_timeout, inv_id}, remaining)

    case IsoClientConnection.send_mms_payload(state.iso, pdu) do
      :ok ->
        Telemetry.execute(
          [:ex_iec61850, :mms, :pdu, :sent],
          %{bytes: byte_size(pdu)},
          Map.merge(connection_metadata(state), %{service: request.service, invoke_id: inv_id})
        )

        {:noreply,
         %{state | pending: Map.put(state.pending, inv_id, Map.put(request, :timer, timer))}}

      {:error, reason} ->
        Process.cancel_timer(timer)
        request_stop(state, inv_id, request, :send_error, %{reason: reason})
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
    {:noreply, disconnect(state, :connection_lost)}
  end

  def handle_info({err_tag, sock, reason}, %{iso: %{socket: sock}} = state)
      when err_tag in [:tcp_error, :ssl_error] do
    {:noreply, disconnect(state, reason)}
  end

  def handle_info({:request_timeout, inv_id}, state) do
    case Map.pop(state.pending, inv_id) do
      {nil, _} ->
        {:noreply, state}

      {request, pending} ->
        request_stop(state, inv_id, request, :timeout, %{reason: :timeout})
        GenServer.reply(request.from, {:error, :timeout})
        expired = MapSet.put(state.timed_out, inv_id)

        expired =
          if MapSet.size(expired) > @late_response_limit,
            do: MapSet.delete(expired, Enum.min(expired)),
            else: expired

        {:noreply, %{state | pending: pending, timed_out: expired}}
    end
  end

  def handle_info(message, state)
      when is_tuple(message) and
             elem(message, 0) in [:tcp, :ssl, :tcp_closed, :ssl_closed, :tcp_error, :ssl_error],
      do: {:noreply, state}

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  defp connection_metadata(state) do
    %{
      connection_id: self(),
      session_id: state.session_id,
      transport: if(state.params.tls_options, do: :tls, else: :tcp)
    }
  end

  defp disconnect(%{iso: nil} = state, _reason), do: state

  defp disconnect(state, reason) do
    IsoClientConnection.close(state.iso)

    Enum.each(state.pending, fn {id, request} ->
      complete_request(state, id, request, {:error, reason}, :disconnected, %{reason: reason})
    end)

    Telemetry.execute(
      [:ex_iec61850, :client, :connection, :closed],
      %{count: 1, pending_count: map_size(state.pending)},
      Map.put(connection_metadata(state), :reason, reason)
    )

    unless reason in [:local_close, :replaced] do
      case state.closed_handler do
        {mod, fun, extra} -> apply(mod, fun, [reason | extra])
        fun when is_function(fun, 1) -> fun.(reason)
        _ -> :ok
      end
    end

    %{state | iso: nil, state: :closed, pending: %{}, timed_out: MapSet.new()}
  end

  defp rcb_event(state, metadata, result) do
    Telemetry.execute(
      [:ex_iec61850, :client, :rcb, :result],
      %{count: 1},
      connection_metadata(state) |> Map.merge(metadata) |> Map.merge(Telemetry.outcome(result))
    )
  end

  defp complete_request(state, id, request, reply, result, metadata) do
    Process.cancel_timer(request.timer)
    request_stop(state, id, request, result, metadata)
    GenServer.reply(request.from, reply)
  end

  defp request_stop(state, id, request, result, metadata) do
    Telemetry.execute(
      [:ex_iec61850, :mms, :request, :stop],
      %{count: 1, duration: System.monotonic_time() - request.started},
      connection_metadata(state)
      |> Map.merge(%{invoke_id: id, service: request.service, result: result})
      |> Map.merge(metadata)
    )
  end

  defp handle_mms_pdu(mms_bin, state) do
    with {:ok, %{class: :context_specific, tag: pdu_tag, value: body}, _} <-
           BerDecode.decode_tlv(mms_bin) do
      Telemetry.execute(
        [:ex_iec61850, :mms, :pdu, :received],
        %{bytes: byte_size(mms_bin)},
        Map.put(connection_metadata(state), :pdu_tag, pdu_tag)
      )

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
      errors = for {:error, code} <- access_results(result), do: code

      response_result =
        case result do
          {:error, _} -> :decode_error
          _ when errors != [] -> :access_error
          _ -> :ok
        end

      metadata = %{
        service_tag: svc_tag,
        member_failure_count: length(errors),
        access_error_codes: Enum.uniq(errors)
      }

      finish_response(state, inv_id, {:ok, result}, response_result, metadata)
    else
      _ -> state
    end
  end

  defp access_results(%{results: results}), do: results
  defp access_results(_), do: []

  defp handle_confirmed_error(body, state) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: inv_bytes} <- Enum.find(items, &(&1.tag == 0)) do
      inv_id = BerDecode.decode_unsigned(inv_bytes)

      metadata =
        case Enum.find(items, &(&1.tag == 2)) do
          %{value: service_error} -> service_error_metadata(service_error)
          nil -> %{}
        end

      finish_response(state, inv_id, {:error, :confirmed_error}, :confirmed_error, metadata)
    else
      _ -> state
    end
  end

  defp service_error_metadata(body) do
    case BerDecode.decode_tlv(body) do
      {:ok, %{tag: 0, constructed?: true, value: error_class}, _} ->
        case BerDecode.decode_tlv(error_class) do
          {:ok, %{tag: class, value: code}, _} ->
            %{service_error_class: class, service_error_code: BerDecode.decode_integer(code)}

          _ ->
            %{}
        end

      {:ok, %{tag: 0, value: code}, _} ->
        %{service_error_code: BerDecode.decode_integer(code)}

      _ ->
        %{}
    end
  end

  defp finish_response(state, inv_id, reply, result, metadata) do
    case Map.pop(state.pending, inv_id) do
      {nil, _} ->
        reason = if MapSet.member?(state.timed_out, inv_id), do: :late, else: :unknown_invoke_id

        Telemetry.execute(
          [:ex_iec61850, :mms, :response, :unmatched],
          %{count: 1},
          connection_metadata(state)
          |> Map.merge(metadata)
          |> Map.merge(%{invoke_id: inv_id, reason: reason})
        )

        state

      {request, pending} ->
        complete_request(state, inv_id, request, reply, result, metadata)
        %{state | pending: pending}
    end
  end

  defp handle_unconfirmed(body, state) do
    with {:ok, %{tag: 0, value: info_body}, _} <- BerDecode.decode_tlv(body),
         {:ok, items} <- BerDecode.decode_all(info_body),
         %{value: res_bytes} <- Enum.find(items, &(&1.class == :context_specific and &1.tag == 0)) do
      vals = MmsCommonMsg.decode_access_results(res_bytes)
      global? = is_function(state.report_handler, 1)
      if global?, do: state.report_handler.(vals)

      case vals do
        [{:ok, %MmsValue{type: :visible_string, value: id}} | _] ->
          metadata = Map.put(connection_metadata(state), :rpt_id, id)

          case Map.get(state.report_handlers, id) do
            {ref, handler} ->
              dispatch_report(vals, ref, handler, metadata)

            nil when not global? ->
              report_disposition(metadata, :unknown_rpt_id)

            nil ->
              report_disposition(metadata, :global_only)
          end

        _ ->
          report_disposition(connection_metadata(state), :invalid_report_id)
      end
    else
      _ -> report_disposition(connection_metadata(state), :malformed_information_report)
    end

    state
  end

  defp dispatch_report(values, ref, handler, metadata) do
    unwrapped =
      Enum.map(values, fn
        {:ok, value} -> value
        error -> error
      end)

    report = ClientReport.from_mms_values(ref, unwrapped)
    {measurements, fields} = ClientReport.telemetry_fields(report, unwrapped)

    Telemetry.execute(
      [:ex_iec61850, :client, :report, :received],
      measurements,
      metadata |> Map.put(:rcb_reference, ref) |> Map.merge(fields)
    )

    if is_function(handler, 2), do: handler.(values, report), else: handler.(values)
  end

  defp report_disposition(metadata, result) do
    Telemetry.execute(
      [:ex_iec61850, :client, :report, :disposition],
      %{count: 1},
      Map.put(metadata, :result, result)
    )
  end

  defp remove_report_handler(handlers, ref) do
    Map.reject(handlers, fn {_id, {reference, _handler}} -> reference == ref end)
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
