extends Node3D
## Streams 3D terrain & instanced foliage chunks around the player's geographic position.
## Uses WorkerThreadPool for generation/disk I/O, ChunkCache for atomic binary persistence,
## and budgeted main-thread scene attachment with hysteresis unloading.

signal chunk_ready(coord: Vector2i, from_cache: bool, biome: int)
signal chunk_unloaded(coord: Vector2i)
signal stats_updated(stats: Dictionary)

const CACHE = preload("res://world/chunk_cache.gd")
const GENERATOR = preload("res://world/chunk_generator.gd")
const KIT = preload("res://assets/canyon/canyon_kit.glb")
const BANK = preload("res://world/riverbank.gdshader")
const LEAF = preload("res://world/leaves.gdshader")
const BRUSH = preload("res://assets/canyon/brush_noise.png")
const LEAF_TEXTURE = preload("res://assets/field/oaktoonbranchesgreen.png")

const CORE_CHUNKS := [
	Vector2i(-1, -1),
	Vector2i(0, -1),
	Vector2i(-1, 0),
	Vector2i(0, 0),
]

var chunk_size := 48.0
var grid_steps := 24
var load_radius := 2
var unload_radius := 3
var max_builds_per_frame := 1
var skip_authored_core := true
var floating_origin_xz := Vector2.ZERO

var cache: RefCounted
var generator: RefCounted

var _focus_chunk := Vector2i(999999, 999999)
var _active_chunks := {} # Vector2i -> Node3D
var _chunk_meta := {}    # Vector2i -> Dictionary {from_cache, biome}
var _pending_tasks := {} # Vector2i -> int (WorkerThreadPool task id)
var _ready_queue := []   # Array of Dictionary
var _queue_mutex := Mutex.new()

var _meshes := {}
var _terrain_material: ShaderMaterial
var _leaf_materials := {}
var _stone_material: StandardMaterial3D
var _trunk_material: StandardMaterial3D
var _foliage_visibility_end := 46.0


func _init(p_cache_dir := "user://world_chunks/v1/", p_seed := 54803) -> void:
	cache = CACHE.new(p_cache_dir)
	generator = GENERATOR.new(p_seed)
	if OS.get_name() in ["Android", "iOS"]:
		load_radius = 1
		unload_radius = 2
		_foliage_visibility_end = 34.0


func _ready() -> void:
	_build_shared_assets()


func _exit_tree() -> void:
	wait_for_pending()


func _process(_delta: float) -> void:
	_reap_finished_tasks()
	var built := 0
	while built < max_builds_per_frame:
		var data := _pop_ready_chunk()
		if data.is_empty():
			break
		var coord := Vector2i(int(data.cx), int(data.cz))
		if _is_outside_unload(coord, _focus_chunk):
			continue
		if _active_chunks.has(coord):
			continue
		_instantiate_chunk(data)
		built += 1


func set_floating_origin(new_origin_xz: Vector2) -> void:
	if floating_origin_xz == new_origin_xz:
		return
	floating_origin_xz = new_origin_xz
	for coord: Vector2i in _active_chunks:
		var node: Node3D = _active_chunks[coord]
		node.position = _chunk_render_pos(coord)


func update_focus(global_world_xz: Vector2) -> void:
	var center := Vector2i(
		floori(global_world_xz.x / chunk_size),
		floori(global_world_xz.y / chunk_size)
	)
	if center == _focus_chunk and not _active_chunks.is_empty():
		return
	_focus_chunk = center
	_unload_far_chunks(center)
	_queue_missing_chunks(center)


## Synchronously ensures the chunk containing global_world_xz (and optional ring)
## is loaded/generated and attached immediately (used on GPS teleport or tests).
func flush_sync_for_area(global_world_xz: Vector2, radius: int = 0) -> void:
	var center := Vector2i(
		floori(global_world_xz.x / chunk_size),
		floori(global_world_xz.y / chunk_size)
	)
	_focus_chunk = center
	wait_for_pending()
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var coord := Vector2i(center.x + dx, center.y + dz)
			if _active_chunks.has(coord):
				continue
			if _is_core_skipped(coord):
				continue
			var data := _load_or_generate(coord.x, coord.y)
			_instantiate_chunk(data)
	_unload_far_chunks(center)
	_queue_missing_chunks(center)


func wait_for_pending() -> void:
	for task_id: int in _pending_tasks.values():
		WorkerThreadPool.wait_for_task_completion(task_id)
	_pending_tasks.clear()


func reset_and_clear_cache() -> int:
	wait_for_pending()
	_queue_mutex.lock()
	_ready_queue.clear()
	_queue_mutex.unlock()
	for coord: Vector2i in _active_chunks.keys():
		var node: Node3D = _active_chunks[coord]
		node.queue_free()
	_active_chunks.clear()
	_chunk_meta.clear()
	_focus_chunk = Vector2i(999999, 999999)
	return cache.clear_cache()


func sample_ground_y(global_wx: float, global_wz: float) -> float:
	return generator.sample_height(global_wx, global_wz)


func is_chunk_active(coord: Vector2i) -> bool:
	return _active_chunks.has(coord)


func active_chunk_count() -> int:
	return _active_chunks.size()


func get_chunk_meta(coord: Vector2i) -> Dictionary:
	return _chunk_meta.get(coord, {})


func get_summary() -> Dictionary:
	var s: Dictionary = cache.stats()
	s["active_chunks"] = _active_chunks.size()
	s["pending_tasks"] = _pending_tasks.size()
	s["focus_chunk"] = _focus_chunk
	s["current_biome"] = generator.BIOME_NAMES.get(
		generator.biome_at(
			(float(_focus_chunk.x) + 0.5) * chunk_size,
			(float(_focus_chunk.y) + 0.5) * chunk_size
		),
		"未知"
	)
	return s


func _is_core_skipped(coord: Vector2i) -> bool:
	return skip_authored_core and coord in CORE_CHUNKS


func _is_outside_unload(coord: Vector2i, center: Vector2i) -> bool:
	if _focus_chunk.x == 999999:
		return false
	return maxi(absi(coord.x - center.x), absi(coord.y - center.y)) > unload_radius


func _unload_far_chunks(center: Vector2i) -> void:
	for coord: Vector2i in _active_chunks.keys():
		if _is_outside_unload(coord, center):
			var node: Node3D = _active_chunks[coord]
			_active_chunks.erase(coord)
			_chunk_meta.erase(coord)
			node.queue_free()
			chunk_unloaded.emit(coord)


func _queue_missing_chunks(center: Vector2i) -> void:
	var coords: Array[Vector2i] = []
	for dz in range(-load_radius, load_radius + 1):
		for dx in range(-load_radius, load_radius + 1):
			var coord := Vector2i(center.x + dx, center.y + dz)
			if _is_core_skipped(coord) or _active_chunks.has(coord) or _pending_tasks.has(coord):
				continue
			coords.append(coord)

	coords.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := (a - center).length_squared()
		var db := (b - center).length_squared()
		return da < db
	)

	for coord in coords:
		var task_id := WorkerThreadPool.add_task(Callable(self, "_worker_prepare_chunk").bind(coord.x, coord.y))
		_pending_tasks[coord] = task_id


func _worker_prepare_chunk(cx: int, cz: int) -> void:
	var data := _load_or_generate(cx, cz)
	_queue_mutex.lock()
	_ready_queue.append(data)
	_queue_mutex.unlock()


func _load_or_generate(cx: int, cz: int) -> Dictionary:
	var cached: Dictionary = cache.load_chunk(cx, cz, generator.world_seed)
	if not cached.is_empty():
		return cached
	var generated: Dictionary = generator.generate_chunk(cx, cz, chunk_size, grid_steps)
	cache.save_chunk(generated)
	return generated


func _reap_finished_tasks() -> void:
	for coord: Vector2i in _pending_tasks.keys():
		var task_id: int = _pending_tasks[coord]
		if WorkerThreadPool.is_task_completed(task_id):
			WorkerThreadPool.wait_for_task_completion(task_id)
			_pending_tasks.erase(coord)


func _pop_ready_chunk() -> Dictionary:
	_queue_mutex.lock()
	var item: Dictionary = {}
	if not _ready_queue.is_empty():
		item = _ready_queue.pop_front()
	_queue_mutex.unlock()
	return item


func _chunk_render_pos(coord: Vector2i) -> Vector3:
	return Vector3(
		float(coord.x) * chunk_size - floating_origin_xz.x,
		0.0,
		float(coord.y) * chunk_size - floating_origin_xz.y
	)


func _instantiate_chunk(data: Dictionary) -> void:
	var cx := int(data.cx)
	var cz := int(data.cz)
	var coord := Vector2i(cx, cz)
	var chunk_node := Node3D.new()
	chunk_node.name = "Chunk_%d_%d" % [cx, cz]
	chunk_node.position = _chunk_render_pos(coord)

	var steps := int(data.grid_steps)
	var size := float(data.chunk_size)
	var heights: PackedFloat32Array = data.heights
	var biome := int(data.biome)
	var origin_x := float(cx) * size
	var origin_z := float(cz) * size

	var terrain_mesh := _build_terrain_mesh(origin_x, origin_z, size, steps, biome, heights)
	var ground := MeshInstance3D.new()
	ground.name = "Terrain"
	ground.mesh = terrain_mesh
	ground.material_override = _terrain_material
	chunk_node.add_child(ground)

	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var col := CollisionShape3D.new()
	col.shape = terrain_mesh.create_trimesh_shape()
	body.add_child(col)
	chunk_node.add_child(body)

	_build_props(chunk_node, body, data.get("props", []))

	add_child(chunk_node)
	_active_chunks[coord] = chunk_node
	_chunk_meta[coord] = {
		"from_cache": bool(data.get("from_cache", false)),
		"biome": biome,
	}
	chunk_ready.emit(coord, bool(data.get("from_cache", false)), biome)
	stats_updated.emit(get_summary())


func _build_terrain_mesh(origin_x: float, origin_z: float, size: float, steps: int, biome: int, heights: PackedFloat32Array) -> ArrayMesh:
	var row_len := steps + 1
	var step := size / float(steps)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	verts.resize(row_len * row_len)
	normals.resize(row_len * row_len)
	colors.resize(row_len * row_len)
	indices.resize(steps * steps * 6)

	for iz in row_len:
		var lz := float(iz) * step
		var wz := origin_z + lz
		for ix in row_len:
			var lx := float(ix) * step
			var wx := origin_x + lx
			var idx := iz * row_len + ix
			var h := heights[idx]
			verts[idx] = Vector3(lx, h, lz)
			colors[idx] = generator.vertex_color(wx, wz, h, biome).srgb_to_linear()

			var hx0 := heights[iz * row_len + maxi(0, ix - 1)]
			var hx1 := heights[iz * row_len + mini(steps, ix + 1)]
			var hz0 := heights[maxi(0, iz - 1) * row_len + ix]
			var hz1 := heights[mini(steps, iz + 1) * row_len + ix]
			var dx := step * (2.0 if ix > 0 and ix < steps else 1.0)
			var dz := step * (2.0 if iz > 0 and iz < steps else 1.0)
			normals[idx] = Vector3((hx0 - hx1) / dx, 1.0, (hz0 - hz1) / dz).normalized()

	var ptr := 0
	for iz in steps:
		for ix in steps:
			var a := iz * row_len + ix
			var b := a + 1
			var c := a + row_len
			var d := c + 1
			indices[ptr] = a
			indices[ptr + 1] = b
			indices[ptr + 2] = d
			indices[ptr + 3] = a
			indices[ptr + 4] = d
			indices[ptr + 5] = c
			ptr += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _build_props(chunk_node: Node3D, body: StaticBody3D, props: Array) -> void:
	if props.is_empty():
		return

	var batches := {} # key -> Array[Transform3D]
	for p: Dictionary in props:
		var kind := int(p.kind)
		var pos := Vector3(float(p.x), float(p.y), float(p.z))
		var yaw := float(p.yaw)
		var s := Vector3(float(p.sx), float(p.sy), float(p.sz))
		var color := Color.hex(int(p.color))
		var hex := color.to_html(false)

		match kind:
			GENERATOR.PropKind.OAK_TREE:
				var h := s.y
				_push_batch(batches, "post|" + _trunk_key(), Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(h * 0.11, h * 0.53, h * 0.11)), pos + Vector3.UP * h * 0.24))
				_push_batch(batches, "CrownSpray|kit", Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(0.58, 0.62, 0.61) * h), pos + Vector3.UP * h * 0.72))
				_push_batch(batches, "leaf|" + hex, Transform3D(Basis.from_euler(Vector3(-0.55, yaw, 0.12)).scaled_local(Vector3(0.82, 0.74, 1.0) * h), pos + Vector3.UP * h * 0.74))
				_add_cylinder_collider(body, pos + Vector3.UP * h * 0.27, h * 0.08, h * 0.54)
			GENERATOR.PropKind.PINE_TREE:
				var h := s.y
				_push_batch(batches, "post|" + _trunk_key(), Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(h * 0.11, h * 0.50, h * 0.11)), pos + Vector3.UP * h * 0.24))
				_push_batch(batches, "MountainPine|kit", Transform3D(Basis(Vector3.UP, yaw).scaled_local(s), pos))
				_add_cylinder_collider(body, pos + Vector3.UP * h * 0.27, h * 0.08, h * 0.54)
			GENERATOR.PropKind.ROCK:
				_push_batch(batches, "rock|" + hex, Transform3D(Basis(Vector3.UP, yaw).scaled_local(s), pos))
				_add_box_collider(body, pos, s * 0.68, yaw)
			GENERATOR.PropKind.RUIN_PILLAR:
				_push_batch(batches, "block|" + hex, Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(1.05, s.y, 1.05)), pos + Vector3.UP * s.y * 0.5))
				_add_box_collider(body, pos + Vector3.UP * s.y * 0.5, Vector3(1.05, s.y, 1.05), yaw)
			GENERATOR.PropKind.GRASS_TUFT:
				_push_batch(batches, "MeadowTuft|foliage", Transform3D(Basis(Vector3.UP, yaw).scaled_local(s), pos))
			GENERATOR.PropKind.REEDS:
				_push_batch(batches, "Reeds|foliage", Transform3D(Basis(Vector3.UP, yaw).scaled_local(s), pos))
			GENERATOR.PropKind.FERN:
				_push_batch(batches, "BrakeFern|foliage", Transform3D(Basis(Vector3.UP, yaw).scaled_local(s), pos))
			GENERATOR.PropKind.FLOWER:
				_push_batch(batches, "Foxgloves|foliage", Transform3D(Basis(Vector3.UP, yaw).scaled_local(s), pos))

	for key: String in batches:
		var parts := key.split("|")
		var mesh_name := parts[0]
		if not _meshes.has(mesh_name):
			continue
		var list: Array = batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _meshes[mesh_name]
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		if mesh_name == "leaf":
			node.material_override = _get_leaf_material(parts[1])
		elif parts[1] == "foliage":
			node.visibility_range_end = _foliage_visibility_end
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif mesh_name == "post":
			node.material_override = _trunk_material
		elif mesh_name == "rock" or mesh_name == "block":
			node.material_override = _stone_material
		chunk_node.add_child(node)


static func _push_batch(batches: Dictionary, key: String, t: Transform3D) -> void:
	if not batches.has(key):
		batches[key] = []
	batches[key].append(t)


static func _trunk_key() -> String:
	return "736044"


static func _add_box_collider(body: StaticBody3D, pos: Vector3, dims: Vector3, yaw: float) -> void:
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dims
	col.shape = box
	col.position = pos
	col.rotation.y = yaw
	body.add_child(col)


static func _add_cylinder_collider(body: StaticBody3D, pos: Vector3, radius: float, height: float) -> void:
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	col.shape = cyl
	col.position = pos
	body.add_child(col)


func _get_leaf_material(hex: String) -> ShaderMaterial:
	if not _leaf_materials.has(hex):
		var mat := ShaderMaterial.new()
		mat.shader = LEAF
		mat.set_shader_parameter("leaf", LEAF_TEXTURE)
		mat.set_shader_parameter("tint", Color(hex))
		_leaf_materials[hex] = mat
	return _leaf_materials[hex]


func _build_shared_assets() -> void:
	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = BANK
	_terrain_material.set_shader_parameter("brush", BRUSH)

	_stone_material = StandardMaterial3D.new()
	_stone_material.albedo_color = Color("9c8b76")
	_stone_material.roughness = 0.94

	_trunk_material = StandardMaterial3D.new()
	_trunk_material.albedo_color = Color("736044")
	_trunk_material.roughness = 0.92

	var kit: Node3D = KIT.instantiate()
	for m: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
		var mesh_name := str(m.name)
		if mesh_name in ["CrownSpray", "MountainPine", "BrakeFern", "MeadowTuft", "Foxgloves", "Reeds", "Crag0"]:
			_meshes[mesh_name] = m.mesh
	kit.free()

	if _meshes.has("Crag0"):
		_meshes["rock"] = _meshes["Crag0"]
	else:
		_meshes["rock"] = BoxMesh.new()

	var block := BoxMesh.new()
	_meshes["block"] = block

	var post := CylinderMesh.new()
	post.radial_segments = 8
	post.height = 1.0
	_meshes["post"] = post

	var leaf := QuadMesh.new()
	_meshes["leaf"] = leaf
