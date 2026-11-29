extends RefCounted
## Pure-data, thread-safe deterministic terrain and prop generator for open-world chunks.
## Stitches seamlessly across chunk boundaries and blends cleanly with Windrest Valley at [-48, 48].

const VALLEY = preload("res://world/valley.gd")

enum Biome {
	MEADOW = 0,
	PINE_HIGHLAND = 1,
	CANYON = 2,
	WETLAND = 3,
}

enum PropKind {
	OAK_TREE = 0,
	PINE_TREE = 1,
	ROCK = 2,
	GRASS_TUFT = 3,
	REEDS = 4,
	FERN = 5,
	FLOWER = 6,
	RUIN_PILLAR = 7,
}

const BIOME_NAMES := {
	Biome.MEADOW: "风栖原野",
	Biome.PINE_HIGHLAND: "松涛高地",
	Biome.CANYON: "赤岩峡谷",
	Biome.WETLAND: "浅滩湿地",
}

var world_seed: int = 54803
var _height_noise := FastNoiseLite.new()
var _ridge_noise := FastNoiseLite.new()
var _biome_noise := FastNoiseLite.new()
var _moisture_noise := FastNoiseLite.new()


func _init(p_seed: int = 54803) -> void:
	world_seed = p_seed
	_height_noise.seed = p_seed
	_height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_height_noise.frequency = 0.011
	_height_noise.fractal_octaves = 4

	_ridge_noise.seed = p_seed + 1013
	_ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ridge_noise.frequency = 0.0065
	_ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge_noise.fractal_octaves = 3

	_biome_noise.seed = p_seed + 3037
	_biome_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_biome_noise.frequency = 0.0032
	_biome_noise.fractal_octaves = 2

	_moisture_noise.seed = p_seed + 7001
	_moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_moisture_noise.frequency = 0.0041
	_moisture_noise.fractal_octaves = 2


func biome_at(wx: float, wz: float) -> int:
	var temp := _biome_noise.get_noise_2d(wx, wz)
	var moist := _moisture_noise.get_noise_2d(wx, wz)
	if temp > 0.24 and moist < 0.05:
		return Biome.CANYON
	if moist > 0.22 and temp < 0.18:
		return Biome.WETLAND
	if temp < -0.18:
		return Biome.PINE_HIGHLAND
	return Biome.MEADOW


func sample_height(wx: float, wz: float) -> float:
	var b := biome_at(wx, wz)
	var base := _height_noise.get_noise_2d(wx, wz) * 3.4
	var ridge := _ridge_noise.get_noise_2d(wx, wz)
	var open_h := base + 0.45
	match b:
		Biome.PINE_HIGHLAND:
			open_h = base * 1.45 + ridge * 4.8 + 1.6
		Biome.CANYON:
			var terraced := floorf((ridge * 5.2 + 0.5) * 2.0) * 0.5
			open_h = base * 0.8 + lerpf(ridge * 5.2, terraced, 0.42) + 1.1
		Biome.WETLAND:
			open_h = base * 0.55 - 0.85
		_:
			open_h = base * 0.95 + ridge * 1.4 + 0.35

	var edge_dist := maxf(absf(wx), absf(wz))
	if edge_dist <= 48.0:
		return VALLEY.ground(wx, wz)
	if edge_dist < 66.0:
		var t := smoothstep(48.0, 66.0, edge_dist)
		return lerpf(VALLEY.ground(wx, wz), open_h, t)
	return open_h


func vertex_color(wx: float, wz: float, height: float, biome: int) -> Color:
	var grass := Color("93ad69").lerp(Color("69895e"), 0.45 + 0.25 * sin(wx * 0.13) + 0.23 * cos(wz * 0.11))
	match biome:
		Biome.PINE_HIGHLAND:
			grass = Color("6b8b5b").lerp(Color("4f6e4b"), 0.5 + 0.3 * sin(wx * 0.09))
			if height > 4.2:
				grass = grass.lerp(Color("8f9788"), smoothstep(4.2, 6.8, height))
		Biome.CANYON:
			grass = Color("ad876a").lerp(Color("936c51"), 0.45 + 0.25 * cos(wz * 0.12))
			if height > 3.6:
				grass = grass.lerp(Color("c49c75"), smoothstep(3.6, 6.2, height))
		Biome.WETLAND:
			grass = Color("7b9a69").lerp(Color("b0ae82"), smoothstep(0.4, -0.9, height))
	if height < -0.35:
		grass = grass.lerp(Color("b8b68a"), smoothstep(-0.35, -1.2, height))
	return grass


func generate_chunk(cx: int, cz: int, chunk_size: float = 48.0, grid_steps: int = 24) -> Dictionary:
	var origin_x := float(cx) * chunk_size
	var origin_z := float(cz) * chunk_size
	var step := chunk_size / float(grid_steps)
	var row_len := grid_steps + 1
	var heights := PackedFloat32Array()
	heights.resize(row_len * row_len)

	for iz in row_len:
		var wz := origin_z + float(iz) * step
		for ix in row_len:
			var wx := origin_x + float(ix) * step
			heights[iz * row_len + ix] = sample_height(wx, wz)

	var center_biome := biome_at(origin_x + chunk_size * 0.5, origin_z + chunk_size * 0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cx, cz, world_seed))

	var props: Array = []
	_populate_props(props, rng, origin_x, origin_z, chunk_size, center_biome)

	return {
		"cx": cx,
		"cz": cz,
		"seed": world_seed,
		"biome": center_biome,
		"grid_steps": grid_steps,
		"chunk_size": chunk_size,
		"heights": heights,
		"props": props,
		"from_cache": false,
	}


func _populate_props(props: Array, rng: RandomNumberGenerator, origin_x: float, origin_z: float, chunk_size: float, biome: int) -> void:
	# Trees, boulders & occasional ruins
	var macro_count := 16 if biome == Biome.PINE_HIGHLAND else (14 if biome == Biome.MEADOW else (12 if biome == Biome.CANYON else 9))
	for i in macro_count:
		var lx := rng.randf_range(2.0, chunk_size - 2.0)
		var lz := rng.randf_range(2.0, chunk_size - 2.0)
		var wx := origin_x + lx
		var wz := origin_z + lz
		# Keep the southern pass out of Windrest Valley unobstructed.
		if absf(wx) < 6.5 and wz >= 34.0 and wz <= 68.0:
			continue
		var h := sample_height(wx, wz)
		if h < -0.35:
			continue
		var yaw := rng.randf() * TAU
		if biome == Biome.CANYON:
			var s := rng.randf_range(0.9, 2.5)
			props.append(_prop(PropKind.ROCK, lx, h + s * 0.22, lz, yaw, s * 1.35, s, s * 1.1, Color("9c806b")))
		elif biome == Biome.PINE_HIGHLAND or (biome == Biome.MEADOW and rng.randf() < 0.25):
			var th := rng.randf_range(3.2, 5.8)
			props.append(_prop(PropKind.PINE_TREE, lx, h, lz, yaw, th, th, th, Color.WHITE))
		else:
			var th := rng.randf_range(3.2, 5.4)
			var leaf_tint := Color("b98740") if rng.randf() < 0.22 else Color("61964a")
			props.append(_prop(PropKind.OAK_TREE, lx, h, lz, yaw, th, th, th, leaf_tint))

	if rng.randf() < 0.22:
		var rx := rng.randf_range(8.0, chunk_size - 8.0)
		var rz := rng.randf_range(8.0, chunk_size - 8.0)
		var rwx := origin_x + rx
		var rwz := origin_z + rz
		if absf(rwx) > 7.5 or rwz > 68.0 or rwz < 30.0:
			var rh := sample_height(rwx, rwz)
			if rh > -0.2:
				props.append(_prop(PropKind.RUIN_PILLAR, rx, rh, rz, rng.randf() * TAU, 1.0, rng.randf_range(2.2, 3.6), 1.0, Color("afb4a1")))

	# Ground cover: grass tufts, ferns, wildflowers, reeds
	var detail_count := 160 if biome != Biome.CANYON else 70
	for i in detail_count:
		var lx := rng.randf_range(0.5, chunk_size - 0.5)
		var lz := rng.randf_range(0.5, chunk_size - 0.5)
		var wx := origin_x + lx
		var wz := origin_z + lz
		var h := sample_height(wx, wz)
		var yaw := rng.randf() * TAU
		var s := rng.randf_range(0.65, 1.25)
		if h < -0.15 and h > -1.05:
			props.append(_prop(PropKind.REEDS, lx, h, lz, yaw, s, s, s, Color.WHITE))
		elif h >= -0.15:
			if i % 11 == 0:
				props.append(_prop(PropKind.FERN, lx, h, lz, yaw, s * 0.75, s * 0.75, s * 0.75, Color.WHITE))
			elif i % 15 == 0 and biome != Biome.CANYON:
				props.append(_prop(PropKind.FLOWER, lx, h, lz, yaw, s, s, s, Color.WHITE))
			elif biome != Biome.CANYON or i % 3 == 0:
				props.append(_prop(PropKind.GRASS_TUFT, lx, h, lz, yaw, s, s, s, Color.WHITE))


static func _prop(kind: int, x: float, y: float, z: float, yaw: float, sx: float, sy: float, sz: float, color: Color) -> Dictionary:
	return {
		"kind": kind,
		"x": x,
		"y": y,
		"z": z,
		"yaw": yaw,
		"sx": sx,
		"sy": sy,
		"sz": sz,
		"color": color.to_rgba32(),
	}
