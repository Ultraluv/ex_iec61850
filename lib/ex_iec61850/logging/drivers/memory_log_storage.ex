defmodule ExIEC61850.Logging.Drivers.MemoryLogStorage do
  @moduledoc "In-memory GenServer implementation of `ExIEC61850.Logging.LogStorage`."
  use GenServer
  @behaviour ExIEC61850.Logging.LogStorage

  defstruct max_entries: 1000, next_id: 1, entries: []

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts)
  @impl true
  def add_entry(p, ts), do: GenServer.call(p, {:add_entry, ts})
  @impl true
  def add_entry_data(p, id, ref, val, rc), do: GenServer.call(p, {:add_data, id, ref, val, rc})
  @impl true
  def get_entries(p, s, e), do: GenServer.call(p, {:get, s, e})
  @impl true
  def get_entries_after(p, s, aid), do: GenServer.call(p, {:get_after, s, aid})
  @impl true
  def get_oldest_and_newest_entries(p), do: GenServer.call(p, :oldest_newest)

  @impl true
  def init(opts), do: {:ok, %__MODULE__{max_entries: Keyword.get(opts, :max_entries, 1000)}}

  @impl true
  def handle_call({:add_entry, ts}, _f, s) do
    id = s.next_id

    {:reply, {:ok, id},
     %{
       s
       | next_id: id + 1,
         entries:
           (s.entries ++ [%{entry_id: id, timestamp: ts, data: []}]) |> Enum.take(-s.max_entries)
     }}
  end

  def handle_call({:add_data, id, ref, val, rc}, _f, s) do
    {:reply, :ok,
     %{
       s
       | entries:
           Enum.map(s.entries, fn
             %{entry_id: ^id} = e ->
               %{e | data: e.data ++ [%{data_ref: ref, value: val, reason_code: rc}]}

             e ->
               e
           end)
     }}
  end

  def handle_call({:get, st, en}, _f, s),
    do:
      {:reply,
       {:ok, Enum.filter(s.entries, &(&1.timestamp >= st and (en == 0 or &1.timestamp <= en)))},
       s}

  def handle_call({:get_after, st, aid}, _f, s),
    do: {:reply, {:ok, Enum.filter(s.entries, &(&1.timestamp >= st and &1.entry_id > aid))}, s}

  def handle_call(:oldest_newest, _f, %{entries: []} = s),
    do: {:reply, {:ok, %{oldest_id: nil, oldest_time: nil, newest_id: nil, newest_time: nil}}, s}

  def handle_call(:oldest_newest, _f, %{entries: [f | _] = l} = s),
    do:
      {:reply,
       {:ok,
        %{
          oldest_id: f.entry_id,
          oldest_time: f.timestamp,
          newest_id: List.last(l).entry_id,
          newest_time: List.last(l).timestamp
        }}, s}

  @impl true
  def code_change(_old_vsn, state, _extra), do: {:ok, state}
end
