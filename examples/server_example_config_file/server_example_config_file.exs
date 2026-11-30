# Example: server example config file
# Usage: mix run examples/server_example_config_file/server_example_config_file.exs [cfg_path] [port]
alias ExIEC61850.IEC61850.Server.Model.ConfigFileParser
alias ExIEC61850.IEC61850.Server.Impl.IedServer

{cfg_path, port_str} =
  case System.argv() do
    [p, port | _] -> {p, port}
    [p] -> {p, "102"}
    [] -> {Path.join(__DIR__, "model.cfg"), "102"}
  end

{:ok, model} = ConfigFileParser.create_model_from_config_file(cfg_path)
{:ok, server} = IedServer.create(model)
:ok = IedServer.start(server, String.to_integer(port_str))
IO.puts("server_example_config_file listening on port #{port_str}")
Process.sleep(:infinity)
