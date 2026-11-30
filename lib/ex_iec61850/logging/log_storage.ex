defmodule ExIEC61850.Logging.LogStorage do
  @moduledoc "Behaviour for IEC 61850 journal/log storage backends."
  @callback add_entry(pid(), non_neg_integer()) :: {:ok, non_neg_integer()}
  @callback add_entry_data(pid(), non_neg_integer(), String.t(), term(), non_neg_integer()) :: :ok
  @callback get_entries(pid(), non_neg_integer(), non_neg_integer()) :: {:ok, list(map())}
  @callback get_entries_after(pid(), non_neg_integer(), non_neg_integer()) :: {:ok, list(map())}
  @callback get_oldest_and_newest_entries(pid()) :: {:ok, map()}
end
