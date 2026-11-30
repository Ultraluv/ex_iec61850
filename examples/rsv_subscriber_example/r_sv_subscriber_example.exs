# Example: rsv subscriber example
# Usage: mix run examples/rsv_subscriber_example/r_sv_subscriber_example.exs [port]

alias ExIEC61850.RSession.RSession
alias ExIEC61850.SampledValues.SvSubscriber

port = Enum.at(System.argv(), 0, "10200") |> String.to_integer()

{:ok, session} = RSession.create()
:ok = RSession.set_local_address(session, "0.0.0.0", port)

:ok =
  RSession.set_message_handler(session, fn %{elements: elements} ->
    Enum.each(elements, fn %{payload: payload} ->
      case SvSubscriber.decode_apdu(payload) do
        {:ok, asdus} ->
          Enum.each(asdus, fn asdu ->
            IO.puts(
              "Received R-SV ASDU: svID=#{asdu.sv_id} smpCnt=#{asdu.smp_cnt} confRev=#{asdu.conf_rev}"
            )

            if byte_size(asdu.samples) >= 8 do
              <<f0::float-big-32, f1::float-big-32, _::binary>> = asdu.samples
              IO.puts("  DATA[0]=#{f0} DATA[1]=#{f1}")
            end
          end)

        {:error, reason} ->
          IO.puts("R-SV decode error: #{inspect(reason)}")
      end
    end)
  end)

:ok = RSession.start(session)
IO.puts("r_sv_subscriber_example listening for R-SV UDP packets on port #{port}...")
Process.sleep(:infinity)
