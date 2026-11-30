# Example: mms utility
# Usage: mix run examples/mms_utility/mms_utility.exs [host] [port]
alias ExIEC61850.Mms.IsoMms.Client.MmsClientConnection

{host, port} =
  case System.argv() do
    [h, p | _] -> {h, String.to_integer(p)}
    [h] -> {h, 102}
    [] -> {"127.0.0.1", 102}
  end

{:ok, mms} = MmsClientConnection.create()
:ok = MmsClientConnection.connect(mms, host, port)
{:ok, id} = MmsClientConnection.identify(mms)
IO.inspect(id, label: "MMS Identify")
{:ok, domains} = MmsClientConnection.get_name_list(mms, 9, :vmd)
IO.inspect(domains, label: "MMS Domains")
:ok = MmsClientConnection.close(mms)
