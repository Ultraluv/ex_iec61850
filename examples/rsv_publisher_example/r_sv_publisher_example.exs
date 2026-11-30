# Example: rsv publisher example
# Usage: mix run examples/rsv_publisher_example/r_sv_publisher_example.exs [remote_ip] [port]
alias ExIEC61850.RSession.RSession
alias ExIEC61850.RSession.RSession.RSession.PayloadElement

{ip, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, rs} = RSession.create(remote_address: ip, remote_port: port)
:ok = RSession.set_local_address(rs, "0.0.0.0", 0)
:ok = RSession.start(rs)

:ok =
  RSession.send_message(rs, [
    %PayloadElement{app_id: 0x4000, payload_type: 0x82, payload: <<0, 1, 2, 3>>}
  ])

IO.puts("rsv_publisher_example sent R-SV message to #{ip}:#{port}")
:ok = RSession.stop(rs)
