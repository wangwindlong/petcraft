extends Node
## Dual-mode geographic location provider:
## - PC_SIMULATED: derives live lat/lon from player 3D movement (with optional jitter/route stepping).
## - MOBILE_GPS: bridges native Android/iOS GPS singletons with accuracy gating & EMA smoothing.

signal location_updated(sample: Dictionary)
signal chunk_changed(new_chunk: Vector2i, old_chunk: Vector2i)
signal gps_target_world_changed(world_xz: Vector2, sample: Dictionary)
signal mode_changed(new_mode: int)

enum Mode {
	PC_SIMULATED,
	MOBILE_GPS,
}

const EARTH_RADIUS_M := 6378137.0
const DEFAULT_ANCHOR_LAT := 31.2304
const DEFAULT_ANCHOR_LON := 121.4737

var mode: int = Mode.PC_SIMULATED
var anchor_lat: float = DEFAULT_ANCHOR_LAT
var anchor_lon: float = DEFAULT_ANCHOR_LON
var chunk_size: float = 48.0

## Minimum displacement (meters) required before emitting a new location sample.
var emit_distance_meters: float = 1.25
## Upper accuracy bound (meters) for accepting mobile GPS fixes.
var max_accuracy_meters: float = 45.0
## Maximum plausible travel speed (m/s) before discarding wild GPS spikes.
var max_speed_mps: float = 55.0
## Exponential smoothing factor for noisy mobile GPS fixes (0..1, 1 = no smoothing).
var smoothing_alpha: float = 0.35
## Optional artificial jitter radius (meters) in PC simulation mode for testing filters.
var sim_jitter_meters: float = 0.0
## Poll interval (seconds) when reading native mobile GPS singletons.
var mobile_poll_interval: float = 0.5

var current_lat: float = DEFAULT_ANCHOR_LAT
var current_lon: float = DEFAULT_ANCHOR_LON
var current_accuracy: float = 1.0
var current_world_xz: Vector2 = Vector2.ZERO
var current_chunk: Vector2i = Vector2i.ZERO
var last_sample: Dictionary = {}

var _has_fix := false
var _last_emitted_xz := Vector2(INF, INF)
var _filtered_xz := Vector2.ZERO
var _last_mobile_tick_msec := 0
var _poll_clock := 0.0
var _rng := RandomNumberGenerator.new()
var _native_gps: Object = null


func _ready() -> void:
	_rng.seed = 20261129
	_apply_cmdline_overrides()
	_detect_native_gps()
	if _native_gps != null and _is_mobile_os() and "--sim-gps" not in OS.get_cmdline_user_args():
		set_mode(Mode.MOBILE_GPS)
	else:
		set_mode(Mode.PC_SIMULATED)
	_emit_sample(Vector2.ZERO, 1.0, "init", true)


func _process(delta: float) -> void:
	if mode != Mode.MOBILE_GPS:
		return
	_poll_clock += delta
	if _poll_clock < mobile_poll_interval:
		return
	_poll_clock = 0.0
	_poll_native_gps()


func configure(p_anchor_lat: float, p_anchor_lon: float, p_chunk_size: float = 48.0) -> void:
	anchor_lat = clampf(p_anchor_lat, -85.0, 85.0)
	anchor_lon = wrapf(p_anchor_lon, -180.0, 180.0)
	chunk_size = maxf(8.0, p_chunk_size)
	_emit_sample(current_world_xz, current_accuracy, "reconfigure", true)


func set_mode(new_mode: int) -> void:
	if new_mode == Mode.MOBILE_GPS and _native_gps == null and not _is_mobile_os():
		# Keep MOBILE_GPS selectable when testing native ingestion, otherwise stay usable.
		pass
	if mode == new_mode and not last_sample.is_empty():
		return
	mode = new_mode
	if mode == Mode.MOBILE_GPS:
		_request_mobile_permissions()
		_start_native_gps()
	else:
		_stop_native_gps()
	mode_changed.emit(mode)


func toggle_mode() -> int:
	set_mode(Mode.MOBILE_GPS if mode == Mode.PC_SIMULATED else Mode.PC_SIMULATED)
	return mode


func is_mobile_gps_available() -> bool:
	return _native_gps != null or _is_mobile_os()


## Converts local world meters (X=East, Z=South / -Z=North) to geographic [lat, lon].
func world_to_gps(world_xz: Vector2) -> Dictionary:
	var lat := anchor_lat + (-world_xz.y / EARTH_RADIUS_M) * (180.0 / PI)
	var cos_lat := maxf(0.01, cos(deg_to_rad(anchor_lat)))
	var lon := anchor_lon + (world_xz.x / (EARTH_RADIUS_M * cos_lat)) * (180.0 / PI)
	return {
		"lat": clampf(lat, -85.0, 85.0),
		"lon": wrapf(lon, -180.0, 180.0),
	}


## Converts geographic (lat, lon) to local world meters relative to the configured anchor.
func gps_to_world(lat: float, lon: float) -> Vector2:
	var d_lat := deg_to_rad(lat - anchor_lat)
	var d_lon := deg_to_rad(wrapf(lon - anchor_lon, -180.0, 180.0))
	var cos_lat := maxf(0.01, cos(deg_to_rad(anchor_lat)))
	var x := d_lon * EARTH_RADIUS_M * cos_lat
	var z := -d_lat * EARTH_RADIUS_M
	return Vector2(x, z)


func world_to_chunk(world_xz: Vector2) -> Vector2i:
	return Vector2i(floori(world_xz.x / chunk_size), floori(world_xz.y / chunk_size))


static func haversine_meters(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	var p1 := deg_to_rad(lat1)
	var p2 := deg_to_rad(lat2)
	var dp := deg_to_rad(lat2 - lat1)
	var dl := deg_to_rad(lon2 - lon1)
	var a := sin(dp * 0.5) * sin(dp * 0.5) + cos(p1) * cos(p2) * sin(dl * 0.5) * sin(dl * 0.5)
	return 2.0 * EARTH_RADIUS_M * atan2(sqrt(a), sqrt(maxf(0.0, 1.0 - a)))


## Called by the field controller as the character walks on PC.
## Derives simulated GPS changes directly from character displacement.
func sync_from_player(global_world_xz: Vector2, force: bool = false) -> void:
	if mode != Mode.PC_SIMULATED:
		return
	var sampled_xz := global_world_xz
	if sim_jitter_meters > 0.0:
		var angle := _rng.randf() * TAU
		var radius := _rng.randf() * sim_jitter_meters
		sampled_xz += Vector2(cos(angle), sin(angle)) * radius
	if not force and _last_emitted_xz.x != INF:
		if sampled_xz.distance_to(_last_emitted_xz) < emit_distance_meters:
			return
	_emit_sample(sampled_xz, maxf(1.0, sim_jitter_meters), "pc_walk", force)


## Simulates jumping or receiving a mock GPS fix at a specific lat/lon (works in either mode).
func simulate_gps_fix(lat: float, lon: float, accuracy: float = 4.0) -> Vector2:
	var target_xz := gps_to_world(lat, lon)
	_filtered_xz = target_xz
	_has_fix = true
	_last_mobile_tick_msec = Time.get_ticks_msec()
	_emit_sample(target_xz, accuracy, "sim_fix", true)
	gps_target_world_changed.emit(target_xz, last_sample)
	return target_xz


## Shifts the current simulated GPS position by (east_m, north_m) meters.
func step_simulated_gps(east_meters: float, north_meters: float) -> Vector2:
	var next_xz := current_world_xz + Vector2(east_meters, -north_meters)
	var geo := world_to_gps(next_xz)
	return simulate_gps_fix(geo.lat, geo.lon, 3.0)


## Ingests a raw GPS fix from a native mobile plugin or test harness.
## Returns true if accepted after accuracy gating, spike filtering, and smoothing.
func ingest_native_gps(lat: float, lon: float, accuracy: float = 8.0, timestamp_msec: int = -1, force_accept: bool = false) -> bool:
	if not force_accept and accuracy > max_accuracy_meters:
		return false
	var raw_xz := gps_to_world(lat, lon)
	var now := timestamp_msec if timestamp_msec >= 0 else Time.get_ticks_msec()
	if _has_fix and not force_accept:
		var dt := maxf(0.2, float(now - _last_mobile_tick_msec) / 1000.0)
		var jump := raw_xz.distance_to(_filtered_xz)
		if jump / dt > max_speed_mps and jump > 60.0:
			return false
		_filtered_xz = _filtered_xz.lerp(raw_xz, clampf(smoothing_alpha, 0.05, 1.0))
	else:
		_filtered_xz = raw_xz
	_has_fix = true
	_last_mobile_tick_msec = now
	if not force_accept and _last_emitted_xz.x != INF and _filtered_xz.distance_to(_last_emitted_xz) < emit_distance_meters:
		return false
	_emit_sample(_filtered_xz, accuracy, "mobile_gps", force_accept)
	gps_target_world_changed.emit(_filtered_xz, last_sample)
	return true


func _emit_sample(world_xz: Vector2, accuracy: float, source: String, force_chunk_check: bool = false) -> void:
	var geo := world_to_gps(world_xz)
	var prev_chunk := current_chunk
	var next_chunk := world_to_chunk(world_xz)
	current_world_xz = world_xz
	current_lat = geo.lat
	current_lon = geo.lon
	current_accuracy = accuracy
	current_chunk = next_chunk
	_last_emitted_xz = world_xz
	last_sample = {
		"lat": current_lat,
		"lon": current_lon,
		"accuracy": current_accuracy,
		"world_xz": current_world_xz,
		"chunk": current_chunk,
		"mode": mode,
		"source": source,
		"timestamp_msec": Time.get_ticks_msec(),
	}
	location_updated.emit(last_sample)
	if next_chunk != prev_chunk or (force_chunk_check and source == "init"):
		chunk_changed.emit(next_chunk, prev_chunk)


func _apply_cmdline_overrides() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--gps-anchor="):
			var parts := arg.trim_prefix("--gps-anchor=").split(",")
			if parts.size() == 2:
				anchor_lat = clampf(parts[0].to_float(), -85.0, 85.0)
				anchor_lon = wrapf(parts[1].to_float(), -180.0, 180.0)


func _is_mobile_os() -> bool:
	return OS.get_name() in ["Android", "iOS"]


func _detect_native_gps() -> void:
	for singleton_name in ["LocationPlugin", "GodotLocation", "GodotGPS", "GPS", "GeoLocation"]:
		if Engine.has_singleton(singleton_name):
			_native_gps = Engine.get_singleton(singleton_name)
			for sig in ["location_updated", "on_location_update", "gps_updated"]:
				if _native_gps.has_signal(sig):
					_native_gps.connect(sig, Callable(self, "_on_native_signal"))
			return


func _request_mobile_permissions() -> void:
	if OS.get_name() == "Android":
		OS.request_permissions()


func _start_native_gps() -> void:
	if _native_gps == null:
		return
	for method_name in ["start_updates", "start", "enable_gps", "request_location_updates"]:
		if _native_gps.has_method(method_name):
			_native_gps.call(method_name)
			break


func _stop_native_gps() -> void:
	if _native_gps == null:
		return
	for method_name in ["stop_updates", "stop", "disable_gps"]:
		if _native_gps.has_method(method_name):
			_native_gps.call(method_name)
			break


func _poll_native_gps() -> void:
	if _native_gps == null:
		return
	var data = null
	for method_name in ["get_last_location", "get_location", "poll_location"]:
		if _native_gps.has_method(method_name):
			data = _native_gps.call(method_name)
			break
	if data is Dictionary and data.has("lat") and data.has("lon"):
		ingest_native_gps(
			float(data.get("lat", current_lat)),
			float(data.get("lon", current_lon)),
			float(data.get("accuracy", 10.0)),
			int(data.get("timestamp_msec", -1))
		)


func _on_native_signal(payload: Variant, lon_arg: Variant = null, acc_arg: Variant = 10.0) -> void:
	if payload is Dictionary and payload.has("lat") and payload.has("lon"):
		ingest_native_gps(
			float(payload.lat),
			float(payload.lon),
			float(payload.get("accuracy", 10.0)),
			int(payload.get("timestamp_msec", -1))
		)
	elif lon_arg != null:
		ingest_native_gps(float(payload), float(lon_arg), float(acc_arg))
