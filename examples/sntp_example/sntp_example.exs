# Example: sntp example
# Usage: mix run examples/sntp_example/sntp_example.exs [ntp_server_ip]
alias ExIEC61850.Sntp.SntpClient

server_ip = System.argv() |> List.first("127.0.0.1")
{:ok, sntp} = SntpClient.create()
:ok = SntpClient.add_server(sntp, server_ip, 123)
:ok = SntpClient.set_user_callback(sntp, fn synced? -> IO.puts("SNTP synced=#{synced?}") end)
:ok = SntpClient.start(sntp)
Process.sleep(5000)
:ok = SntpClient.stop(sntp)
