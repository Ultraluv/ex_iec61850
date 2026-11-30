defmodule ExIEC61850.Mms.IsoMms.Server.MmsFileService do
  @moduledoc "MMS server file store and file transfer service codec."
  alias ExIEC61850.Mms.Asn1.{BerDecode, BerEncoder}
  alias ExIEC61850.Mms.IsoMms.Common.MmsCommonMsg

  defstruct [:file_root, files: %{}, open_handles: %{}, next_frsm_id: 1]

  def new(opts \\ []),
    do: %__MODULE__{
      file_root: Keyword.get(opts, :file_root),
      files: Keyword.get(opts, :files, %{})
    }

  def put_file(%__MODULE__{file_root: nil} = fs, name, content) when is_binary(content),
    do: %{fs | files: Map.put(fs.files, normalize(name), content)}

  def put_file(%__MODULE__{file_root: root} = fs, name, content) when is_binary(content) do
    path = safe_path(root, name)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    fs
  end

  def file_open(%__MODULE__{} = fs, filename, initial_pos \\ 0) do
    case read_all_bytes(fs, filename) do
      {:ok, content} ->
        id = fs.next_frsm_id
        handle = %{content: content, pos: initial_pos, size: byte_size(content)}

        {{:ok, id, byte_size(content)},
         %{fs | open_handles: Map.put(fs.open_handles, id, handle), next_frsm_id: id + 1}}

      {:error, _} ->
        {{:error, 10}, fs}
    end
  end

  def file_read(%__MODULE__{} = fs, id, chunk_size \\ 4096) do
    case Map.get(fs.open_handles, id) do
      nil ->
        {{:error, 10}, fs}

      %{content: content, pos: pos, size: size} = h ->
        to_read = min(max(size - pos, 0), chunk_size)
        chunk = binary_part(content, pos, to_read)
        new_pos = pos + to_read

        {{:ok, chunk, new_pos < size},
         %{fs | open_handles: Map.put(fs.open_handles, id, %{h | pos: new_pos})}}
    end
  end

  def file_close(%__MODULE__{} = fs, id) do
    if Map.has_key?(fs.open_handles, id),
      do: {:ok, %{fs | open_handles: Map.delete(fs.open_handles, id)}},
      else: {{:error, 10}, fs}
  end

  def file_delete(%__MODULE__{file_root: nil} = fs, filename) do
    key = normalize(filename)

    if Map.has_key?(fs.files, key),
      do: {:ok, %{fs | files: Map.delete(fs.files, key)}},
      else: {{:error, 10}, fs}
  end

  def file_delete(%__MODULE__{file_root: root} = fs, filename) do
    case File.rm(safe_path(root, filename)) do
      :ok -> {:ok, fs}
      _ -> {{:error, 10}, fs}
    end
  end

  def file_directory(%__MODULE__{file_root: nil, files: files}, prefix) do
    norm = normalize(prefix)

    entries =
      files
      |> Enum.filter(fn {k, _} -> norm == "" or String.starts_with?(k, norm) end)
      |> Enum.map(fn {k, v} -> %{name: k, size: byte_size(v)} end)
      |> Enum.sort_by(& &1.name)

    {:ok, entries}
  end

  def file_directory(%__MODULE__{file_root: root}, prefix) do
    dir = safe_path(root, prefix)

    entries =
      case File.ls(dir) do
        {:ok, names} ->
          names
          |> Enum.map(fn n ->
            s =
              case File.stat(Path.join(dir, n)) do
                {:ok, %{size: sz}} -> sz
                _ -> 0
              end

            %{name: n, size: s}
          end)
          |> Enum.sort_by(& &1.name)

        _ ->
          []
      end

    {:ok, entries}
  end

  # --- PDU Codecs ---
  def decode_file_open(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      f =
        case Enum.find(items, &(&1.tag == 0)) do
          %{value: inner} ->
            case BerDecode.decode_tlv(inner) do
              {:ok, %{value: v}, _} -> v
              _ -> inner
            end

          _ ->
            ""
        end

      pos =
        case Enum.find(items, &(&1.tag == 1)) do
          %{value: v} -> BerDecode.decode_unsigned(v)
          _ -> 0
        end

      %{filename: f, initial_position: pos}
    else
      _ -> %{filename: "", initial_position: 0}
    end
  end

  def decode_file_read(body), do: %{frsm_id: BerDecode.decode_integer(body)}
  def decode_file_close(body), do: %{frsm_id: BerDecode.decode_integer(body)}

  def decode_file_delete(body) do
    case BerDecode.decode_tlv(body) do
      {:ok, %{value: v}, _} -> %{filename: v}
      _ -> %{filename: body}
    end
  end

  def decode_file_directory(body) do
    with {:ok, items} <- BerDecode.decode_all(body),
         %{value: inner} <- Enum.find(items, &(&1.tag == 0)),
         {:ok, %{value: p}, _} <- BerDecode.decode_tlv(inner) do
      %{path: p}
    else
      _ -> %{path: ""}
    end
  end

  def decode_obtain_file(body) do
    with {:ok, items} <- BerDecode.decode_all(body) do
      src = extract_str_tag(items, 1)
      dst = extract_str_tag(items, 2)
      %{source_file: src, destination_file: dst}
    else
      _ -> %{source_file: "", destination_file: ""}
    end
  end

  def encode_file_open_response(invoke_id, id, size) do
    id_tlv = BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_integer(id))

    attrs =
      BerEncoder.encode_tlv(
        :context_specific,
        true,
        1,
        BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_unsigned(size))
      )

    MmsCommonMsg.encode_confirmed_response(invoke_id, 72, <<id_tlv::binary, attrs::binary>>)
  end

  def encode_file_read_response(invoke_id, data, more?) do
    d = BerEncoder.encode_tlv(:context_specific, false, 0, data)
    m = BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_boolean(more?))
    MmsCommonMsg.encode_confirmed_response(invoke_id, 73, <<d::binary, m::binary>>)
  end

  def encode_file_close_response(invoke_id),
    do: MmsCommonMsg.encode_confirmed_response(invoke_id, 74, <<>>, false)

  def encode_file_delete_response(invoke_id),
    do: MmsCommonMsg.encode_confirmed_response(invoke_id, 76, <<>>, false)

  def encode_obtain_file_response(invoke_id),
    do: MmsCommonMsg.encode_confirmed_response(invoke_id, 46, <<>>, false)

  def encode_file_directory_response(invoke_id, entries, more?) do
    et =
      IO.iodata_to_binary(
        Enum.map(entries, fn %{name: n, size: s} ->
          f =
            BerEncoder.encode_tlv(
              :context_specific,
              true,
              0,
              BerEncoder.encode_tlv(:universal, false, 25, n)
            )

          sz =
            BerEncoder.encode_tlv(
              :context_specific,
              true,
              1,
              BerEncoder.encode_tlv(:context_specific, false, 0, BerEncoder.encode_unsigned(s))
            )

          BerEncoder.encode_tlv(:universal, true, 16, <<f::binary, sz::binary>>)
        end)
      )

    l = BerEncoder.encode_tlv(:context_specific, true, 0, et)
    m = BerEncoder.encode_tlv(:context_specific, false, 1, BerEncoder.encode_boolean(more?))
    MmsCommonMsg.encode_confirmed_response(invoke_id, 77, <<l::binary, m::binary>>)
  end

  defp extract_str_tag(items, tag) do
    case Enum.find(items, &(&1.tag == tag)) do
      %{value: inner} ->
        case BerDecode.decode_tlv(inner) do
          {:ok, %{value: v}, _} -> v
          _ -> inner
        end

      _ ->
        ""
    end
  end

  defp read_all_bytes(%__MODULE__{file_root: nil, files: files}, name),
    do:
      Map.fetch(files, normalize(name))
      |> then(fn
        {:ok, d} -> {:ok, d}
        :error -> {:error, :enoent}
      end)

  defp read_all_bytes(%__MODULE__{file_root: root}, name), do: File.read(safe_path(root, name))
  defp normalize(name), do: String.trim_leading(name, "/")

  defp safe_path(root, name),
    do: Path.join(root, name |> normalize() |> Path.expand("/") |> String.trim_leading("/"))
end
