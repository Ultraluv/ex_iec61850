defmodule ExIEC61850.Telemetry do
  @moduledoc """
  Telemetry instrumentation for `ExIEC61850` using `:telemetry ~> 1.4`.

  ## Events

  ### Client (`ExIEC61850.IEC61850.Client.IedConnection`)
  - `[:ex_iec61850, :client, :connect, :start | :stop | :exception]`
  - `[:ex_iec61850, :client, :connection, :attempt | :closed]`
  - `[:ex_iec61850, :client, :reconnect, :scheduled]`
  - `[:ex_iec61850, :client, :rcb, :result]`
  - `[:ex_iec61850, :client, :request, :start | :stop | :exception]`
  - `[:ex_iec61850, :client, :report, :received | :disposition | :segment]`
  - `[:ex_iec61850, :client, :control, :operate | :select | :cancel]`

  ### Server (`ExIEC61850.IEC61850.Server.Impl.IedServer`)
  - `[:ex_iec61850, :server, :start]`
  - `[:ex_iec61850, :server, :stop]`
  - `[:ex_iec61850, :server, :connection, :opened | :closed]`
  - `[:ex_iec61850, :server, :attribute, :updated]`
  - `[:ex_iec61850, :server, :control, :executed]`
  - `[:ex_iec61850, :server, :report, :sent]` (legacy generation event for attribute updates)
  - `[:ex_iec61850, :server, :report, :generated | :buffered | :evicted]`
  - `[:ex_iec61850, :server, :report, :replay_selected | :cursor | :buffer_cleared]`
  - `[:ex_iec61850, :server, :report, :send_result]`

  `:replay_selected` records the number of buffered entries selected. Its `:replay_id`
  links the batch to individual `:send_result` events. A successful send records
  acceptance by the local TCP/TLS socket. `:no_target` records a delivery with no
  matching socket.

  ### MMS (`ExIEC61850.Mms.*`)
  - `[:ex_iec61850, :mms, :pdu, :sent | :received]`
  - `[:ex_iec61850, :mms, :request, :stop]`
  - `[:ex_iec61850, :mms, :response, :unmatched]`

  Client `:connection_id` identifies the connection process. A fresh `:session_id`
  identifies each association attempt. Correlate MMS events by session and invoke ID.
  `:duration` is in native monotonic units and `:delay_ms` is in milliseconds.
  Timed-out requests return `{:error, :timeout}`. The client retains up to 1,024
  timed-out invoke IDs per session for late response classification.

  Subscribe to both client report events to count registered reports and reports
  without a registered handler. `:received` includes `:result` and sends one event
  per registered report, even when the raw global callback is installed as well.
  Optional header fields are included only when decoded. A registered report with
  an invalid payload can still reach the callback with the parser's fallback value.

  ### GOOSE (`ExIEC61850.Goose.*`)
  - `[:ex_iec61850, :goose, :publish]`
  - `[:ex_iec61850, :goose, :receive]`

  ### Sampled Values (`ExIEC61850.SampledValues.*`)
  - `[:ex_iec61850, :sv, :publish]`
  - `[:ex_iec61850, :sv, :receive]`

  ### R-Session (`ExIEC61850.RSession.*`)
  - `[:ex_iec61850, :r_session, :sent | :received]`
  """

  require Logger

  @events [
    [:ex_iec61850, :client, :connection, :attempt],
    [:ex_iec61850, :client, :reconnect, :scheduled],
    [:ex_iec61850, :client, :rcb, :result],
    [:ex_iec61850, :client, :report, :disposition],
    [:ex_iec61850, :client, :report, :segment],
    [:ex_iec61850, :mms, :request, :stop],
    [:ex_iec61850, :mms, :response, :unmatched],
    [:ex_iec61850, :server, :report, :generated],
    [:ex_iec61850, :server, :report, :buffered],
    [:ex_iec61850, :server, :report, :evicted],
    [:ex_iec61850, :server, :report, :replay_selected],
    [:ex_iec61850, :server, :report, :buffer_cleared],
    [:ex_iec61850, :server, :report, :cursor],
    [:ex_iec61850, :server, :report, :send_result],
    [:ex_iec61850, :client, :connect, :start],
    [:ex_iec61850, :client, :connect, :stop],
    [:ex_iec61850, :client, :connect, :exception],
    [:ex_iec61850, :client, :connection, :closed],
    [:ex_iec61850, :client, :request, :start],
    [:ex_iec61850, :client, :request, :stop],
    [:ex_iec61850, :client, :request, :exception],
    [:ex_iec61850, :client, :report, :received],
    [:ex_iec61850, :client, :control, :select],
    [:ex_iec61850, :client, :control, :operate],
    [:ex_iec61850, :client, :control, :cancel],
    [:ex_iec61850, :server, :start],
    [:ex_iec61850, :server, :stop],
    [:ex_iec61850, :server, :connection, :opened],
    [:ex_iec61850, :server, :connection, :closed],
    [:ex_iec61850, :server, :attribute, :updated],
    [:ex_iec61850, :server, :control, :executed],
    [:ex_iec61850, :server, :report, :sent],
    [:ex_iec61850, :mms, :pdu, :sent],
    [:ex_iec61850, :mms, :pdu, :received],
    [:ex_iec61850, :goose, :publish],
    [:ex_iec61850, :goose, :receive],
    [:ex_iec61850, :sv, :publish],
    [:ex_iec61850, :sv, :receive],
    [:ex_iec61850, :r_session, :sent],
    [:ex_iec61850, :r_session, :received]
  ]

  @doc """
  Returns the list of all telemetry event names emitted by `ExIEC61850`.
  """
  @spec events() :: [list(atom())]
  def events, do: @events

  @doc false
  def outcome(:ok), do: %{result: :ok}
  def outcome({:ok, _}), do: %{result: :ok}
  def outcome({:error, reason}), do: %{result: :error, reason: reason}
  def outcome(_), do: %{result: :unexpected_response}

  @doc """
  Normalizes an optional caller-supplied `telemetry_context` map to flat scalar values.
  Non-map inputs or non-scalar values are ignored to guard against high-cardinality or
  complex payloads leaking into telemetry metadata.
  """
  @spec normalize_context(term()) :: map()
  def normalize_context(ctx) when is_map(ctx) and not is_struct(ctx) do
    for {k, v} <- ctx,
        is_atom(k) or is_binary(k),
        is_binary(v) or is_atom(v) or is_number(v) or is_boolean(v),
        into: %{} do
      {k, v}
    end
  end

  def normalize_context(_), do: %{}

  @doc """
  Merges caller `telemetry_context` underneath native library `metadata` so that
  library-owned keys (`:result`, `:stage`, `:reason`, `:duration`, etc.) cannot be overwritten.
  """
  @spec merge_context(map(), map()) :: map()
  def merge_context(context, metadata) when is_map(context) and map_size(context) == 0,
    do: metadata

  def merge_context(context, metadata) when is_map(context) and is_map(metadata),
    do: Map.merge(context, metadata)

  def merge_context(_, metadata), do: metadata

  @doc """
  Executes a telemetry event with measurements and metadata.
  """
  @spec execute(list(atom()), map(), map()) :: :ok
  def execute(event, measurements \\ %{}, metadata \\ %{}) do
    :telemetry.execute(event, measurements, metadata)
  end

  @doc """
  Wraps an operation in `:telemetry.span/3`.
  """
  @spec span(list(atom()), map(), (-> {term(), map()})) :: term()
  def span(event_prefix, start_metadata, fun) when is_function(fun, 0) do
    :telemetry.span(event_prefix, start_metadata, fun)
  end

  @doc """
  Attaches a default `Logger`-based telemetry handler for debugging and observability.
  """
  @spec attach_default_logger(keyword()) :: :ok | {:error, :already_exists}
  def attach_default_logger(opts \\ []) do
    level = Keyword.get(opts, :level, :debug)
    handler_id = Keyword.get(opts, :id, "ex_iec61850-default-logger")

    :telemetry.attach_many(
      handler_id,
      @events,
      &__MODULE__.handle_event/4,
      %{level: level}
    )
  end

  @doc """
  Detaches the default telemetry logger handler.
  """
  @spec detach_default_logger(String.t()) :: :ok | {:error, :not_found}
  def detach_default_logger(handler_id \\ "ex_iec61850-default-logger") do
    :telemetry.detach(handler_id)
  end

  @doc false
  def handle_event(event, measurements, metadata, %{level: level}) do
    Logger.log(level, fn ->
      "[ExIEC61850] #{Enum.join(event, ".")} measurements=#{inspect(measurements)} metadata=#{inspect(metadata)}"
    end)
  end
end
