defmodule ExIEC61850.IEC61850.Server.Impl.IedServer do
  @moduledoc """
  IEC 61850 Server `GenServer`.
  Cleanly delegates MMS transport to `MmsServer` and IEC 61850 mapping to `MmsMapping`, `Control`, `Reporting`, `MmsGoose`, `MmsSv`.
  """

  use GenServer

  alias ExIEC61850.IEC61850.Common.{Dbpos, Timestamp}
  alias ExIEC61850.IEC61850.Server.Impl.IedServerConfig
  alias ExIEC61850.IEC61850.Server.MmsMapping.{Control, MmsGoose, MmsMapping, MmsSv, Reporting}
  alias ExIEC61850.IEC61850.Server.Model
  alias ExIEC61850.IEC61850.Server.Model.{DataSet, DataSetEntry, IedModel}
  alias ExIEC61850.Logging.Drivers.MemoryLogStorage
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue
  alias ExIEC61850.Mms.IsoMms.Server.{MmsFileService, MmsServer}
  alias ExIEC61850.Telemetry

  defstruct [
    :model,
    :mms_server,
    :config,
    :file_server,
    :log_storage,
    :goose_interface_id,
    :integrity_timer,
    :goose_timer,
    :ets_table,
    telemetry_context: %{},
    values: %{},
    mms_index: %{},
    controls: %{},
    rcbs: %{},
    sgcbs: %{},
    goose_publishers: %{},
    goose_enabled?: false,
    dynamic_datasets: %{},
    write_handlers: %{},
    read_handler: nil,
    connection_handler: nil,
    locked?: false
  ]

  @doc """
  Creates an IED server. Pass `:bind_ip` as an IPv4 tuple to restrict TCP or TLS
  listening to that address. Omitting it preserves the existing listener defaults.
  """
  def create(model, opts \\ [])

  def create(%IedModel{} = model, %IedServerConfig{} = cfg),
    do: create(model, config: cfg)

  def create(%IedModel{} = model, opts) when is_list(opts) do
    bind_ip = Keyword.get(opts, :bind_ip)

    if is_nil(bind_ip) or :inet.is_ipv4_address(bind_ip) do
      GenServer.start_link(__MODULE__, {model, opts}, Keyword.take(opts, [:name]))
    else
      {:error, :invalid_bind_ip}
    end
  end

  def start_link({%IedModel{} = model, opts}), do: create(model, opts)
  def start_link(%IedModel{} = model), do: create(model, [])

  @doc false
  def notify_connection(event, sock, pid), do: send(pid, {:mms_conn, event, sock})
  def start(server, port \\ 102), do: GenServer.call(server, {:start, port})
  def stop(server), do: GenServer.call(server, :stop)
  def is_running(server), do: GenServer.call(server, :is_running)
  def get_number_of_open_connections(server), do: GenServer.call(server, :get_open_conns)

  def get_attribute_value(server, ref), do: GenServer.call(server, {:get_attr, ref})

  def update_attribute_value(server, ref, %MmsValue{} = val),
    do: GenServer.call(server, {:upd_attr, ref, val})

  def update_boolean_attribute_value(s, r, v),
    do: update_attribute_value(s, r, MmsValue.new_boolean(v))

  def update_int32_attribute_value(s, r, v),
    do: update_attribute_value(s, r, MmsValue.new_integer(v))

  def update_int64_attribute_value(s, r, v),
    do: update_attribute_value(s, r, MmsValue.new_integer(v))

  def update_uint32_attribute_value(s, r, v),
    do: update_attribute_value(s, r, MmsValue.new_unsigned(v))

  def update_float_attribute_value(s, r, v),
    do: update_attribute_value(s, r, MmsValue.new_float(v))

  def update_visible_string_attribute_value(s, r, v),
    do: update_attribute_value(s, r, MmsValue.new_visible_string(v))

  def update_utc_time_attribute_value(s, r, %Timestamp{} = ts),
    do: update_attribute_value(s, r, MmsValue.new_utc_time(ts))

  def update_utc_time_attribute_value(s, r, ms),
    do: update_attribute_value(s, r, MmsValue.new_utc_time(ms))

  def update_quality(s, r, q), do: update_attribute_value(s, r, MmsValue.new_bit_string(13, q))

  def update_db_pos_attribute_value(s, r, d),
    do: update_attribute_value(s, r, MmsValue.new_bit_string(2, Dbpos.to_int(d)))

  def lock_data_model(s), do: GenServer.call(s, {:lock, true})
  def unlock_data_model(s), do: GenServer.call(s, {:lock, false})
  def set_control_handler(s, ref, h), do: GenServer.call(s, {:set_ctl_h, ref, h})
  def set_perform_check_handler(s, ref, h), do: GenServer.call(s, {:set_chk_h, ref, h})
  def set_write_access_handler(s, ref, h), do: GenServer.call(s, {:set_wr_h, ref, h})
  def set_read_access_handler(s, h), do: GenServer.call(s, {:set_rd_h, h})
  def set_connection_indication_handler(s, h), do: GenServer.call(s, {:set_conn_h, h})

  def set_active_setting_group_changed_handler(s, ref, h),
    do: GenServer.call(s, {:set_sg_h, ref, :active_sg_changed_handler, h})

  def change_active_setting_group(s, ref, sg), do: GenServer.call(s, {:chg_sg, ref, sg})
  def get_active_setting_group(s, ref), do: GenServer.call(s, {:get_sg, ref})
  def put_file(s, f, c), do: GenServer.call(s, {:put_file, f, c})
  def get_log_storage(s), do: GenServer.call(s, :get_log_storage)
  def enable_goose_publishing(s), do: GenServer.call(s, {:set_goose, true})
  def disable_goose_publishing(s), do: GenServer.call(s, {:set_goose, false})
  def set_goose_interface_id(s, iface), do: GenServer.call(s, {:set_goose_iface, iface})

  @impl true
  def init({model, opts}) do
    {values, mms_index} = MmsMapping.flatten_model(model)
    {:ok, log_storage} = MemoryLogStorage.start_link()
    me = self()

    cfg = Keyword.get(opts, :config, %IedServerConfig{})
    tls_options = Keyword.get(opts, :tls_options, cfg.tls_options)
    authenticator = Keyword.get(opts, :authenticator, cfg.authenticator)
    telemetry_context = Telemetry.normalize_context(Keyword.get(opts, :telemetry_context))

    file_opts =
      opts
      |> Keyword.take([:file_root, :files])
      |> Keyword.put_new(:file_root, if(opts[:config], do: cfg.file_service_base_path, else: nil))

    ets_table = :ets.new(:ex_iec61850_values, [:set, :protected, read_concurrency: true])
    :ets.insert(ets_table, {:has_read_handler, false})
    Enum.each(values, fn {k, v} -> :ets.insert(ets_table, {{:val, k}, v}) end)
    Enum.each(mms_index, fn {k, v} -> :ets.insert(ets_table, {{:idx, k}, v}) end)

    with {:ok, mms_server} <-
           MmsServer.create(
             tls_options: tls_options,
             bind_ip: Keyword.get(opts, :bind_ip),
             authenticator: authenticator,
             max_connections: cfg.max_mms_connections,
             enable_file_service: cfg.enable_file_service,
             enable_dynamic_data_set_service: cfg.enable_dynamic_data_set_service,
             telemetry_context: telemetry_context,
             ets_table: ets_table,
             ied_server: me,
             connection_handler: {__MODULE__, :notify_connection, [me]}
           ) do
      {:ok,
       %__MODULE__{
         model: model,
         mms_server: mms_server,
         config: cfg,
         telemetry_context: telemetry_context,
         ets_table: ets_table,
         file_server: MmsFileService.new(file_opts),
         log_storage: log_storage,
         values: values,
         mms_index: mms_index,
         controls: Control.init_from_model(model),
         rcbs: Reporting.init_from_model(model, telemetry_context),
         sgcbs: MmsMapping.init_sgcbs(model)
       }}
    else
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl true
  def handle_call({:start, port}, _from, state) do
    case MmsServer.start(state.mms_server, port) do
      :ok ->
        Telemetry.execute(
          [:ex_iec61850, :server, :start],
          %{count: 1},
          Telemetry.merge_context(state.telemetry_context, %{
            model: state.model.name,
            port: port
          })
        )

        if state.integrity_timer, do: Process.cancel_timer(state.integrity_timer)
        if state.goose_timer, do: Process.cancel_timer(state.goose_timer)
        it = Process.send_after(self(), :integrity_tick, 1000)
        gt = Process.send_after(self(), :goose_tick, 5000)
        {:reply, :ok, %{state | integrity_timer: it, goose_timer: gt}}

      err ->
        {:reply, err, state}
    end
  end

  def handle_call(:stop, _from, state) do
    if state.integrity_timer, do: Process.cancel_timer(state.integrity_timer)
    if state.goose_timer, do: Process.cancel_timer(state.goose_timer)
    MmsServer.stop(state.mms_server)

    Telemetry.execute(
      [:ex_iec61850, :server, :stop],
      %{count: 1},
      Telemetry.merge_context(state.telemetry_context, %{model: state.model.name})
    )

    {:reply, :ok, %{state | integrity_timer: nil, goose_timer: nil}}
  end

  def handle_call(:is_running, _from, s), do: {:reply, MmsServer.is_running(s.mms_server), s}

  def handle_call(:get_open_conns, _from, s),
    do: {:reply, MmsServer.get_open_connections_count(s.mms_server), s}

  def handle_call({:get_attr, r}, _from, s), do: {:reply, Map.get(s.values, r), s}
  def handle_call({:lock, l?}, _from, s), do: {:reply, :ok, %{s | locked?: l?}}

  def handle_call({:set_ctl_h, r, h}, _from, s),
    do:
      {:reply, :ok,
       %{
         s
         | controls:
             Map.update(
               s.controls,
               r,
               %Control.ControlObject{do_ref: r, ctl_model: :direct_normal, control_handler: h},
               &%{&1 | control_handler: h}
             )
       }}

  def handle_call({:set_chk_h, r, h}, _from, s),
    do:
      {:reply, :ok,
       %{
         s
         | controls:
             Map.update(
               s.controls,
               r,
               %Control.ControlObject{
                 do_ref: r,
                 ctl_model: :direct_normal,
                 perform_check_handler: h
               },
               &%{&1 | perform_check_handler: h}
             )
       }}

  def handle_call({:set_wr_h, r, h}, _from, s),
    do: {:reply, :ok, %{s | write_handlers: Map.put(s.write_handlers, r, h)}}

  def handle_call({:set_rd_h, h}, _from, s) do
    :ets.insert(s.ets_table, {:has_read_handler, h != nil})
    {:reply, :ok, %{s | read_handler: h}}
  end

  def handle_call({:set_conn_h, h}, _from, s), do: {:reply, :ok, %{s | connection_handler: h}}

  def handle_call({:set_sg_h, r, f, h}, _from, s),
    do: {:reply, :ok, %{s | sgcbs: Map.update!(s.sgcbs, r, &Map.put(&1, f, h))}}

  def handle_call({:chg_sg, r, sg}, _from, s),
    do: {:reply, :ok, %{s | sgcbs: Map.update!(s.sgcbs, r, &%{&1 | act_sg: sg})}}

  def handle_call({:get_sg, r}, _from, s),
    do:
      {:reply,
       case(Map.get(s.sgcbs, r),
         do: (
           nil -> nil
           i -> i.act_sg
         )
       ), s}

  def handle_call({:put_file, f, c}, _from, s),
    do: {:reply, :ok, %{s | file_server: MmsFileService.put_file(s.file_server, f, c)}}

  def handle_call(:get_log_storage, _from, s), do: {:reply, s.log_storage, s}

  def handle_call({:set_goose_iface, i}, _from, s),
    do: {:reply, :ok, %{s | goose_interface_id: i}}

  def handle_call({:set_goose, ena?}, _from, s) do
    pubs =
      if ena? and map_size(s.goose_publishers) == 0,
        do: MmsGoose.init_publishers(s.model, s.goose_interface_id),
        else: s.goose_publishers

    {:reply, :ok, %{s | goose_enabled?: ena?, goose_publishers: pubs}}
  end

  def handle_call({:upd_attr, ref, val}, _from, s) do
    old = Map.get(s.values, ref)
    vals = Map.put(s.values, ref, val)
    :ets.insert(s.ets_table, {{:val, ref}, val})

    Telemetry.execute(
      [:ex_iec61850, :server, :attribute, :updated],
      %{count: 1},
      Telemetry.merge_context(s.telemetry_context, %{attribute: ref})
    )

    reason =
      cond do
        String.ends_with?(ref, ".q") -> :quality_changed
        old != val -> :data_changed
        true -> :data_update
      end

    {rcbs, rpts} = Reporting.notify_attribute_update(s.rcbs, ref, reason, s.model, vals)
    dispatch_reports(s.mms_server, rpts)
    maybe_log(s.model, s.log_storage, ref, val)

    {pubs, gt} =
      if s.goose_enabled? do
        case MmsGoose.publish_on_change(s.goose_publishers, s.model, vals) do
          {new_pubs, nil} ->
            {new_pubs, s.goose_timer}

          {new_pubs, delay} ->
            if s.goose_timer, do: Process.cancel_timer(s.goose_timer)
            {new_pubs, Process.send_after(self(), :goose_tick, delay)}
        end
      else
        {s.goose_publishers, s.goose_timer}
      end

    {:reply, :ok, %{s | values: vals, rcbs: rcbs, goose_publishers: pubs, goose_timer: gt}}
  end

  # --- MMS Callbacks ---
  def handle_call({:mms_name_list, %{object_class: 9, scope: :vmd} = p}, _from, s),
    do:
      {:reply,
       MmsMapping.paginate_names(
         Enum.map(s.model.logical_devices, &(&1.ld_name || &1.name)),
         p[:continue_after]
       ), s}

  def handle_call({:mms_name_list, %{object_class: 2, scope: {:domain, dom}} = p}, _from, s) do
    st =
      s.model.logical_devices
      |> Enum.filter(&((&1.ld_name || &1.name) == dom))
      |> Enum.flat_map(& &1.logical_nodes)
      |> Enum.flat_map(fn ln -> Enum.map(ln.data_sets, &"#{ln.name}$#{&1.name}") end)

    dy =
      s.dynamic_datasets
      |> Map.keys()
      |> Enum.filter(&String.starts_with?(&1, "#{dom}/"))
      |> Enum.map(&String.replace_prefix(&1, "#{dom}/", ""))

    {:reply, MmsMapping.paginate_names(st ++ dy, p[:continue_after]), s}
  end

  def handle_call({:mms_name_list, %{scope: {:domain, dom}} = p}, _from, s) do
    names =
      case Enum.find(s.model.logical_devices, &((&1.ld_name || &1.name) == dom)) do
        nil ->
          []

        ld ->
          Enum.map(ld.logical_nodes, & &1.name) ++
            (s.mms_index
             |> Map.keys()
             |> Enum.filter(&String.starts_with?(&1, "#{dom}/"))
             |> Enum.map(&String.replace_prefix(&1, "#{dom}/", "")))
      end

    {:reply, MmsMapping.paginate_names(names, p[:continue_after]), s}
  end

  def handle_call({:mms_read, %{variable_list_name: {dom, item}}, _}, _from, s) do
    res =
      case lookup_ds(s, dom, item) do
        nil ->
          [{:error, 10}]

        ds ->
          Enum.map(
            ds.entries,
            &{:ok, Map.get(s.values, &1.variable_name, MmsValue.new_boolean(false))}
          )
      end

    {:reply, res, s}
  end

  def handle_call({:mms_read, %{variables: vars}, cid}, _from, s) do
    {res, ns} =
      Enum.map_reduce(vars, s, fn {dom, item}, acc ->
        ref = if dom, do: "#{dom}/#{item}", else: item

        cond do
          String.contains?(item, "$RP$") or String.contains?(item, "$BR$") ->
            {Reporting.read_rcb(acc.rcbs, ref), acc}

          String.contains?(item, "$SP$SGCB") ->
            {MmsMapping.read_sgcb(acc.sgcbs, ref), acc}

          String.contains?(item, "$GO$") ->
            {MmsGoose.read_gocb(acc.model, acc.goose_enabled?, dom, item), acc}

          String.contains?(item, "$MS$") or String.contains?(item, "$US$") ->
            {MmsSv.read_svcb(acc.model, dom, item), acc}

          String.contains?(item, "$CO$") and String.ends_with?(item, "$SBO") ->
            [ln, "CO", dn | _] = String.split(item, "$")
            {r, nc} = Control.handle_sbo_read(acc.controls, "#{dom}/#{ln}.#{dn}", cid)
            {r, %{acc | controls: nc}}

          ds = lookup_ds(acc, dom, item) ->
            {{:ok,
              MmsValue.new_array(
                Enum.map(
                  ds.entries,
                  &Map.get(acc.values, &1.variable_name, MmsValue.new_boolean(false))
                )
              )}, acc}

          true ->
            {MmsMapping.read_structured_or_leaf(acc.mms_index, acc.values, ref), acc}
        end
      end)

    {:reply, res, ns}
  end

  def handle_call({:mms_write, %{variables: vars, values: vals}, cid}, _from, s) do
    {res, ns} =
      Enum.zip(vars, vals)
      |> Enum.map_reduce(s, fn {{dom, item}, val}, acc ->
        ref = if dom, do: "#{dom}/#{item}", else: item

        cond do
          String.contains?(item, "$RP$") or String.contains?(item, "$BR$") ->
            {r, rcbs, rpts} = Reporting.write_rcb(acc.rcbs, ref, val, cid, acc.model, acc.values)
            dispatch_reports(acc.mms_server, rpts)
            {r, %{acc | rcbs: rcbs}}

          String.contains?(item, "$SP$SGCB") ->
            {r, sgcbs} = MmsMapping.write_sgcb(acc.sgcbs, ref, val, cid)
            {r, %{acc | sgcbs: sgcbs}}

          String.contains?(item, "$GO$") ->
            if String.ends_with?(item, "$GoEna") and match?(%MmsValue{type: :boolean}, val),
              do: {:ok, %{acc | goose_enabled?: val.value}},
              else: {{:error, 3}, acc}

          String.contains?(item, "$MS$") or String.contains?(item, "$US$") ->
            if String.ends_with?(item, "$SvEna") and match?(%MmsValue{type: :boolean}, val),
              do: {:ok, acc},
              else: {{:error, 3}, acc}

          String.contains?(item, "$CO$") and
              (String.ends_with?(item, "$Oper") or String.ends_with?(item, "$SBOw") or
                 String.ends_with?(item, "$Cancel")) ->
            parts = String.split(item, "$")

            {r, nc, eff} =
              Control.handle_write(
                acc.controls,
                "#{dom}/#{Enum.at(parts, 0)}.#{Enum.at(parts, 2)}",
                List.last(parts),
                val,
                cid,
                acc.telemetry_context
              )

            {r, apply_ctl_effects(%{acc | controls: nc}, eff)}

          true ->
            case Map.get(acc.mms_index, ref) do
              nil ->
                {{:error, 10}, acc}

              attr_ref ->
                ok? =
                  case Map.get(acc.write_handlers, attr_ref),
                    do: (
                      nil -> :ok
                      f -> f.(attr_ref, val)
                    )

                if ok? == :ok do
                  nv = Map.put(acc.values, attr_ref, val)

                  {rcbs, rpts} =
                    Reporting.notify_attribute_update(
                      acc.rcbs,
                      attr_ref,
                      :data_changed,
                      acc.model,
                      nv
                    )

                  dispatch_reports(acc.mms_server, rpts)
                  :ets.insert(acc.ets_table, {{:val, attr_ref}, val})
                  {:ok, %{acc | values: nv, rcbs: rcbs}}
                else
                  {{:error, 3}, acc}
                end
            end
        end
      end)

    {:reply, res, ns}
  end

  def handle_call({:mms_define_list, %{domain: d, name: n, variables: vars}}, _from, s) do
    entries =
      Enum.map(vars, fn {vd, vi} ->
        %DataSetEntry{
          variable_name: Map.get(s.mms_index, if(vd, do: "#{vd}/#{vi}", else: vi), vi)
        }
      end)

    {:reply, :ok,
     %{
       s
       | dynamic_datasets:
           Map.put(s.dynamic_datasets, if(d, do: "#{d}/#{n}", else: n), %DataSet{
             logical_device_name: d,
             name: n,
             entries: entries
           })
     }}
  end

  def handle_call({:mms_delete_list, %{domain: d, name: n}}, _from, s) do
    k = if d, do: "#{d}/#{n}", else: n

    if Map.has_key?(s.dynamic_datasets, k),
      do: {:reply, 1, %{s | dynamic_datasets: Map.delete(s.dynamic_datasets, k)}},
      else: {:reply, 0, s}
  end

  def handle_call({:mms_get_list_attrs, %{domain: d, name: n}}, _from, s) do
    case lookup_ds(s, d, n) do
      nil ->
        {:reply, {:error, 10}, s}

      ds ->
        rev = Map.new(s.mms_index, fn {m, a} -> {a, m} end)

        vars =
          Enum.map(ds.entries, fn e ->
            case String.split(Map.get(rev, e.variable_name, e.variable_name), "/", parts: 2),
              do: (
                [dom, it] -> {dom, it}
                [it] -> {nil, it}
              )
          end)

        {:reply,
         {:ok,
          %{
            deletable: Map.has_key?(s.dynamic_datasets, if(d, do: "#{d}/#{n}", else: n)),
            variables: vars
          }}, s}
    end
  end

  def handle_call({:mms_get_var_attrs, %{domain: d, item: i}}, _from, s) do
    case MmsMapping.build_type_spec(s.mms_index, s.values, if(d, do: "#{d}/#{i}", else: i)) do
      nil -> {:reply, {:error, 10}, s}
      spec -> {:reply, {:ok, spec}, s}
    end
  end

  def handle_call({:mms_file, :file_open, %{filename: f, initial_position: p}}, _from, s),
    do:
      case(MmsFileService.file_open(s.file_server, f, p),
        do: (
          {{:ok, id, sz}, fs} ->
            {:reply, {:ok, %{frsm_id: id, file_size: sz}}, %{s | file_server: fs}}

          {e, fs} ->
            {:reply, e, %{s | file_server: fs}}
        )
      )

  def handle_call({:mms_file, :file_read, %{frsm_id: id}}, _from, s),
    do:
      case(MmsFileService.file_read(s.file_server, id),
        do: (
          {{:ok, d, m}, fs} ->
            {:reply, {:ok, %{data: d, more_follows: m}}, %{s | file_server: fs}}

          {e, fs} ->
            {:reply, e, %{s | file_server: fs}}
        )
      )

  def handle_call({:mms_file, :file_close, %{frsm_id: id}}, _from, s),
    do:
      case(MmsFileService.file_close(s.file_server, id),
        do: (
          {:ok, fs} -> {:reply, {:ok, %{}}, %{s | file_server: fs}}
          {e, fs} -> {:reply, e, %{s | file_server: fs}}
        )
      )

  def handle_call({:mms_file, :file_delete, %{filename: f}}, _from, s),
    do:
      case(MmsFileService.file_delete(s.file_server, f),
        do: (
          {:ok, fs} -> {:reply, {:ok, %{}}, %{s | file_server: fs}}
          {e, fs} -> {:reply, e, %{s | file_server: fs}}
        )
      )

  def handle_call({:mms_file, :file_directory, %{path: p}}, _from, s),
    do:
      with(
        {:ok, e} <- MmsFileService.file_directory(s.file_server, p),
        do: {:reply, {:ok, %{entries: e, more_follows: false}}, s}
      )

  def handle_call({:mms_file, :obtain_file, %{destination_file: dst}}, _from, s),
    do:
      {:reply, {:ok, %{}}, %{s | file_server: MmsFileService.put_file(s.file_server, dst, <<>>)}}

  def handle_call({:mms_journal, p}, _from, s) do
    {:ok, e} =
      if p[:after_entry_id],
        do:
          MemoryLogStorage.get_entries_after(
            s.log_storage,
            p[:start_time_ms] || 0,
            p[:after_entry_id]
          ),
        else:
          MemoryLogStorage.get_entries(
            s.log_storage,
            p[:start_time_ms] || 0,
            p[:end_time_ms] || 0
          )

    {:reply, e, s}
  end

  @impl true
  def handle_info({:mms_conn, ev, cid}, s) do
    if is_function(s.connection_handler, 2), do: s.connection_handler.(ev, cid)
    {:noreply, s}
  end

  def handle_info(:integrity_tick, s) do
    if MmsServer.is_running(s.mms_server) do
      {rcbs, rpts} =
        Enum.reduce(s.rcbs, {s.rcbs, []}, fn {ref, inst}, {ar, ap} ->
          if inst.rpt_ena and inst.intg_pd > 0 do
            {r2, p2} = Reporting.trigger_integrity(ar, ref, s.model, s.values)
            {r2, ap ++ p2}
          else
            {ar, ap}
          end
        end)

      dispatch_reports(s.mms_server, rpts)
      it = Process.send_after(self(), :integrity_tick, 1000)
      {:noreply, %{s | rcbs: rcbs, integrity_timer: it}}
    else
      {:noreply, %{s | integrity_timer: nil}}
    end
  end

  def handle_info(:goose_tick, s) do
    if MmsServer.is_running(s.mms_server) do
      {pubs, next_delay} =
        if s.goose_enabled?,
          do: MmsGoose.publish_all(s.goose_publishers, s.model, s.values),
          else: {s.goose_publishers, 5000}

      gt = Process.send_after(self(), :goose_tick, next_delay)
      {:noreply, %{s | goose_publishers: pubs, goose_timer: gt}}
    else
      {:noreply, %{s | goose_timer: nil}}
    end
  end

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}

  defp dispatch_reports(srv, rpts),
    do:
      Enum.each(rpts, fn {target, values, metadata} ->
        MmsServer.send_information_report(srv, target, "RPT", values, metadata)
      end)

  defp apply_ctl_effects(s, effects) do
    Enum.reduce(effects, s, fn
      {:update_status, do_ref, val}, acc ->
        st = "#{do_ref}.stVal"

        if Map.has_key?(acc.values, st) do
          nv = Map.put(acc.values, st, val)
          :ets.insert(acc.ets_table, {{:val, st}, val})

          {rcbs, rpts} =
            Reporting.notify_attribute_update(acc.rcbs, st, :data_changed, acc.model, nv)

          dispatch_reports(acc.mms_server, rpts)
          %{acc | values: nv, rcbs: rcbs}
        else
          acc
        end

      {:command_termination, cid, do_ref, ok?, cause}, acc ->
        MmsServer.send_information_report(
          acc.mms_server,
          cid,
          String.replace(do_ref, ".", "$") <> if(ok?, do: "$CO$Oper", else: "$LastApplError"),
          [MmsValue.new_visible_string(do_ref), MmsValue.new_integer(cause)]
        )

        acc
    end)
  end

  defp lookup_ds(s, dom, item) do
    k = if dom, do: "#{dom}/#{item}", else: item

    Map.get(s.dynamic_datasets, k) || Model.lookup_data_set(s.model, k) ||
      Enum.find_value(s.model.logical_devices, fn ld ->
        if (ld.ld_name || ld.name) == dom do
          Enum.find_value(ld.logical_nodes, fn ln ->
            Enum.find(ln.data_sets, &("#{ln.name}$#{&1.name}" == item))
          end)
        end
      end)
  end

  defp maybe_log(%IedModel{logical_devices: lds}, ls, ref, val) do
    if is_pid(ls) and
         Enum.any?(lds, fn ld ->
           Enum.any?(ld.logical_nodes, fn ln -> Enum.any?(ln.lcbs, & &1.log_ena) end)
         end) do
      {:ok, eid} = MemoryLogStorage.add_entry(ls, System.os_time(:millisecond))
      MemoryLogStorage.add_entry_data(ls, eid, ref, val, 1)
    end
  end
end
