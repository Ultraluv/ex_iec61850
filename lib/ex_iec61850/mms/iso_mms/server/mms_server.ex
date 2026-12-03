defmodule ExIEC61850.Mms.IsoMms.Server.MmsServer do
  @moduledoc """
  MMS Server dispatcher sitting on top of `IsoServer`.
  """

  alias ExIEC61850.Mms.Asn1.BerDecode
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  alias ExIEC61850.Mms.IsoMms.Server.{
    MmsAssociationService,
    MmsFileService,
    MmsGetNamelistService,
    MmsGetVarAccessService,
    MmsIdentifyService,
    MmsInformationReport,
    MmsJournalService,
    MmsNamedVariableListService,
    MmsReadService,
    MmsStatusService,
    MmsWriteService
  }

  alias ExIEC61850.Mms.IsoServer.IsoServer
  alias ExIEC61850.Telemetry

  def create(opts \\ []) do
    telemetry_context = Telemetry.normalize_context(Keyword.get(opts, :telemetry_context))
    handlers = opts |> Map.new() |> Map.put(:telemetry_context, telemetry_context)

    IsoServer.start_link(
      tls_options: Keyword.get(opts, :tls_options),
      bind_ip: Keyword.get(opts, :bind_ip),
      authenticator: Keyword.get(opts, :authenticator),
      max_connections: Keyword.get(opts, :max_connections, 100),
      telemetry_context: telemetry_context,
      on_connection: Keyword.get(opts, :connection_handler),
      on_associate: {__MODULE__, :handle_associate, []},
      on_message: {__MODULE__, :handle_mms_message, [handlers]}
    )
  end

  @doc false
  def handle_associate(_mms_init), do: MmsAssociationService.encode_initiate_response()

  def start(pid, port \\ 102), do: IsoServer.start_listening(pid, port)
  def stop(pid), do: IsoServer.stop_listening(pid)
  def is_running(pid), do: IsoServer.is_running(pid)
  def get_open_connections_count(pid), do: IsoServer.open_connections_count(pid)

  def send_information_report(pid, target, var_list_name, values, metadata \\ nil) do
    pdu = MmsInformationReport.encode(var_list_name, values)
    IsoServer.send_unconfirmed(pid, target, pdu, metadata)
  end

  @doc false
  def handle_mms_message(client_id, mms_bin, handlers) do
    with {:ok, %{class: :context_specific, tag: 0, value: body}, _} <-
           BerDecode.decode_tlv(mms_bin),
         {:ok, %{tag: 2, value: inv_bytes}, rest} <- BerDecode.decode_tlv(body),
         {:ok, %{tag: svc_tag, value: svc_body}, _} <- BerDecode.decode_tlv(rest) do
      inv_id = BerDecode.decode_unsigned(inv_bytes)

      Telemetry.execute(
        [:ex_iec61850, :mms, :pdu, :received],
        %{bytes: byte_size(mms_bin)},
        Telemetry.merge_context(Map.get(handlers, :telemetry_context, %{}), %{svc_tag: svc_tag})
      )

      {:reply, dispatch_service(svc_tag, inv_id, svc_body, client_id, handlers)}
    else
      _ -> :noreply
    end
  end

  defp dispatch_service(0, inv_id, _body, _cid, _h), do: MmsStatusService.encode_response(inv_id)

  defp dispatch_service(2, inv_id, _body, _cid, _h),
    do: MmsIdentifyService.encode_response(inv_id, "ExIEC61850", "ExIED", ExIEC61850.version())

  defp dispatch_service(1, inv_id, body, _cid, h) do
    params = MmsGetNamelistService.decode_request(body)

    {names, more?} =
      case call_handler(h, :name_list_handler, [params], {:mms_name_list, params}, {[], false}) do
        {n, m} -> {n, m}
        n when is_list(n) -> {n, false}
        _ -> {[], false}
      end

    MmsGetNamelistService.encode_response(inv_id, names, more?)
  end

  defp dispatch_service(4, inv_id, body, cid, h) do
    params = MmsReadService.decode_request(body)

    results =
      case try_ets_read(h[:ets_table], params) do
        {:ok, fast_results} ->
          fast_results

        :fallback ->
          call_handler(h, :read_handler, [params, cid], {:mms_read, params, cid}, [])
      end

    MmsReadService.encode_response(inv_id, results)
  end

  defp dispatch_service(5, inv_id, body, cid, h) do
    params = MmsWriteService.decode_request(body)
    results = call_handler(h, :write_handler, [params, cid], {:mms_write, params, cid}, [])
    MmsWriteService.encode_response(inv_id, results)
  end

  defp dispatch_service(6, inv_id, body, _cid, h) do
    params = MmsGetVarAccessService.decode_request(body)

    case call_handler(
           h,
           :get_var_attrs_handler,
           [params],
           {:mms_get_var_attrs, params},
           {:error, 10}
         ) do
      {:ok, spec} -> MmsGetVarAccessService.encode_response(inv_id, spec)
      {:error, code} -> MmsCommonMsg.encode_confirmed_error(inv_id, code)
    end
  end

  defp dispatch_service(11, inv_id, body, _cid, h) do
    if Map.get(h, :enable_dynamic_data_set_service, true) do
      params = MmsNamedVariableListService.decode_define(body)
      call_handler(h, :define_list_handler, [params], {:mms_define_list, params}, :ok)
      MmsNamedVariableListService.encode_define_response(inv_id)
    else
      MmsCommonMsg.encode_confirmed_error(inv_id, 4)
    end
  end

  defp dispatch_service(12, inv_id, body, _cid, h) do
    params = MmsNamedVariableListService.decode_get_attributes(body)

    case call_handler(
           h,
           :get_list_attrs_handler,
           [params],
           {:mms_get_list_attrs, params},
           {:error, 10}
         ) do
      {:ok, %{deletable: d, variables: v}} ->
        MmsNamedVariableListService.encode_get_attributes_response(inv_id, d, v)

      {:error, code} ->
        MmsCommonMsg.encode_confirmed_error(inv_id, code)
    end
  end

  defp dispatch_service(13, inv_id, body, _cid, h) do
    if Map.get(h, :enable_dynamic_data_set_service, true) do
      params = MmsNamedVariableListService.decode_delete(body)
      del = call_handler(h, :delete_list_handler, [params], {:mms_delete_list, params}, 1)
      MmsNamedVariableListService.encode_delete_response(inv_id, del, del)
    else
      MmsCommonMsg.encode_confirmed_error(inv_id, 4)
    end
  end

  defp dispatch_service(46, inv_id, body, _cid, h) do
    if Map.get(h, :enable_file_service, true) do
      params = MmsFileService.decode_obtain_file(body)
      call_handler(h, :file_handler, [:obtain_file, params], {:mms_file, :obtain_file, params}, :ok)
      MmsFileService.encode_obtain_file_response(inv_id)
    else
      MmsCommonMsg.encode_confirmed_error(inv_id, 4)
    end
  end

  defp dispatch_service(65, inv_id, body, _cid, h) do
    params = MmsJournalService.decode_request(body)
    entries = call_handler(h, :journal_handler, [params], {:mms_journal, params}, [])
    MmsJournalService.encode_response(inv_id, entries, false)
  end

  defp dispatch_service(72, inv_id, body, _cid, h),
    do:
      handle_file(inv_id, :file_open, MmsFileService.decode_file_open(body), h, fn %{
                                                                                     frsm_id: id,
                                                                                     file_size: sz
                                                                                   } ->
        MmsFileService.encode_file_open_response(inv_id, id, sz)
      end)

  defp dispatch_service(73, inv_id, body, _cid, h),
    do:
      handle_file(inv_id, :file_read, MmsFileService.decode_file_read(body), h, fn %{
                                                                                     data: d,
                                                                                     more_follows:
                                                                                       m
                                                                                   } ->
        MmsFileService.encode_file_read_response(inv_id, d, m)
      end)

  defp dispatch_service(74, inv_id, body, _cid, h),
    do:
      handle_file(inv_id, :file_close, MmsFileService.decode_file_close(body), h, fn _ ->
        MmsFileService.encode_file_close_response(inv_id)
      end)

  defp dispatch_service(76, inv_id, body, _cid, h),
    do:
      handle_file(inv_id, :file_delete, MmsFileService.decode_file_delete(body), h, fn _ ->
        MmsFileService.encode_file_delete_response(inv_id)
      end)

  defp dispatch_service(77, inv_id, body, _cid, h),
    do:
      handle_file(inv_id, :file_directory, MmsFileService.decode_file_directory(body), h, fn %{
                                                                                               entries:
                                                                                                 e,
                                                                                               more_follows:
                                                                                                 m
                                                                                             } ->
        MmsFileService.encode_file_directory_response(inv_id, e, m)
      end)

  defp dispatch_service(_tag, inv_id, _body, _cid, _h),
    do: MmsCommonMsg.encode_confirmed_error(inv_id, 4)

  defp handle_file(inv_id, svc, params, h, enc_fn) do
    if Map.get(h, :enable_file_service, true) do
      case call_handler(h, :file_handler, [svc, params], {:mms_file, svc, params}, {:error, 10}) do
        {:ok, payload} -> enc_fn.(payload)
        {:error, code} -> MmsCommonMsg.encode_confirmed_error(inv_id, code)
      end
    else
      MmsCommonMsg.encode_confirmed_error(inv_id, 4)
    end
  end

  defp call_handler(h, key, args, ied_msg, default) do
    cond do
      is_pid(h[:ied_server]) -> GenServer.call(h[:ied_server], ied_msg)
      is_function(h[key]) -> apply(h[key], args)
      true -> default
    end
  end

  defp try_ets_read(ets, %{variables: [_ | _] = vars}) when is_reference(ets) do
    case :ets.lookup(ets, :has_read_handler) do
      [{:has_read_handler, false}] ->
        res =
          Enum.reduce_while(vars, [], fn {dom, item}, acc ->
            ref = if dom, do: "#{dom}/#{item}", else: item

            with [{_, attr_ref}] <- :ets.lookup(ets, {:idx, ref}),
                 [{_, val}] <- :ets.lookup(ets, {:val, attr_ref}) do
              {:cont, [{:ok, val} | acc]}
            else
              _ -> {:halt, :fallback}
            end
          end)

        if is_list(res), do: {:ok, Enum.reverse(res)}, else: :fallback

      _ ->
        :fallback
    end
  end

  defp try_ets_read(_, _), do: :fallback
end
