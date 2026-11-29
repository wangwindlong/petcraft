extends Control
signal navigation_attempted(world_xz: Vector2, ok: bool)

const VALLEY = preload("res://world/valley.gd")

static var _valley_tex: ImageTexture

var field
var font := ThemeDB.fallback_font
var map_scale := 2.0
var interactive := true
var circular := true
var follow_player := true
var _hover_local := Vector2(-1, -1)
var _hovering := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = not circular
	mouse_exited.connect(func() -> void: _hovering = false)


func _has_point(point: Vector2) -> bool:
	if circular:
		return point.distance_to(size * 0.5) <= _map_radius() + 3.0
	return Rect2(Vector2.ZERO, size).has_point(point)


func _process(_delta: float) -> void:
	queue_redraw()


func _map_radius() -> float:
	return minf(size.x, size.y) * (65.0 / 144.0)


func get_center_world() -> Vector2:
	var global_p := _player_global_xz()
	if follow_player:
		return global_p
	return Vector2.ZERO if global_p.length() < 46.0 else global_p


func _player_global_xz() -> Vector2:
	if not is_instance_valid(field):
		return Vector2.ZERO
	return field.current_global_xz() if field.has_method("current_global_xz") else Vector2(field.player.position.x, field.player.position.z)


func project(p: Vector2, center_world := Vector2.ZERO) -> Vector2:
	return size * 0.5 + (p - center_world) * map_scale


func unproject(screen_pos: Vector2, center_world := Vector2.ZERO) -> Vector2:
	return center_world + (screen_pos - size * 0.5) / map_scale


func _gui_input(event: InputEvent) -> void:
	if not is_instance_valid(field) or not interactive:
		return
	var c := size * 0.5
	var radius := _map_radius()
	if event is InputEventMouseMotion:
		_hover_local = event.position
		_hovering = event.position.distance_to(c) <= radius if circular else Rect2(Vector2.ZERO, size).has_point(event.position)
		return
	if event is InputEventMouseButton and event.pressed:
		if circular and event.position.distance_to(c) > radius + 3.0:
			return
		if not circular and not Rect2(Vector2.ZERO, size).has_point(event.position):
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			var target_xz := unproject(event.position, get_center_world())
			var ok: bool = field.navigate_to(target_xz, event.double_click)
			navigation_attempted.emit(target_xz, ok)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if field.has_method("cancel_auto_movement"):
				field.cancel_auto_movement()
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			map_scale = clampf(map_scale + 0.3, 0.70, 4.80)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			map_scale = clampf(map_scale - 0.3, 0.70, 4.80)
			accept_event()


func _draw() -> void:
	if not is_instance_valid(field):
		return
	var c := size * 0.5
	var radius := _map_radius()
	var inner_radius := (radius - 3.0) if circular else size.length()
	var global_p := _player_global_xz()
	var center_world := get_center_world()

	if circular:
		draw_circle(c, radius + 3.0, Color("243c32e9"), true, -1, true)
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color("243c32f2"), true)

	_ensure_valley_texture()
	if center_world.length() < 120.0:
		if circular:
			var segs := 56
			var poly := PackedVector2Array()
			var uvs := PackedVector2Array()
			var cols := PackedColorArray()
			for i in segs:
				var a := TAU * float(i) / float(segs)
				var pt := c + Vector2(cos(a), sin(a)) * inner_radius
				var w := unproject(pt, center_world)
				poly.append(pt)
				uvs.append((w + Vector2(48.0, 48.0)) / 96.0)
				cols.append(Color.WHITE)
			draw_polygon(poly, cols, uvs, _valley_tex)
		else:
			var tl_v := project(Vector2(-48.0, -48.0), center_world)
			var br_v := project(Vector2(48.0, 48.0), center_world)
			draw_texture_rect(_valley_tex, Rect2(tl_v, br_v - tl_v), false)

	_draw_world_grid(c, inner_radius, center_world)

	if is_instance_valid(field.chunk_manager):
		var cs: float = field.chunk_manager.chunk_size
		var pc := Vector2i(floori(center_world.x / cs), floori(center_world.y / cs))
		var half_span_px := inner_radius if circular else maxf(size.x, size.y) * 0.5
		var chunk_span := ceili(half_span_px / (cs * map_scale)) + 1
		var clip_half := inner_radius * 0.74
		var clip_box := Rect2(c - Vector2(clip_half, clip_half), Vector2(clip_half * 2.0, clip_half * 2.0)) if circular else Rect2(Vector2.ZERO, size)
		for dz in range(-chunk_span, chunk_span + 1):
			for dx in range(-chunk_span, chunk_span + 1):
				var cc := Vector2i(pc.x + dx, pc.y + dz)
				var tl := project(Vector2(cc.x * cs, cc.y * cs), center_world)
				var rect := Rect2(tl, Vector2(cs, cs) * map_scale)
				var clipped := rect.intersection(clip_box)
				if clipped.has_area():
					var meta: Dictionary = field.chunk_manager.get_chunk_meta(cc)
					if not meta.is_empty():
						var fill := Color("598f6828") if meta.get("from_cache", false) else Color("d4b26a28")
						draw_rect(clipped, fill, true)
					draw_rect(clipped, Color("49604b66"), false, 1.0)

	if center_world.length() < 120.0:
		var prev_pt := Vector2.ZERO
		var has_prev := false
		for z in range(-43, 44, 2):
			var pt := project(Vector2(VALLEY.river(z), z), center_world)
			if has_prev:
				_draw_map_line(prev_pt, pt, c, inner_radius, Color("72a69c"), maxf(2.5, 2.4 * map_scale))
			prev_pt = pt
			has_prev = true
		for bz in [-21.0, 29.0]:
			var bx: float = VALLEY.river(bz)
			var b0 := project(Vector2(bx - 5.2, bz), center_world)
			var b1 := project(Vector2(bx + 5.2, bz), center_world)
			_draw_map_line(b0, b1, c, inner_radius, Color("d4b47c"), maxf(2.6, 2.0 * map_scale))

		for id in field.pets:
			var location: Vector2 = Dex.species[id].field_location
			var dot := project(location, center_world)
			if _inside_map(dot, c, inner_radius):
				var r := 3.2 if circular else 4.8
				draw_circle(dot, r, Color(Dex.TINT[Dex.species[id].element]), true, -1, true)
				if field.target == id:
					draw_arc(dot, r + 3.4, 0, TAU, 32, Color("ffe1a2"), 1.8, true)
				if not circular:
					draw_string(font, dot + Vector2(7, 4), Dex.species[id].title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f6efd6"))

	for item in field.remotes.values():
		var rdot := project(Vector2(item.pos.x, item.pos.z), center_world)
		if _inside_map(rdot, c, inner_radius):
			draw_circle(rdot, 3.0 if circular else 4.2, Color("a5dfff"))

	if field.has_method("is_navigating") and field.is_navigating():
		var waypoints: PackedVector2Array = field.get_nav_waypoints()
		var idx: int = field.get_nav_index()
		var prev := project(global_p, center_world)
		for i in range(idx, waypoints.size()):
			var next := project(waypoints[i], center_world)
			_draw_map_line(prev, next, c, inner_radius, Color("ffe1a2d8"), 2.2 if circular else 2.8)
			prev = next
		var goal_dot := project(field.get_nav_goal_xz(), center_world)
		if _inside_map(goal_dot, c, inner_radius):
			var pulse := (4.8 if circular else 6.8) + 1.1 * sin(float(Time.get_ticks_msec()) * 0.006)
			draw_arc(goal_dot, pulse, 0, TAU, 24, Color("ffe1a2"), 1.8, true)
			draw_circle(goal_dot, 2.6 if circular else 3.6, Color("fff4d4"), true, -1, true)
		elif circular:
			var rim := c + (goal_dot - c).normalized() * (inner_radius - 2.0)
			draw_circle(rim, 3.2, Color("ffe1a2"), true, -1, true)

	if _hovering and _inside_map(_hover_local, c, inner_radius):
		draw_arc(_hover_local, 4.5 if circular else 6.0, 0, TAU, 20, Color("ffe1a28c"), 1.3, true)

	var pos := project(global_p, center_world)
	var dir := Vector2(-sin(field.yaw), -cos(field.yaw))
	var arrow_scale := 1.0 if circular else 1.25
	draw_colored_polygon(
		PackedVector2Array([
			pos + dir * 6.0 * arrow_scale,
			pos - dir * 4.0 * arrow_scale + dir.orthogonal() * 4.0 * arrow_scale,
			pos - dir * 4.0 * arrow_scale - dir.orthogonal() * 4.0 * arrow_scale,
		]),
		Color("fff4d4")
	)

	if circular:
		draw_arc(c, radius, 0, TAU, 96, Color("bca77a"), 1.5, true)
		draw_string(font, Vector2(c.x - 4, c.y - radius + 11.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f1d6a1"))
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color("bca77a"), false, 1.5)
		draw_string(font, Vector2(c.x - 5, 16.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("f1d6a1"))


func _inside_map(pt: Vector2, c: Vector2, inner_radius: float) -> bool:
	if circular:
		return pt.distance_to(c) <= inner_radius
	return Rect2(Vector2.ZERO, size).has_point(pt)


func _draw_world_grid(c: Vector2, inner_radius: float, center_world: Vector2) -> void:
	var step := 12.0
	var half_m := (inner_radius if circular else maxf(size.x, size.y) * 0.5) / map_scale
	var x0 := floori((center_world.x - half_m) / step) * int(step)
	var x1 := ceili((center_world.x + half_m) / step) * int(step)
	var z0 := floori((center_world.y - half_m) / step) * int(step)
	var z1 := ceili((center_world.y + half_m) / step) * int(step)
	var grid_col := Color("6f8a7536")
	for gx in range(x0, x1 + 1, int(step)):
		var a := project(Vector2(float(gx), center_world.y - half_m), center_world)
		var b := project(Vector2(float(gx), center_world.y + half_m), center_world)
		_draw_map_line(a, b, c, inner_radius, grid_col, 1.0)
	for gz in range(z0, z1 + 1, int(step)):
		var a := project(Vector2(center_world.x - half_m, float(gz)), center_world)
		var b := project(Vector2(center_world.x + half_m, float(gz)), center_world)
		_draw_map_line(a, b, c, inner_radius, grid_col, 1.0)


func _draw_map_line(a: Vector2, b: Vector2, center: Vector2, max_r: float, color: Color, width: float) -> void:
	if not circular:
		draw_line(a, b, color, width, true)
		return
	var da := a.distance_to(center) <= max_r
	var db := b.distance_to(center) <= max_r
	if da and db:
		draw_line(a, b, color, width, true)
		return
	var d := b - a
	var f := a - center
	var aa := d.dot(d)
	if aa < 0.0001:
		return
	var bb := 2.0 * f.dot(d)
	var cc := f.dot(f) - max_r * max_r
	var disc := bb * bb - 4.0 * aa * cc
	if disc < 0.0:
		return
	var sq := sqrt(disc)
	var t0 := clampf((-bb - sq) / (2.0 * aa), 0.0, 1.0)
	var t1 := clampf((-bb + sq) / (2.0 * aa), 0.0, 1.0)
	if t1 > t0:
		draw_line(a + d * t0, a + d * t1, color, width, true)


static func _ensure_valley_texture() -> void:
	if _valley_tex != null:
		return
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var bg := Color("243c32")
	for iz in n:
		var wz := -48.0 + (float(iz) + 0.5) / float(n) * 96.0
		for ix in n:
			if ix == 0 or ix == n - 1 or iz == 0 or iz == n - 1:
				img.set_pixel(ix, iz, bg)
				continue
			var wx := -48.0 + (float(ix) + 0.5) / float(n) * 96.0
			var h := VALLEY.ground(wx, wz)
			var pdist := VALLEY.path_distance(wx, wz)
			var rdist := absf(wx - VALLEY.river(wz)) - VALLEY.river_radius(wz)
			var c := Color("33513f").lerp(Color("45684c"), clampf(0.5 + 0.25 * sin(wx * 0.15) + 0.25 * cos(wz * 0.15), 0.0, 1.0))
			if h > 1.1:
				c = c.lerp(Color("616f56"), clampf((h - 1.1) / 2.2, 0.0, 0.85))
			var trail := 1.0 - smoothstep(1.0, 2.8, pdist)
			c = c.lerp(Color("8e835d"), trail * 0.85)
			if rdist < 1.8:
				c = c.lerp(Color("747f60"), (1.0 - smoothstep(0.0, 1.8, rdist)) * 0.7)
			if rdist < 0.2:
				c = Color("4b827b")
			if absf(wx) > 34.0 or wz < -35.5 or (wz > 39.5 and absf(wx) > 6.5):
				c = c.lerp(Color("22362c"), 0.7)
			img.set_pixel(ix, iz, c)
	_valley_tex = ImageTexture.create_from_image(img)
