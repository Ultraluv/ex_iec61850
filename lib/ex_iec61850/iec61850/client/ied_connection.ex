defmodule ExIEC61850.IEC61850.Client.IedConnection do
  @moduledoc "IEC 61850 client connection API (sync and async ACSI services)."

  alias ExIEC61850.IEC61850.Client.{ClientDataSet, ClientReportControl}
  alias ExIEC61850.IEC61850.Common.FunctionalConstraint
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters
  alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Telemetry

  def create(opts \\ []), do: MmsClientConnection.create(opts)

  def create_ex(%IsoConnectionParameters{} = params),
    do: MmsClientConnection.create(params: params)

  def connect(conn, host, port \\ 102) do
    ctx = MmsClientConnection.get_telemetry_context(conn)
    start_meta = Telemetry.merge_context(ctx, %{hostname: host, port: port, connection_id: conn})

    Telemetry.span(
      [:ex_iec61850, :client, :connect],
      start_meta,
      fn ->
        res = MmsClientConnection.connect(conn, host, port)
        {res, Telemetry.merge_context(ctx, %{hostname: host, port: port, connection_id: conn, result: res})}
      end
    )
  end

  def close(conn), do: MmsClientConnection.close(conn)
  def get_state(conn), do: MmsClientConnection.get_state(conn)
  def session_id(conn), do: MmsClientConnection.session_id(conn)

  def install_connection_closed_handler(conn, fun),
    do: MmsClientConnection.set_connection_closed_handler(conn, fun)

  def get_logical_device_list(conn),
    do:
      with_req(conn, :get_logical_device_list, %{}, fn ->
        MmsClientConnection.get_name_list(conn, 9, :vmd)
      end)

  def get_server_directory(conn, _files \\ false), do: get_logical_device_list(conn)

  def get_logical_device_directory(conn, ld_name) do
    with_req(conn, :get_logical_device_directory, %{ld_name: ld_name}, fn ->
      case MmsClientConnection.get_name_list(conn, 0, {:domain, ld_name}) do
        {:ok, names} -> {:ok, names |> Enum.reject(&String.contains?(&1, "$")) |> Enum.uniq()}
        err -> err
      end
    end)
  end

  def get_logical_node_directory(conn, ln_ref, acsi_class) do
    {dom, ln} = split_ref(ln_ref)
    cls = if acsi_class == :data_set, do: 2, else: 0

    with_req(conn, :get_logical_node_directory, %{ln_ref: ln_ref}, fn ->
      case MmsClientConnection.get_name_list(conn, cls, {:domain, dom}) do
        {:ok, names} ->
          {:ok,
           names
           |> Enum.filter(&String.starts_with?(&1, "#{ln}$"))
           |> Enum.map(&String.replace_prefix(&1, "#{ln}$", ""))}

        err ->
          err
      end
    end)
  end

  def read_object(conn, ref, fc) do
    {dom, item} = to_mms_ref(ref, fc)

    with_req(conn, :read_object, %{object_ref: ref, fc: fc}, fn ->
      MmsClientConnection.read_value(conn, dom, item)
    end)
  end

  def read_boolean_value(conn, ref, fc), do: unwrap_val(read_object(conn, ref, fc), :boolean)
  def read_int32_value(conn, ref, fc), do: unwrap_int(read_object(conn, ref, fc))
  def read_int64_value(conn, ref, fc), do: read_int32_value(conn, ref, fc)
  def read_uint32_value(conn, ref, fc), do: read_int32_value(conn, ref, fc)
  def read_float_value(conn, ref, fc), do: unwrap_val(read_object(conn, ref, fc), :float)
  def read_string_value(conn, ref, fc), do: unwrap_str(read_object(conn, ref, fc))

  def read_bit_string_value(conn, ref, fc),
    do: unwrap_val(read_object(conn, ref, fc), :bit_string)

  def read_timestamp_value(conn, ref, fc), do: unwrap_val(read_object(conn, ref, fc), :utc_time)
  def read_quality_value(conn, ref, fc), do: read_bit_string_value(conn, ref, fc)

  def write_object(conn, ref, fc, %MmsValue{} = val) do
    {dom, item} = to_mms_ref(ref, fc)

    with_req(conn, :write_object, %{object_ref: ref, fc: fc}, fn ->
      MmsClientConnection.write_value(conn, dom, item, val)
    end)
  end

  def write_boolean_value(conn, ref, fc, v),
    do: write_object(conn, ref, fc, MmsValue.new_boolean(v))

  def write_int32_value(conn, ref, fc, v),
    do: write_object(conn, ref, fc, MmsValue.new_integer(v))

  def write_float_value(conn, ref, fc, v), do: write_object(conn, ref, fc, MmsValue.new_float(v))

  def write_visible_string_value(conn, ref, fc, v),
    do: write_object(conn, ref, fc, MmsValue.new_visible_string(v))

  def write_octet_string_value(conn, ref, fc, v),
    do: write_object(conn, ref, fc, MmsValue.new_octet_string(v))

  def read_data_set_values(conn, ds_ref) do
    {dom, item} = split_ref(ds_ref)

    with_req(conn, :read_data_set_values, %{ds_ref: ds_ref}, fn ->
      case MmsClientConnection.read_variable_list_values(
             conn,
             dom,
             String.replace(item, ".", "$")
           ) do
        {:ok, results} ->
          vals =
            Enum.map(results, fn
              {:ok, v} -> v
              {:error, c} -> MmsValue.new_data_access_error(c)
            end)

          {:ok, %ClientDataSet{reference: ds_ref, values: MmsValue.new_array(vals)}}

        err ->
          err
      end
    end)
  end

  def create_data_set(conn, ds_ref, entries) do
    {dom, item} = split_ref(ds_ref)

    MmsClientConnection.define_named_variable_list(
      conn,
      dom,
      String.replace(item, ".", "$"),
      Enum.map(entries, fn {r, fc} -> to_mms_ref(r, fc) end)
    )
  end

  def delete_data_set(conn, ds_ref) do
    {dom, item} = split_ref(ds_ref)
    MmsClientConnection.delete_named_variable_list(conn, dom, String.replace(item, ".", "$"))
  end

  def get_data_set_directory(conn, ds_ref) do
    {dom, item} = split_ref(ds_ref)

    with_req(conn, :get_data_set_directory, %{ds_ref: ds_ref}, fn ->
      case MmsClientConnection.get_named_variable_list_attributes(
             conn,
             dom,
             String.replace(item, ".", "$")
           ) do
        {:ok, %{deletable: del?, variables: vars}} ->
          {:ok,
           %{
             deletable: del?,
             entries:
               Enum.map(vars, fn
                 {nil, i} -> i
                 {d, i} -> "#{d}/#{i}"
               end)
           }}

        err ->
          err
      end
    end)
  end

  def get_variable_specification(conn, ref, fc) do
    {dom, item} = to_mms_ref(ref, fc)
    MmsClientConnection.get_variable_access_attributes(conn, dom, item)
  end

  def get_rcb_values(conn, rcb_ref, existing \\ nil) do
    fc =
      if String.contains?(rcb_ref, ".BR.") or String.contains?(rcb_ref, "$BR$"),
        do: :br,
        else: :rp

    clean = rcb_ref |> String.replace(".BR.", ".") |> String.replace(".RP.", ".")

    with_rcb(conn, %{operation: :read, rcb_reference: rcb_ref, mode: fc}, fn ->
      with {:ok, %MmsValue{type: :structure, value: items}} <- read_object(conn, clean, fc) do
        base = existing || %ClientReportControl{object_reference: rcb_ref, buffered?: fc == :br}

        {:ok,
         %{
           base
           | rpt_id: s_val(items, 0, base.rpt_id),
             rpt_ena: s_val(items, 1, base.rpt_ena),
             resv: s_val(items, 2, base.resv),
             data_set_reference: s_val(items, 3, base.data_set_reference),
             conf_rev: s_val(items, 4, base.conf_rev),
             opt_flds: s_val(items, 5, base.opt_flds),
             buf_tm: s_val(items, 6, base.buf_tm),
             sq_num: s_val(items, 7, base.sq_num),
             trg_ops: s_val(items, 8, base.trg_ops),
             intg_pd: s_val(items, 9, base.intg_pd),
             gi: s_val(items, 10, base.gi)
         }}
      end
    end)
  end

  def set_rcb_values(conn, %ClientReportControl{} = rcb, elements, _single? \\ true) do
    fc = if rcb.buffered?, do: :br, else: :rp
    base = rcb.object_reference |> String.replace(".BR.", ".") |> String.replace(".RP.", ".")

    Enum.reduce_while(elements, :ok, fn elem, :ok ->
      metadata = %{
        operation: :write,
        rcb_reference: rcb.object_reference,
        mode: fc,
        attribute: elem
      }

      res =
        with_rcb(conn, metadata, fn ->
          case elem do
            :rpt_ena ->
              write_boolean_value(conn, "#{base}.RptEna", fc, rcb.rpt_ena)

            :resv ->
              write_boolean_value(conn, "#{base}.Resv", fc, rcb.resv)

            :data_set ->
              write_visible_string_value(conn, "#{base}.DatSet", fc, rcb.data_set_reference)

            :opt_flds ->
              write_object(conn, "#{base}.OptFlds", fc, MmsValue.new_bit_string(10, rcb.opt_flds))

            :buf_tm ->
              write_object(conn, "#{base}.BufTm", fc, MmsValue.new_unsigned(rcb.buf_tm))

            :trg_ops ->
              write_object(conn, "#{base}.TrgOps", fc, MmsValue.new_bit_string(6, rcb.trg_ops))

            :intg_pd ->
              write_object(conn, "#{base}.IntgPd", fc, MmsValue.new_unsigned(rcb.intg_pd))

            :gi ->
              write_boolean_value(conn, "#{base}.GI", fc, rcb.gi)

            :purge_buf ->
              write_boolean_value(conn, "#{base}.PurgeBuf", fc, rcb.purge_buf)

            :entry_id ->
              write_octet_string_value(conn, "#{base}.EntryID", fc, rcb.entry_id)

            _ ->
              :ok
          end
        end)

      case res do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  def install_report_handler(conn, rcb_ref, rpt_id, handler, opts \\ [])
      when is_function(handler, 1) and is_list(opts) do
    id = rpt_id || default_report_id(conn, rcb_ref)

    MmsClientConnection.register_report_handler(
      conn,
      id,
      rcb_ref,
      fn _values, report ->
        handler.(report)
      end,
      opts
    )
  end

  def uninstall_report_handler(conn, rcb_ref),
    do: MmsClientConnection.unregister_report_handler(conn, rcb_ref)

  defp default_report_id(conn, rcb_ref) do
    case get_rcb_values(conn, rcb_ref) do
      {:ok, %{rpt_id: id}} when is_binary(id) and byte_size(id) > 0 -> id
      _ -> String.replace(rcb_ref, ".", "$")
    end
  end

  def trigger_gi_report(conn, rcb_ref, fc \\ :rp),
    do: write_boolean_value(conn, "#{rcb_ref}.GI", fc, true)

  def get_sgcb_values(conn, sgcb_ref \\ "LD0/LLN0.SGCB") do
    with {:ok, %MmsValue{type: :structure, value: items}} <- read_object(conn, sgcb_ref, :sp) do
      {:ok,
       %{
         num_of_sgs: s_val(items, 0, 1),
         act_sg: s_val(items, 1, 1),
         edit_sg: s_val(items, 2, 0),
         cnf_edit: s_val(items, 3, false),
         resv_tms: s_val(items, 5, 0)
       }}
    end
  end

  def select_active_sg(conn, ref, sg),
    do: write_object(conn, "#{ref}.ActSG", :sp, MmsValue.new_unsigned(sg))

  def select_edit_sg(conn, ref, sg),
    do: write_object(conn, "#{ref}.EditSG", :sp, MmsValue.new_unsigned(sg))

  def confirm_edit_sg_values(conn, ref),
    do: write_boolean_value(conn, "#{ref}.CnfEdit", :sp, true)

  def get_file_directory(conn, dir \\ "") do
    with_req(conn, :get_file_directory, %{directory_name: dir}, fn ->
      case MmsClientConnection.file_directory(conn, dir) do
        {:ok, %{entries: entries}} -> {:ok, entries}
        err -> err
      end
    end)
  end

  def get_file(conn, file_name) do
    with_req(conn, :get_file, %{file_name: file_name}, fn ->
      with {:ok, %{frsm_id: id}} <- MmsClientConnection.file_open(conn, file_name, 0) do
        res = read_chunks(conn, id, <<>>)
        _ = MmsClientConnection.file_close(conn, id)
        res
      end
    end)
  end

  def delete_file(conn, file_name),
    do:
      with_req(conn, :delete_file, %{file_name: file_name}, fn ->
        MmsClientConnection.file_delete(conn, file_name)
      end)

  def set_file(conn, src, dst),
    do:
      with_req(conn, :set_file, %{source_file: src, destination_file: dst}, fn ->
        MmsClientConnection.obtain_file(conn, src, dst)
      end)

  def query_log_by_time(conn, log_ref, start_ms, end_ms) do
    {dom, item} = split_ref(log_ref)

    with_req(conn, :query_log_by_time, %{log_ref: log_ref}, fn ->
      case MmsClientConnection.read_journal(conn, dom, String.replace(item, ".", "$"), %{
             start_time_ms: start_ms,
             end_time_ms: end_ms
           }) do
        {:ok, %{entries: entries}} -> {:ok, entries}
        err -> err
      end
    end)
  end

  def query_log_after(conn, log_ref, start_ms, after_id) do
    {dom, item} = split_ref(log_ref)

    with_req(conn, :query_log_after, %{log_ref: log_ref}, fn ->
      case MmsClientConnection.read_journal(conn, dom, String.replace(item, ".", "$"), %{
             start_time_ms: start_ms,
             after_entry_id: <<after_id::unsigned-big-64>>
           }) do
        {:ok, %{entries: entries}} -> {:ok, entries}
        err -> err
      end
    end)
  end

  # Async APIs
  def connect_async(conn, host, port \\ 102, cb),
    do: run_async(fn ref -> cb.(ref, connect(conn, host, port)) end)

  def read_object_async(conn, ref, fc, cb),
    do: run_async(fn r -> cb.(r, read_object(conn, ref, fc)) end)

  def write_object_async(conn, ref, fc, v, cb),
    do: run_async(fn r -> cb.(r, write_object(conn, ref, fc, v)) end)

  def read_data_set_values_async(conn, ds, cb),
    do: run_async(fn r -> cb.(r, read_data_set_values(conn, ds)) end)

  def get_rcb_values_async(conn, rcb, ex \\ nil, cb),
    do: run_async(fn r -> cb.(r, get_rcb_values(conn, rcb, ex)) end)

  def set_rcb_values_async(conn, rcb, els, cb),
    do: run_async(fn r -> cb.(r, set_rcb_values(conn, rcb, els)) end)

  def get_file_async(conn, f, cb), do: run_async(fn r -> cb.(r, get_file(conn, f)) end)

  def get_file_directory_async(conn, d \\ "", cb),
    do: run_async(fn r -> cb.(r, get_file_directory(conn, d)) end)

  def query_log_by_time_async(conn, l, s, e, cb),
    do: run_async(fn r -> cb.(r, query_log_by_time(conn, l, s, e)) end)

  def get_variable_specification_async(conn, ref, fc, cb),
    do: run_async(fn r -> cb.(r, get_variable_specification(conn, ref, fc)) end)

  def to_mms_ref(ref, fc) do
    {dom, rest} = split_ref(ref)
    fc_str = FunctionalConstraint.to_string(fc)

    case String.split(rest, ".", parts: 2) do
      [ln, attr] -> {dom, "#{ln}$#{fc_str}$#{String.replace(attr, ".", "$")}"}
      [ln] -> {dom, "#{ln}$#{fc_str}"}
    end
  end

  defp split_ref(ref) do
    case String.split(ref, "/", parts: 2) do
      [d, i] -> {d, i}
      [i] -> {nil, i}
    end
  end

  defp unwrap_val({:ok, %MmsValue{type: t, value: v}}, t), do: {:ok, v}
  defp unwrap_val({:ok, _}, _), do: {:error, :unexpected_value_received}
  defp unwrap_val(err, _), do: err

  defp unwrap_int({:ok, %MmsValue{type: t, value: v}}) when t in [:integer, :unsigned],
    do: {:ok, v}

  defp unwrap_int({:ok, _}), do: {:error, :unexpected_value_received}
  defp unwrap_int(err), do: err

  defp unwrap_str({:ok, %MmsValue{type: t, value: v}}) when t in [:visible_string, :string],
    do: {:ok, v}

  defp unwrap_str({:ok, _}), do: {:error, :unexpected_value_received}
  defp unwrap_str(err), do: err

  defp s_val(items, idx, def_val),
    do:
      case(Enum.at(items, idx),
        do: (
          %MmsValue{value: v} -> v
          _ -> def_val
        )
      )

  defp read_chunks(conn, id, acc) do
    case MmsClientConnection.file_read(conn, id) do
      {:ok, %{data: c, more_follows: true}} -> read_chunks(conn, id, <<acc::binary, c::binary>>)
      {:ok, %{data: c, more_follows: false}} -> {:ok, <<acc::binary, c::binary>>}
      err -> err
    end
  end

  defp with_req(conn, op, meta, fun) do
    ctx = MmsClientConnection.get_telemetry_context(conn)
    metadata = Telemetry.merge_context(ctx, Map.merge(meta, %{operation: op, connection_id: conn}))

    Telemetry.span([:ex_iec61850, :client, :request], metadata, fn ->
      result = fun.()
      {result, Map.merge(metadata, Telemetry.outcome(result))}
    end)
  end

  defp with_rcb(conn, metadata, fun) do
    connection = MmsClientConnection.get_connection_metadata(conn)
    started = System.monotonic_time()
    result = fun.()

    outcome =
      case {metadata.operation, result} do
        {:read, {:ok, %ClientReportControl{}}} -> %{result: :ok}
        {:read, {:ok, _}} -> %{result: :unexpected_response}
        _ -> Telemetry.outcome(result)
      end

    Telemetry.execute(
      [:ex_iec61850, :client, :rcb, :result],
      %{count: 1, duration: System.monotonic_time() - started},
      connection |> Map.merge(metadata) |> Map.merge(outcome)
    )

    result
  end

  defp run_async(fun) do
    ref = make_ref()
    {:ok, _} = Task.start(fn -> fun.(ref) end)
    {:ok, ref}
  end
end
