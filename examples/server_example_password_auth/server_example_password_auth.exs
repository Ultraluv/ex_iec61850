# Example: server example password auth
# Usage: mix run examples/server_example_password_auth/server_example_password_auth.exs [port]

alias ExIEC61850.IEC61850.Server.Model.{Cdc, DynamicModel}
alias ExIEC61850.IEC61850.Server.Impl.IedServer

port = Enum.at(System.argv(), 0, "102") |> String.to_integer()

model = DynamicModel.create_ied_model("simpleIO")
{model, ld} = DynamicModel.create_logical_device("GenericIO", model)
{ld, ln} = DynamicModel.create_logical_node("GGIO1", ld)
{ln, _} = Cdc.mv_create("AnIn1", ln)
{ln, _} = Cdc.spc_create("SPCSO1", ln)
ld = %{ld | logical_nodes: [ln]}
model = %{model | logical_devices: [ld]}

valid_passwords = MapSet.new(["user1@testpw", "user2@testpw"])

authenticator = fn
  pw when is_binary(pw) -> MapSet.member?(valid_passwords, pw)
  _ -> false
end

{:ok, server} = IedServer.create(model, authenticator: authenticator)
:ok = IedServer.start(server, port)
IO.puts("server_example_password_auth listening on port #{port}")
IO.puts("Allowed passwords: user1@testpw, user2@testpw")
Process.sleep(:infinity)
