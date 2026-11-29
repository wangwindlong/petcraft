extends RefCounted
## Atomic local binary cache for streamed terrain chunks.
## Stores compact PCK1 binary blobs under user://world_chunks/v1/ so each
## geographic chunk is generated once and loaded rapidly on subsequent visits.

const MAGIC := "PCK1"
const FORMAT_VERSION := 1

var folder := "user://world_chunks/v1/"
var hits := 0
var misses := 0
var saved_count := 0
var bytes_written := 0
var bytes_read := 0
var _mutex := Mutex.new()


func _init(p_folder := "user://world_chunks/v1/") -> void:
	folder = p_folder
	if not folder.ends_with("/"):
		folder += "/"
	DirAccess.make_dir_recursive_absolute(folder)


func chunk_path(cx: int, cz: int) -> String:
	return "%schunk_%d_%d.bin" % [folder, cx, cz]


func has_chunk(cx: int, cz: int) -> bool:
	return FileAccess.file_exists(chunk_path(cx, cz))


func save_chunk(data: Dictionary) -> bool:
	var cx := int(data.cx)
	var cz := int(data.cz)
	var path := chunk_path(cx, cz)
	var tmp_path := path + ".tmp"
	var heights: PackedFloat32Array = data.heights
	var props: Array = data.get("props", [])

	var height_bytes := heights.to_byte_array()
	var payload := StreamPeerBuffer.new()
	payload.big_endian = false
	payload.put_data(MAGIC.to_ascii_buffer())
	payload.put_u16(FORMAT_VERSION)
	payload.put_32(cx)
	payload.put_32(cz)
	payload.put_u64(int(data.get("seed", 0)))
	payload.put_u8(int(data.get("biome", 0)))
	payload.put_u16(int(data.get("grid_steps", 24)))
	payload.put_float(float(data.get("chunk_size", 48.0)))
	payload.put_u32(heights.size())
	payload.put_data(height_bytes)
	payload.put_u32(props.size())
	for p: Dictionary in props:
		payload.put_u8(int(p.get("kind", 0)))
		payload.put_float(float(p.get("x", 0.0)))
		payload.put_float(float(p.get("y", 0.0)))
		payload.put_float(float(p.get("z", 0.0)))
		payload.put_float(float(p.get("yaw", 0.0)))
		payload.put_float(float(p.get("sx", 1.0)))
		payload.put_float(float(p.get("sy", 1.0)))
		payload.put_float(float(p.get("sz", 1.0)))
		payload.put_u32(int(p.get("color", 0xFFFFFFFF)))

	var raw := payload.data_array
	var checksum := _fnv1a32(raw)

	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(raw)
	file.store_32(checksum)
	file.close()

	if DirAccess.rename_absolute(tmp_path, path) != OK:
		return false

	_mutex.lock()
	saved_count += 1
	bytes_written += raw.size() + 4
	_mutex.unlock()
	return true


func load_chunk(cx: int, cz: int, expected_seed: int = -1) -> Dictionary:
	var path := chunk_path(cx, cz)
	if not FileAccess.file_exists(path):
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var file_bytes := FileAccess.get_file_as_bytes(path)
	if file_bytes.size() < 42:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var body_len := file_bytes.size() - 4
	var body := file_bytes.slice(0, body_len)
	var stored_crc := file_bytes.decode_u32(body_len)
	if _fnv1a32(body) != stored_crc:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var stream := StreamPeerBuffer.new()
	stream.big_endian = false
	stream.data_array = body

	var magic := stream.get_data(4)
	if magic[0] != OK or (magic[1] as PackedByteArray).get_string_from_ascii() != MAGIC:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var version := stream.get_u16()
	if version != FORMAT_VERSION:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var file_cx := stream.get_32()
	var file_cz := stream.get_32()
	if file_cx != cx or file_cz != cz:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var file_seed := stream.get_u64()
	if expected_seed >= 0 and file_seed != expected_seed:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var biome := stream.get_u8()
	var grid_steps := stream.get_u16()
	var chunk_size := stream.get_float()
	var height_count := stream.get_u32()
	var expected_heights := (grid_steps + 1) * (grid_steps + 1)
	if height_count != expected_heights or stream.get_available_bytes() < height_count * 4 + 4:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var height_res := stream.get_data(height_count * 4)
	if height_res[0] != OK:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}
	var heights := (height_res[1] as PackedByteArray).to_float32_array()

	var prop_count := stream.get_u32()
	if stream.get_available_bytes() != prop_count * 33:
		_mutex.lock()
		misses += 1
		_mutex.unlock()
		return {}

	var props: Array = []
	props.resize(prop_count)
	for i in prop_count:
		props[i] = {
			"kind": stream.get_u8(),
			"x": stream.get_float(),
			"y": stream.get_float(),
			"z": stream.get_float(),
			"yaw": stream.get_float(),
			"sx": stream.get_float(),
			"sy": stream.get_float(),
			"sz": stream.get_float(),
			"color": stream.get_u32(),
		}

	_mutex.lock()
	hits += 1
	bytes_read += file_bytes.size()
	_mutex.unlock()

	return {
		"cx": cx,
		"cz": cz,
		"seed": file_seed,
		"biome": biome,
		"grid_steps": grid_steps,
		"chunk_size": chunk_size,
		"heights": heights,
		"props": props,
		"from_cache": true,
	}


func cached_chunk_count() -> int:
	var dir := DirAccess.open(folder)
	if dir == null:
		return 0
	var count := 0
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".bin"):
			count += 1
		entry = dir.get_next()
	dir.list_dir_end()
	return count


func clear_cache() -> int:
	var dir := DirAccess.open(folder)
	if dir == null:
		return 0
	var removed := 0
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and (entry.ends_with(".bin") or entry.ends_with(".tmp")):
			if dir.remove(entry) == OK:
				removed += 1
		entry = dir.get_next()
	dir.list_dir_end()
	_mutex.lock()
	hits = 0
	misses = 0
	saved_count = 0
	bytes_written = 0
	bytes_read = 0
	_mutex.unlock()
	return removed


func stats() -> Dictionary:
	_mutex.lock()
	var snapshot := {
		"hits": hits,
		"misses": misses,
		"saved": saved_count,
		"bytes_written": bytes_written,
		"bytes_read": bytes_read,
		"disk_chunks": cached_chunk_count(),
	}
	_mutex.unlock()
	return snapshot


static func _fnv1a32(bytes: PackedByteArray) -> int:
	var h: int = 0x811c9dc5
	for b in bytes:
		h = (h ^ b) & 0xFFFFFFFF
		h = (h * 0x01000193) & 0xFFFFFFFF
	return h
