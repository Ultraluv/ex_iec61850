defmodule ExIEC61850.IEC61850.Server.MmsMapping.MmsGoose do
  @moduledoc "IEC 61850 server GOOSE control block publishing integration."

  alias ExIEC61850.Goose.GoosePublisher
  alias ExIEC61850.IEC61850.Server.Model
  alias ExIEC61850.IEC61850.Server.Model.IedModel
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  def init_publishers(%IedModel{logical_devices: lds}, iface) do
    for ld <- lds, ln <- ld.logical_nodes, gcb <- ln.gcbs, into: %{} do
      ref = "#{ld.ld_name || ld.name}/#{ln.name}$GO$#{gcb.name}"
      min_time = max(gcb.min_time || 4, 1)
      max_time = max(gcb.max_time || 5000, min_time)

      pub =
        GoosePublisher.create(gcb.address, iface)
        |> GoosePublisher.set_go_cb_ref(ref)
        |> GoosePublisher.set_data_set_ref(gcb.data_set_name)
        |> GoosePublisher.set_go_id(gcb.app_id)
        |> GoosePublisher.set_conf_rev(gcb.conf_rev)
        |> GoosePublisher.set_time_allowed_to_live(max_time * 2)

      {ref,
       %{
         ds_name: gcb.data_set_name,
         pub: pub,
         min_time: min_time,
         max_time: max_time,
         current_interval: max_time,
         last_values: nil
       }}
    end
  end

  @doc """
  Publishes GOOSE frames immediately for any GoCB whose dataset values changed,
  incrementing `stNum` and resetting its retransmission interval to `min_time`
  per IEC 61850-8-1 exponential backoff retransmission.
  """
  def publish_on_change(pubs, _model, _values) when map_size(pubs) == 0, do: {pubs, nil}

  def publish_on_change(pubs, model, values) do
    {updated, min_delay} =
      Enum.reduce(pubs, {%{}, nil}, fn {ref, entry}, {acc, delay} ->
        vals = resolve_dataset_values(model, entry.ds_name, values)

        if vals != entry.last_values do
          pub =
            if entry.last_values == nil,
              do: entry.pub,
              else: GoosePublisher.increase_st_num(entry.pub)

          pub = GoosePublisher.set_time_allowed_to_live(pub, entry.min_time * 2)
          {:ok, upd_pub, _} = GoosePublisher.publish(pub, vals)

          new_entry = %{
            entry
            | pub: upd_pub,
              current_interval: entry.min_time,
              last_values: vals
          }

          next_delay = if delay == nil, do: entry.min_time, else: min(delay, entry.min_time)
          {Map.put(acc, ref, new_entry), next_delay}
        else
          {Map.put(acc, ref, entry), delay}
        end
      end)

    {updated, min_delay}
  end

  @doc """
  Publishes periodic GOOSE retransmissions and doubles each GoCB's interval
  up to `max_time` (`MinTime -> 2*MinTime -> ... -> MaxTime`).
  """
  def publish_all(pubs, _model, _values) when map_size(pubs) == 0, do: {pubs, 5000}

  def publish_all(pubs, model, values) do
    {updated, min_delay} =
      Enum.reduce(pubs, {%{}, nil}, fn {ref, entry}, {acc, delay} ->
        vals = resolve_dataset_values(model, entry.ds_name, values)
        next_interval = min(entry.current_interval * 2, entry.max_time)
        pub = GoosePublisher.set_time_allowed_to_live(entry.pub, next_interval * 2)
        {:ok, upd_pub, _} = GoosePublisher.publish(pub, vals)

        new_entry = %{
          entry
          | pub: upd_pub,
            current_interval: next_interval,
            last_values: vals
        }

        next_delay = if delay == nil, do: next_interval, else: min(delay, next_interval)
        {Map.put(acc, ref, new_entry), next_delay}
      end)

    {updated, min_delay || 5000}
  end

  defp resolve_dataset_values(model, ds_name, values) do
    case Model.lookup_data_set(model, ds_name) do
      nil ->
        []

      ds ->
        Enum.map(ds.entries, &Map.get(values, &1.variable_name, MmsValue.new_boolean(false)))
    end
  end

  def read_gocb(model, goose_enabled?, dom, item) do
    gcb_name = item |> String.split("$") |> Enum.at(2)

    gcb =
      model.logical_devices
      |> Enum.filter(&((&1.ld_name || &1.name) == dom))
      |> Enum.flat_map(& &1.logical_nodes)
      |> Enum.flat_map(& &1.gcbs)
      |> Enum.find(&(&1.name == gcb_name))

    case gcb do
      nil ->
        {:error, 10}

      g ->
        {:ok,
         MmsValue.new_structure([
           MmsValue.new_boolean(goose_enabled?),
           MmsValue.new_visible_string(g.app_id || ""),
           MmsValue.new_visible_string(g.data_set_name || ""),
           MmsValue.new_unsigned(g.conf_rev),
           MmsValue.new_boolean(false)
         ])}
    end
  end
end
