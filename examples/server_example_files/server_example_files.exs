# Example: server example files
# Usage: mix run examples/server_example_files/server_example_files.exs [port] [filestore_path]
alias ExIEC61850.IEC61850.Server.Model.DynamicModel
alias ExIEC61850.IEC61850.Server.Impl.IedServer

{port_str, root} =
  case System.argv() do
    [p, r | _] -> {p, r}
    [p] -> {p, Path.join(__DIR__, "vmd-filestore")}
    [] -> {"102", Path.join(__DIR__, "vmd-filestore")}
  end

model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, lln0} = DynamicModel.create_logical_node("LLN0", ld)
ld = %{ld | logical_nodes: [lln0]}
model = %{model | logical_devices: [ld]}

{:ok, server} = IedServer.create(model, file_root: root)
:ok = IedServer.put_file(server, "README.txt", "ExIEC61850 FileServer interop test\n")
:ok = IedServer.start(server, String.to_integer(port_str))
IO.puts("server_example_files listening on port #{port_str} (root: #{root})")
Process.sleep(:infinity)
