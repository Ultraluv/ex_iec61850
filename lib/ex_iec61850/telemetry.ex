defmodule ExIEC61850.Telemetry do
  @moduledoc """
  Telemetry instrumentation for `ExIEC61850` using `:telemetry ~> 1.4`.

  ## Events

  ### Client (`ExIEC61850.IEC61850.Client.IedConnection`)
  - `[:ex_iec61850, :client, :connect, :start | :stop | :exception]`
  - `[:ex_iec61850, :client, :connection, :closed]`
  - `[:ex_iec61850, :client, :request, :start | :stop | :exception]`
  - `[:ex_iec61850, :client, :report, :received]`
  - `[:ex_iec61850, :client, :control, :operate | :select | :cancel]`

  ### Server (`ExIEC61850.IEC61850.Server.Impl.IedServer`)
  - `[:ex_iec61850, :server, :start]`
  - `[:ex_iec61850, :server, :stop]`
  - `[:ex_iec61850, :server, :connection, :opened | :closed]`
  - `[:ex_iec61850, :server, :attribute, :updated]`
  - `[:ex_iec61850, :server, :control, :executed]`
  - `[:ex_iec61850, :server, :report, :sent]`

  ### MMS (`ExIEC61850.Mms.*`)
  - `[:ex_iec61850, :mms, :pdu, :sent | :received]`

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
