extends RefCounted
## Grid A* pathfinder in global XZ backed by 3D physics terrain & obstacle queries.
## Handles authored Windrest Valley landmarks (bridges, stone arches, fences, cliffs)
## as well as streamed open-world chunks and floating-origin offsets.

const CELL_SIZE := 1.0
const WATER_LEVEL := -0.58
const MIN_FLOOR_NORMAL_Y := 0.72
const MAX_STEP_PER_METER := 0.68
const CLEARANCE_RADIUS := 0.30
const CLEARANCE_HEIGHT := 1.25
const CLEARANCE_CENTER_OFFSET := 0.96
const MAX_SEARCH_PADDING := 42.0
const MAX_QUERY_RADIUS := 128.0
const MAX_EXPANSIONS := 15000
const GOAL_SNAP_RADIUS := 18

const DIRS := [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1),
	Vector2i(1, 1),
	Vector2i(1, -1),
	Vector2i(-1, 1),
	Vector2i(-1, -1),
]

var _ray_query := PhysicsRayQueryParameters3D.new()
var _shape_query := PhysicsShapeQueryParameters3D.new()
var _clearance_capsule := CapsuleShape3D.new()
var _sweep_capsule := CapsuleShape3D.new()


func _init() -> void:
	_clearance_capsule.radius = CLEARANCE_RADIUS
	_clearance_capsule.height = CLEARANCE_HEIGHT
	_sweep_capsule.radius = 0.28
	_sweep_capsule.height = 1.20
	_shape_query.shape = _clearance_capsule
	_shape_query.collision_mask = 1
	_ray_query.collision_mask = 1


## Finds a smoothed path in global XZ coordinates from start_global_xz to goal_global_xz.
## Returns {"ok": bool, "goal": Vector2, "waypoints": PackedVector2Array}.
func find_path(field: Node, start_global_xz: Vector2, goal_global_xz: Vector2) -> Dictionary:
	var player: CharacterBody3D = field.player
	if not is_instance_valid(player) or not player.is_inside_tree():
		return {"ok": false, "goal": goal_global_xz, "waypoints": PackedVector2Array()}

	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var exclude := [player.get_rid()]
	_ray_query.exclude = exclude
	_shape_query.exclude = exclude

	var floating_origin: Vector2 = field.floating_origin_xz
	var start_cell := _world_to_cell(start_global_xz)
	var raw_goal_cell := _world_to_cell(goal_global_xz)

	# Clamp distant targets to loaded physics bounds so intermediate legs stay reliable.
	var delta_goal := goal_global_xz - start_global_xz
	var clamped_goal_xz := goal_global_xz
	if delta_goal.length() > MAX_QUERY_RADIUS - 12.0:
		clamped_goal_xz = start_global_xz + delta_goal.normalized() * (MAX_QUERY_RADIUS - 12.0)
		raw_goal_cell = _world_to_cell(clamped_goal_xz)

	var min_x := mini(start_cell.x, raw_goal_cell.x) - int(MAX_SEARCH_PADDING)
	var max_x := maxi(start_cell.x, raw_goal_cell.x) + int(MAX_SEARCH_PADDING)
	var min_z := mini(start_cell.y, raw_goal_cell.y) - int(MAX_SEARCH_PADDING)
	var max_z := maxi(start_cell.y, raw_goal_cell.y) + int(MAX_SEARCH_PADDING)

	var cell_cache := {}
	var start_info := _sample_cell(field, space, floating_origin, start_cell, cell_cache, true)
	if not start_info.walkable:
		var nearest_start := _find_nearest_walkable(field, space, floating_origin, start_cell, start_global_xz, 4, cell_cache)
		if nearest_start.found:
			start_cell = nearest_start.cell
			start_info = nearest_start.info

	var goal_cell := raw_goal_cell
	var goal_info := _sample_cell(field, space, floating_origin, goal_cell, cell_cache, false)
	var snapped_goal_xz := clamped_goal_xz
	if not goal_info.walkable:
		var snapped := _find_nearest_walkable(field, space, floating_origin, raw_goal_cell, clamped_goal_xz, GOAL_SNAP_RADIUS, cell_cache)
		if not snapped.found:
			return {"ok": false, "goal": goal_global_xz, "waypoints": PackedVector2Array()}
		goal_cell = snapped.cell
		goal_info = snapped.info
		snapped_goal_xz = _cell_to_world(goal_cell)

	if start_cell == goal_cell:
		return {
			"ok": true,
			"goal": snapped_goal_xz,
			"goal_y": float(goal_info.y),
			"waypoints": PackedVector2Array([snapped_goal_xz]),
		}

	var open_heap := [] # Array of [f_score, g_score, Vector2i]
	var g_scores := {start_cell: 0.0}
	var came_from := {}
	var closed := {}
	_heap_push(open_heap, [_heuristic(start_cell, goal_cell), 0.0, start_cell])

	var expansions := 0
	var reached := false
	var best_fallback := start_cell
	var best_fallback_dist := _heuristic(start_cell, goal_cell)

	while not open_heap.is_empty() and expansions < MAX_EXPANSIONS:
		var current_item: Array = _heap_pop(open_heap)
		var current: Vector2i = current_item[2]
		if closed.has(current):
			continue
		closed[current] = true
		expansions += 1

		var h_cur := _heuristic(current, goal_cell)
		if h_cur < best_fallback_dist:
			best_fallback_dist = h_cur
			best_fallback = current

		if current == goal_cell:
			reached = true
			break

		var cur_info: Dictionary = cell_cache[current]
		for d: Vector2i in DIRS:
			var nb := current + d
			if nb.x < min_x or nb.x > max_x or nb.y < min_z or nb.y > max_z:
				continue
			if closed.has(nb):
				continue

			var nb_info := _sample_cell(field, space, floating_origin, nb, cell_cache, false)
			if not nb_info.walkable:
				continue

			# Disallow cutting corners past blocked cardinal neighbors on diagonal moves.
			if d.x != 0 and d.y != 0:
				var c1 := _sample_cell(field, space, floating_origin, Vector2i(current.x + d.x, current.y), cell_cache, false)
				var c2 := _sample_cell(field, space, floating_origin, Vector2i(current.x, current.y + d.y), cell_cache, false)
				if not c1.walkable or not c2.walkable:
					continue

			if not _can_traverse_edge(space, floating_origin, current, cur_info, nb, nb_info):
				continue

			var step_cost := (1.41421356 if (d.x != 0 and d.y != 0) else 1.0) * CELL_SIZE
			var slope_penalty := absf(float(nb_info.y) - float(cur_info.y)) * 0.35
			var tentative_g := float(g_scores[current]) + step_cost + slope_penalty
			if tentative_g < float(g_scores.get(nb, INF)):
				came_from[nb] = current
				g_scores[nb] = tentative_g
				_heap_push(open_heap, [tentative_g + _heuristic(nb, goal_cell), tentative_g, nb])

	var end_cell := goal_cell if reached else best_fallback
	if end_cell == start_cell and not reached:
		return {"ok": false, "goal": goal_global_xz, "waypoints": PackedVector2Array()}

	var raw_cells: Array[Vector2i] = []
	var cursor := end_cell
	while cursor != start_cell:
		raw_cells.append(cursor)
		if not came_from.has(cursor):
			break
		cursor = came_from[cursor]
	raw_cells.append(start_cell)
	raw_cells.reverse()

	var raw_points := PackedVector2Array()
	raw_points.append(start_global_xz)
	for i in range(1, raw_cells.size() - 1):
		raw_points.append(_cell_to_world(raw_cells[i]))
	var final_goal := snapped_goal_xz if reached else _cell_to_world(end_cell)
	var final_goal_y := float(goal_info.y) if reached else float(cell_cache[end_cell].y)
	raw_points.append(final_goal)

	var smoothed := _smooth_path(field, space, floating_origin, raw_points, cell_cache)
	# Drop the start point itself so index 0 is the first waypoint ahead.
	if smoothed.size() > 1:
		smoothed.remove_at(0)

	return {
		"ok": true,
		"goal": final_goal,
		"goal_y": final_goal_y,
		"waypoints": smoothed,
	}


static func _world_to_cell(global_xz: Vector2) -> Vector2i:
	return Vector2i(roundi(global_xz.x / CELL_SIZE), roundi(global_xz.y / CELL_SIZE))


static func _cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x) * CELL_SIZE, float(cell.y) * CELL_SIZE)


static func _heuristic(a: Vector2i, b: Vector2i) -> float:
	var dx := absf(float(a.x - b.x))
	var dz := absf(float(a.y - b.y))
	return (dx + dz + (1.41421356 - 2.0) * minf(dx, dz)) * CELL_SIZE


func _find_nearest_walkable(
	field: Node,
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	center_cell: Vector2i,
	target_xz: Vector2,
	max_ring: int,
	cell_cache: Dictionary
) -> Dictionary:
	var best_cell := center_cell
	var best_info := {}
	var best_dist_sq := INF
	for r in range(1, max_ring + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var c := Vector2i(center_cell.x + dx, center_cell.y + dz)
				var info := _sample_cell(field, space, floating_origin, c, cell_cache, false)
				if not info.walkable:
					continue
				# Skip cells directly inside tall canyon rock spires.
				if _is_inside_overhead_rock(space, floating_origin, c, float(info.y)):
					continue
				var d2 := _cell_to_world(c).distance_squared_to(target_xz)
				if d2 < best_dist_sq:
					best_dist_sq = d2
					best_cell = c
					best_info = info
		if best_dist_sq < INF:
			return {"found": true, "cell": best_cell, "info": best_info}
	return {"found": false}


func _is_inside_overhead_rock(space: PhysicsDirectSpaceState3D, floating_origin: Vector2, cell: Vector2i, floor_y: float) -> bool:
	var world_xz := _cell_to_world(cell)
	var lx := world_xz.x - floating_origin.x
	var lz := world_xz.y - floating_origin.y
	_ray_query.from = Vector3(lx, floor_y + 38.0, lz)
	_ray_query.to = Vector3(lx, floor_y + 1.5, lz)
	var hit := space.intersect_ray(_ray_query)
	if hit.is_empty():
		return false
	var collider: Object = hit.get("collider")
	return collider != null and collider.name == "CanyonRock"


func _sample_cell(
	field: Node,
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	cell: Vector2i,
	cell_cache: Dictionary,
	allow_water: bool
) -> Dictionary:
	if cell_cache.has(cell):
		var cached: Dictionary = cell_cache[cell]
		if allow_water and not cached.walkable and cached.get("water_only", false):
			return {"walkable": true, "y": cached.y, "water_only": true}
		return cached

	var world_xz := _cell_to_world(cell)
	var base_y: float = field.ground_at(world_xz.x, world_xz.y)
	var lx := world_xz.x - floating_origin.x
	var lz := world_xz.y - floating_origin.y

	# Start ray below high arch keystones (+2.2m) while staying above bridge decks (y ≈ 1.0 over riverbed).
	var ray_top := maxf(base_y + 2.2, 2.2)
	_ray_query.from = Vector3(lx, ray_top, lz)
	_ray_query.to = Vector3(lx, base_y - 1.5, lz)
	var hit := space.intersect_ray(_ray_query)

	var surface_y := base_y
	var normal_y := 1.0
	if not hit.is_empty():
		surface_y = float(hit.position.y)
		normal_y = float(hit.normal.y)
	else:
		# Estimate terrain normal when chunk physics is not yet attached.
		var nx: float = field.ground_at(world_xz.x - 0.2, world_xz.y) - field.ground_at(world_xz.x + 0.2, world_xz.y)
		var nz: float = field.ground_at(world_xz.x, world_xz.y - 0.2) - field.ground_at(world_xz.x, world_xz.y + 0.2)
		normal_y = Vector3(nx, 0.4, nz).normalized().y

	if normal_y < MIN_FLOOR_NORMAL_Y:
		var steep := {"walkable": false, "y": surface_y, "water_only": false}
		cell_cache[cell] = steep
		return steep

	var in_water := surface_y < WATER_LEVEL
	_shape_query.shape = _clearance_capsule
	_shape_query.transform = Transform3D(Basis.IDENTITY, Vector3(lx, surface_y + CLEARANCE_CENTER_OFFSET, lz))
	_shape_query.motion = Vector3.ZERO
	var hits := space.intersect_shape(_shape_query, 1)
	if not hits.is_empty():
		var blocked := {"walkable": false, "y": surface_y, "water_only": false}
		cell_cache[cell] = blocked
		return blocked

	var info := {"walkable": not in_water, "y": surface_y, "water_only": in_water}
	cell_cache[cell] = info
	if allow_water and in_water:
		return {"walkable": true, "y": surface_y, "water_only": true}
	return info


func _can_traverse_edge(
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	a: Vector2i,
	a_info: Dictionary,
	b: Vector2i,
	b_info: Dictionary
) -> bool:
	var ya := float(a_info.y)
	var yb := float(b_info.y)
	var dist := _cell_to_world(a).distance_to(_cell_to_world(b))
	if absf(yb - ya) > MAX_STEP_PER_METER * dist:
		return false
	return _sweep_clear(space, floating_origin, _cell_to_world(a), ya, _cell_to_world(b), yb)


func _sweep_clear(
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	from_xz: Vector2,
	from_y: float,
	to_xz: Vector2,
	to_y: float
) -> bool:
	var p0 := Vector3(from_xz.x - floating_origin.x, from_y + CLEARANCE_CENTER_OFFSET, from_xz.y - floating_origin.y)
	var p1 := Vector3(to_xz.x - floating_origin.x, to_y + CLEARANCE_CENTER_OFFSET, to_xz.y - floating_origin.y)
	var motion := p1 - p0
	if motion.length_squared() < 0.0001:
		return true
	_shape_query.shape = _sweep_capsule
	_shape_query.transform = Transform3D(Basis.IDENTITY, p0)
	_shape_query.motion = motion
	var frac: PackedFloat32Array = space.cast_motion(_shape_query)
	_shape_query.motion = Vector3.ZERO
	if frac.size() >= 1 and frac[0] < 0.99:
		return false
	return true


func _smooth_path(
	field: Node,
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	points: PackedVector2Array,
	cell_cache: Dictionary
) -> PackedVector2Array:
	if points.size() <= 2:
		return points
	var result := PackedVector2Array()
	result.append(points[0])
	var anchor_idx := 0
	while anchor_idx < points.size() - 1:
		var furthest := anchor_idx + 1
		for candidate in range(points.size() - 1, anchor_idx + 1, -1):
			if _segment_walkable(field, space, floating_origin, points[anchor_idx], points[candidate], cell_cache):
				furthest = candidate
				break
		result.append(points[furthest])
		anchor_idx = furthest
	return result


func _segment_walkable(
	field: Node,
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	a_xz: Vector2,
	b_xz: Vector2,
	cell_cache: Dictionary
) -> bool:
	var total := a_xz.distance_to(b_xz)
	if total < 0.1:
		return true
	var steps := maxi(2, ceili(total / 0.65))
	var prev_xz := a_xz
	var prev_info := _sample_point_walkable(field, space, floating_origin, prev_xz, cell_cache)
	if not prev_info.walkable:
		return false
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var cur_xz := a_xz.lerp(b_xz, t)
		var cur_info := _sample_point_walkable(field, space, floating_origin, cur_xz, cell_cache)
		if not cur_info.walkable:
			return false
		var seg_dist := prev_xz.distance_to(cur_xz)
		if absf(float(cur_info.y) - float(prev_info.y)) > MAX_STEP_PER_METER * seg_dist:
			return false
		if not _sweep_clear(space, floating_origin, prev_xz, float(prev_info.y), cur_xz, float(cur_info.y)):
			return false
		prev_xz = cur_xz
		prev_info = cur_info
	return true


func _sample_point_walkable(
	field: Node,
	space: PhysicsDirectSpaceState3D,
	floating_origin: Vector2,
	world_xz: Vector2,
	cell_cache: Dictionary
) -> Dictionary:
	var cell := _world_to_cell(world_xz)
	if _cell_to_world(cell).distance_squared_to(world_xz) < 0.04 and cell_cache.has(cell):
		return cell_cache[cell]
	var base_y: float = field.ground_at(world_xz.x, world_xz.y)
	var lx := world_xz.x - floating_origin.x
	var lz := world_xz.y - floating_origin.y
	_ray_query.from = Vector3(lx, maxf(base_y + 2.2, 2.2), lz)
	_ray_query.to = Vector3(lx, base_y - 1.5, lz)
	var hit := space.intersect_ray(_ray_query)
	var surface_y := base_y
	var normal_y := 1.0
	if not hit.is_empty():
		surface_y = float(hit.position.y)
		normal_y = float(hit.normal.y)
	if normal_y < MIN_FLOOR_NORMAL_Y or surface_y < WATER_LEVEL:
		return {"walkable": false, "y": surface_y}
	_shape_query.shape = _clearance_capsule
	_shape_query.transform = Transform3D(Basis.IDENTITY, Vector3(lx, surface_y + CLEARANCE_CENTER_OFFSET, lz))
	_shape_query.motion = Vector3.ZERO
	if not space.intersect_shape(_shape_query, 1).is_empty():
		return {"walkable": false, "y": surface_y}
	return {"walkable": true, "y": surface_y}


static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var idx := heap.size() - 1
	while idx > 0:
		var parent := (idx - 1) >> 1
		if float(heap[idx][0]) < float(heap[parent][0]):
			var tmp: Array = heap[idx]
			heap[idx] = heap[parent]
			heap[parent] = tmp
			idx = parent
		else:
			break


static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var idx := 0
		var n := heap.size()
		while true:
			var left := idx * 2 + 1
			var right := left + 1
			var smallest := idx
			if left < n and float(heap[left][0]) < float(heap[smallest][0]):
				smallest = left
			if right < n and float(heap[right][0]) < float(heap[smallest][0]):
				smallest = right
			if smallest == idx:
				break
			var tmp: Array = heap[idx]
			heap[idx] = heap[smallest]
			heap[smallest] = tmp
			idx = smallest
	return top
