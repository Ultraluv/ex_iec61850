defmodule ExIEC61850 do
  @moduledoc """
  Pure Elixir implementation of the IEC 61850 protocol stack.

  This top-level module provides ergonomic entrypoints for the most common client,
  server, control, and model-parsing workflows while delegating to the full
  layered protocol stack under `ExIEC61850.*`.

  ## Quick Start

      # Start an IED server from an SCL (.icd/.cid/.scd) or .cfg file, or an %IedModel{}
      {:ok, server} = ExIEC61850.start_server("tools/model_generator/sample_model.icd", port: 10102)

      # Connect a client (with optional :tls, :password, :name, :closed_handler)
      {:ok, conn} = ExIEC61850.connect("127.0.0.1", 10102)
      {:ok, lds} = ExIEC61850.logical_devices(conn)
      {:ok, val} = ExIEC61850.read(conn, "simpleIOGenericIO/GGIO1.AnIn1.mag.f", :mx)
      :ok = ExIEC61850.disconnect(conn)
      :ok = ExIEC61850.stop_server(server)
  """

  alias ExIEC61850.IEC61850.Client.{ClientControl, IedConnection, ReconnectWorker}
  alias ExIEC61850.IEC61850.Server.Impl.{IedServer, IedServerConfig}
  alias ExIEC61850.IEC61850.Server.Model.{ConfigFileParser, IedModel, SclParser}
  alias ExIEC61850.Mms.IsoCommon.IsoConnectionParameters
  alias ExIEC61850.Mms.IsoMms.Common.MmsValue

  @doc "Returns the current `ExIEC61850` package version string."
  @spec version() :: String.t()
  def version, do: "0.1.4"

  # ---------------------------------------------------------------------------
  # Client Facade
  # ---------------------------------------------------------------------------

  @doc """
  Creates and connects an IEC 61850 client to `host:port`.

  ## Options
  - `:tls` - Erlang `:ssl` client options list (enables TLS)
  - `:password` - ACSE password string for authentication
  - `:name` - Optional `GenServer` process registration name
  - `:closed_handler` - `fn reason -> ... end` invoked on passive disconnect
  """
  @spec connect(String.t(), :inet.port_number(), keyword()) :: {:ok, pid()} | {:error, term()}
  def connect(host, port \\ 102, opts \\ []) when is_binary(host) and is_integer(port) do
    tls = Keyword.get(opts, :tls) || Keyword.get(opts, :tls_options)
    pwd = Keyword.get(opts, :password)

    params = %IsoConnectionParameters{
      hostname: host,
      tcp_port: port,
      password: pwd,
      auth_mechanism:
        cond do
          tls != nil -> :tls
          is_binary(pwd) -> :password
          true -> :none
        end,
      tls_options: tls
    }

    conn_opts = [params: params] ++ Keyword.take(opts, [:name, :telemetry_context])

    with {:ok, conn} <- IedConnection.create(conn_opts),
         :ok <- maybe_install_closed_handler(conn, Keyword.get(opts, :closed_handler)),
         :ok <- IedConnection.connect(conn, host, port) do
      {:ok, conn}
    else
      {:error, _} = err -> err
    end
  end

  @doc "Closes an active client connection."
  @spec disconnect(GenServer.server()) :: :ok
  def disconnect(conn), do: IedConnection.close(conn)

  @doc "Starts a supervisor-friendly auto-reconnecting client worker (`ReconnectWorker`)."
  @spec start_reconnect_client(keyword()) :: GenServer.on_start()
  def start_reconnect_client(opts), do: ReconnectWorker.start_link(opts)

  @doc "Lists Logical Devices exposed by the connected IED server."
  @spec logical_devices(GenServer.server()) :: {:ok, [String.t()]} | {:error, term()}
  def logical_devices(conn), do: IedConnection.get_logical_device_list(conn)

  @doc "Reads an IEC 61850 object/attribute reference with the given Functional Constraint."
  @spec read(GenServer.server(), String.t(), atom()) :: {:ok, MmsValue.t()} | {:error, term()}
  def read(conn, ref, fc), do: IedConnection.read_object(conn, ref, fc)

  @doc "Writes a native Elixir value or `%MmsValue{}` to an IEC 61850 attribute reference."
  @spec write(GenServer.server(), String.t(), atom(), term()) :: :ok | {:error, term()}
  def write(conn, ref, fc, value),
    do: IedConnection.write_object(conn, ref, fc, to_mms_value(value))

  @doc "Executes a direct or SBOw `Operate` command on a controllable DataObject (e.g. `LD/XCBR1.Pos`)."
  @spec operate(GenServer.server(), String.t(), term()) :: :ok | {:error, term()}
  def operate(conn, do_ref, value) do
    with {:ok, ctl} <- ClientControl.create(do_ref, conn) do
      ClientControl.operate(ctl, to_mms_value(value))
    end
  end

  # ---------------------------------------------------------------------------
  # Server & Model Facade
  # ---------------------------------------------------------------------------

  @doc """
  Starts an IEC 61850 server from an `%IedModel{}` or an SCL (`.icd`/`.cid`/`.scd`) / `.cfg` file path.

  ## Options
  - `:port` - TCP/TLS listening port (default `102`)
  - `:bind_ip` - Optional IPv4 address tuple (e.g. `{127, 0, 0, 1}`) to restrict listening
  - `:config` - Optional `%IedServerConfig{}` struct
  - `:tls` / `:tls_options` - Erlang `:ssl` server options list
  - `:authenticator` - `fn password -> boolean() end` or `{mod, fun, args}`
  - `:file_root` - Root directory for MMS file service
  - `:name` - Optional `GenServer` process registration name
  """
  @spec start_server(IedModel.t() | Path.t(), keyword()) :: {:ok, pid()} | {:error, term()}
  def start_server(model_or_path, opts \\ [])

  def start_server(path, opts) when is_binary(path) do
    parser = if String.ends_with?(path, ".cfg"), do: &parse_cfg/1, else: &parse_scl/1

    with {:ok, model} <- parser.(path) do
      start_server(model, opts)
    end
  end

  def start_server(%IedModel{} = model, opts) when is_list(opts) do
    port = Keyword.get(opts, :port, 102)

    server_opts =
      opts
      |> Keyword.delete(:port)
      |> then(fn o ->
        case Keyword.pop(o, :tls) do
          {nil, rest} -> rest
          {tls, rest} -> Keyword.put_new(rest, :tls_options, tls)
        end
      end)

    with {:ok, server} <- IedServer.create(model, server_opts),
         :ok <- IedServer.start(server, port) do
      {:ok, server}
    end
  end

  @doc "Stops a running IEC 61850 server."
  @spec stop_server(GenServer.server()) :: :ok
  def stop_server(server), do: IedServer.stop(server)

  @doc "Updates a server attribute value using a native Elixir value or `%MmsValue{}`."
  @spec update_value(GenServer.server(), String.t(), term()) :: :ok
  def update_value(server, ref, value),
    do: IedServer.update_attribute_value(server, ref, to_mms_value(value))

  @doc "Creates an `%IedServerConfig{}` struct."
  @spec server_config(keyword()) :: IedServerConfig.t()
  def server_config(opts \\ []), do: IedServerConfig.create(opts)

  @doc "Parses an SCL (`.icd`/`.cid`/`.scd`) file into an `%IedModel{}`."
  @spec parse_scl(Path.t()) :: {:ok, IedModel.t()} | {:error, term()}
  def parse_scl(path), do: SclParser.parse_file(path)

  @doc "Parses a `.cfg` model file into an `%IedModel{}`."
  @spec parse_cfg(Path.t()) :: {:ok, IedModel.t()} | {:error, term()}
  def parse_cfg(path), do: ConfigFileParser.create_model_from_config_file(path)

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp maybe_install_closed_handler(_conn, nil), do: :ok

  defp maybe_install_closed_handler(conn, fun),
    do: IedConnection.install_connection_closed_handler(conn, fun)

  defp to_mms_value(%MmsValue{} = v), do: v
  defp to_mms_value(v) when is_boolean(v), do: MmsValue.new_boolean(v)
  defp to_mms_value(v) when is_integer(v), do: MmsValue.new_integer(v)
  defp to_mms_value(v) when is_float(v), do: MmsValue.new_float(v)
  defp to_mms_value(v) when is_binary(v), do: MmsValue.new_visible_string(v)
end
