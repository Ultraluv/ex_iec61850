defmodule ExIEC61850.Hal.Ethernet do
  @moduledoc """
  Linux Layer 2 Ethernet (`AF_PACKET` / `SOCK_RAW`) transport for GOOSE (`0x88B8`) and Sampled Values (`0x88BA`).
  Uses Erlang/OTP's `:socket` module (no C NIF required).
  """

  @ethertype_goose 0x88B8
  @ethertype_sv 0x88BA
  @ethertype_vlan 0x8100

  def ethertype_goose, do: @ethertype_goose
  def ethertype_sv, do: @ethertype_sv

  @doc """
  Reads the Linux interface index from `/sys/class/net/<interface>/ifindex`.
  """
  @spec get_interface_index(String.t()) :: {:ok, non_neg_integer()} | {:error, term()}
  def get_interface_index(interface_name) when is_binary(interface_name) do
    case File.read("/sys/class/net/#{interface_name}/ifindex") do
      {:ok, content} -> {:ok, content |> String.trim() |> String.to_integer()}
      err -> err
    end
  end

  @doc """
  Reads the 6-byte MAC address from `/sys/class/net/<interface>/address`.
  """
  @spec get_interface_mac(String.t()) :: {:ok, binary()} | {:error, term()}
  def get_interface_mac(interface_name) when is_binary(interface_name) do
    case File.read("/sys/class/net/#{interface_name}/address") do
      {:ok, content} ->
        mac =
          content
          |> String.trim()
          |> String.split(":")
          |> Enum.map(&String.to_integer(&1, 16))
          |> :erlang.list_to_binary()

        {:ok, mac}

      err ->
        err
    end
  end

  @doc """
  Encodes an IEEE 802.3 / 802.1Q Ethernet frame for GOOSE or SV.
  """
  @spec encode_frame(binary(), binary(), non_neg_integer(), binary(), keyword()) :: binary()
  def encode_frame(dst_mac, src_mac, ethertype, payload, opts \\ [])
      when byte_size(dst_mac) == 6 and byte_size(src_mac) == 6 do
    case Keyword.get(opts, :vlan_id) do
      nil ->
        <<dst_mac::binary, src_mac::binary, ethertype::unsigned-big-16, payload::binary>>

      vlan_id ->
        prio = Keyword.get(opts, :vlan_priority, 4)
        tci = Bitwise.bor(Bitwise.bsl(prio, 13), Bitwise.band(vlan_id, 0x0FFF))

        <<dst_mac::binary, src_mac::binary, @ethertype_vlan::unsigned-big-16,
          tci::unsigned-big-16, ethertype::unsigned-big-16, payload::binary>>
    end
  end

  @doc """
  Decodes an Ethernet frame (with or without 802.1Q VLAN tag).
  """
  @spec decode_frame(binary()) :: {:ok, map()} | {:error, term()}
  def decode_frame(
        <<dst::binary-size(6), src::binary-size(6), @ethertype_vlan::16, tci::16, ethertype::16,
          payload::binary>>
      ) do
    {:ok,
     %{
       dst_mac: dst,
       src_mac: src,
       vlan_id: Bitwise.band(tci, 0x0FFF),
       ethertype: ethertype,
       payload: payload
     }}
  end

  def decode_frame(<<dst::binary-size(6), src::binary-size(6), ethertype::16, payload::binary>>) do
    {:ok, %{dst_mac: dst, src_mac: src, vlan_id: nil, ethertype: ethertype, payload: payload}}
  end

  def decode_frame(_), do: {:error, :invalid_ethernet_frame}

  @doc """
  Opens a Linux `AF_PACKET` raw socket bound to `interface_name` (requires `CAP_NET_RAW` / root).
  """
  @spec open_socket(String.t(), non_neg_integer()) :: {:ok, :socket.socket()} | {:error, term()}
  def open_socket(interface_name, protocol \\ 0x0003) do
    with {:ok, ifindex} <- get_interface_index(interface_name),
         {:ok, sock} <- :socket.open(:packet, :raw, protocol) do
      addr = %{
        family: :packet,
        protocol: protocol,
        ifindex: ifindex,
        pkttype: :host,
        hatype: 1,
        addr: <<>>
      }

      case :socket.bind(sock, addr) do
        :ok ->
          {:ok, sock}

        err ->
          :socket.close(sock)
          err
      end
    end
  end

  @doc """
  Sends a raw Ethernet frame on an open `:socket.socket()`.
  """
  @spec send_frame(:socket.socket(), binary()) :: :ok | {:error, term()}
  def send_frame(sock, frame) when is_binary(frame) do
    :socket.send(sock, frame)
  end

  @doc """
  Closes the raw Ethernet socket.
  """
  @spec close_socket(:socket.socket()) :: :ok
  def close_socket(sock), do: :socket.close(sock)
end
