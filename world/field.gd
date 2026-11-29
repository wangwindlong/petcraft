extends SubViewportContainer
signal engage(species_id: String)
const VALLEY = preload("res://world/valley.gd")
const VALLEY_SCENE = preload("res://world/valley.tscn")
const EXPLORER = preload("res://presentation/explorer.gd")
const PET = preload("res://presentation/pet_actor.gd")
const LOCATION_PROVIDER = preload("res://world/location_provider.gd")
const CHUNK_MANAGER = preload("res://world/chunk_manager.gd")
const NAVIGATOR = preload("res://world/field_navigator.gd")
const START := Vector2(6.0,18.4)
const FLOATING_RECENTER_M := 768.0
const DOUBLE_TAP_WINDOW_MSEC := 320
var viewport_3d := SubViewport.new()
var root_3d := Node3D.new()
var valley: Node3D
var location_provider: Node
var chunk_manager: Node3D
var player := CharacterBody3D.new()
var explorer = EXPLORER.new()
var camera := Camera3D.new()
var pets := {}
var remotes := {}
var target := ""
var nearest := ""
var focus_id := ""
var distance := 0.
var yaw := -.24
var pitch := .099
var distance_camera := 7.45
var clock := 0.
var net_clock := 0.
var pivot := Vector3.ZERO
var locked := false
var last_look := {}
var camera_drag := false
var field_font := SystemFont.new()
var floating_origin_xz := Vector2.ZERO
var _gps_follow_active := false
var _gps_target_local_xz := Vector2.ZERO
var navigator := NAVIGATOR.new()
var _last_w_press_msec := -10000
var _double_tap_sprint := false
var _w_was_physically_held := false
var _auto_walk_active := false
var _nav_active := false
var _nav_waypoints := PackedVector2Array()
var _nav_index := 0
var _nav_goal_xz := Vector2.ZERO
var _nav_goal_y := 0.0
var _nav_sprint := false
var _nav_stuck_timer := 0.0
var _nav_last_pos := Vector2.ZERO
var _nav_replan_count := 0
var _nav_marker: Node3D
var _nav_marker_diamond: MeshInstance3D

func _ready() -> void:
	stretch = true
	viewport_3d.own_world_3d = true
	viewport_3d.msaa_3d = Viewport.MSAA_2X
	add_child(viewport_3d)
	viewport_3d.add_child(root_3d)
	valley = VALLEY_SCENE.instantiate()
	root_3d.add_child(valley)
	chunk_manager = CHUNK_MANAGER.new()
	root_3d.add_child(chunk_manager)
	location_provider = LOCATION_PROVIDER.new()
	location_provider.chunk_size = chunk_manager.chunk_size
	add_child(location_provider)
	location_provider.gps_target_world_changed.connect(_on_gps_target_changed)
	root_3d.add_child(player)
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .29
	capsule.height = 1.75
	collision.shape = capsule
	collision.position.y = .875
	player.add_child(collision)
	player.floor_snap_length = .42
	player.add_child(explorer)
	explorer.rotation.y = PI
	apply_look()
	root_3d.add_child(camera)
	camera.fov = 54
	camera.far = 180
	field_font.font_names = PackedStringArray(["Noto Sans CJK SC","Microsoft YaHei","PingFang SC"])
	for id in Dex.order:
		var pet = PET.new()
		root_3d.add_child(pet)
		pet.setup(id)
		pet.scale *= Dex.species[id].field_scale
		pets[id] = pet
		var plate := _nameplate(Dex.species[id].title)
		pet.add_child(plate)
		plate.position.y = 2.12 if id=="gdbot" else 1.6
		plate.name = "FieldName"
		plate.hide()
	_move_pets()
	_build_nav_marker()
	place_traveler(START)
	Session.field_update.connect(_remote_pose)
	Session.field_exit.connect(_remove_remote)

func _build_nav_marker() -> void:
	_nav_marker = Node3D.new()
	_nav_marker.visible = false
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("ffe1a2")
	mat.emission_enabled = true
	mat.emission = Color("e0b868")
	mat.emission_energy_multiplier = 1.15
	mat.roughness = 0.35
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.34
	torus.outer_radius = 0.43
	torus.rings = 24
	torus.ring_segments = 10
	ring.mesh = torus
	ring.material_override = mat
	_nav_marker.add_child(ring)
	_nav_marker_diamond = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.22, 0.22, 0.22)
	_nav_marker_diamond.mesh = box
	_nav_marker_diamond.material_override = mat
	_nav_marker_diamond.position.y = 0.55
	_nav_marker_diamond.rotation_degrees = Vector3(45, 0, 45)
	_nav_marker.add_child(_nav_marker_diamond)
	root_3d.add_child(_nav_marker)

func _nameplate(value: String) -> Label3D:
	var plate := Label3D.new()
	plate.text = value
	plate.font = field_font
	plate.font_size = 36
	plate.pixel_size = .006
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.modulate = Color("fff2ce")
	plate.outline_modulate = Color("233c31")
	plate.outline_size = 7
	return plate

func apply_look() -> void:
	if last_look != Session.avatar or not explorer.figure:
		last_look = Session.avatar.duplicate()
		explorer.configure(last_look)

func place_traveler(at: Vector2) -> void:
	_gps_follow_active = false
	cancel_auto_movement()
	_recenter_floating_origin(at)
	var local_at := at - floating_origin_xz
	player.position = Vector3(local_at.x,ground_at(at.x,at.y)+.08,local_at.y)
	player.velocity = Vector3.ZERO
	pivot = player.position+Vector3.UP*1.38
	chunk_manager.update_focus(at)
	location_provider.sync_from_player(at,true)
	_camera(1.)

func place_at_global_xz(global_xz: Vector2, immediate_flush: bool = true) -> void:
	_gps_follow_active = false
	cancel_auto_movement()
	_recenter_floating_origin(global_xz)
	if immediate_flush:
		chunk_manager.flush_sync_for_area(global_xz, 0)
	else:
		chunk_manager.update_focus(global_xz)
	var local_xz := global_xz - floating_origin_xz
	player.position = Vector3(local_xz.x, ground_at(global_xz.x, global_xz.y) + 0.12, local_xz.y)
	player.velocity = Vector3.ZERO
	pivot = player.position + Vector3.UP * 1.38
	_camera(1.0)

func ground_at(global_wx: float, global_wz: float) -> float:
	if absf(global_wx) <= 48.0 and absf(global_wz) <= 48.0:
		return VALLEY.ground(global_wx, global_wz)
	return chunk_manager.sample_ground_y(global_wx, global_wz)

func current_global_xz() -> Vector2:
	return Vector2(player.position.x, player.position.z) + floating_origin_xz

func _recenter_floating_origin(target_global_xz: Vector2) -> void:
	var next_origin := floating_origin_xz
	if target_global_xz.length() < 192.0:
		next_origin = Vector2.ZERO
	elif target_global_xz.distance_to(floating_origin_xz) > FLOATING_RECENTER_M:
		var chunk_coord: Vector2i = location_provider.world_to_chunk(target_global_xz)
		next_origin = Vector2(float(chunk_coord.x), float(chunk_coord.y)) * chunk_manager.chunk_size
	if next_origin != floating_origin_xz:
		var delta_shift := next_origin - floating_origin_xz
		floating_origin_xz = next_origin
		player.position.x -= delta_shift.x
		player.position.z -= delta_shift.y
		pivot.x -= delta_shift.x
		pivot.z -= delta_shift.y
		chunk_manager.set_floating_origin(floating_origin_xz)
	_sync_valley_visibility()

func _sync_valley_visibility() -> void:
	var near_valley := floating_origin_xz.length() < 192.0
	if is_instance_valid(valley):
		valley.visible = near_valley
		if valley.solid:
			var mask := 1 if near_valley else 0
			valley.solid.collision_layer = mask
			valley.solid.collision_mask = mask
	for id in pets:
		pets[id].visible = near_valley

func _on_gps_target_changed(target_global_xz: Vector2, _sample: Dictionary) -> void:
	var current_xz := current_global_xz()
	var jump := current_xz.distance_to(target_global_xz)
	if jump >= 45.0:
		place_at_global_xz(target_global_xz, true)
	else:
		_gps_target_local_xz = target_global_xz - floating_origin_xz
		_gps_follow_active = true
		chunk_manager.update_focus(target_global_xz)

func simulate_gps_step(east_meters: float, north_meters: float) -> void:
	location_provider.step_simulated_gps(east_meters, north_meters)

func simulate_gps_return_home() -> void:
	var home_geo: Dictionary = location_provider.world_to_gps(START)
	location_provider.simulate_gps_fix(home_geo.lat, home_geo.lon, 2.0)

func toggle_gps_mode() -> int:
	return location_provider.toggle_mode()

func clear_chunk_cache() -> int:
	return chunk_manager.reset_and_clear_cache()

func get_geo_telemetry() -> Dictionary:
	var summary: Dictionary = chunk_manager.get_summary()
	summary["lat"] = location_provider.current_lat
	summary["lon"] = location_provider.current_lon
	summary["accuracy"] = location_provider.current_accuracy
	summary["mode"] = location_provider.mode
	summary["global_xz"] = current_global_xz()
	summary["floating_origin"] = floating_origin_xz
	return summary

func track(id: String) -> void:
	target = id
	# The atlas places the traveler on the approach to the exact habitat.
	var pos: Vector2 = Dex.species[id].field_location
	var approach: Vector2 = Dex.species[id].approach_offset
	place_traveler(pos+approach)
	yaw = atan2(approach.x,approach.y)
	explorer.rotation.y = yaw+PI
	_camera(1.)
	_sense()

func _camera(weight: float) -> void:
	pivot = pivot.lerp(player.position+Vector3.UP*1.34,weight)
	var orbit := Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	var aim := pivot+Vector3(cos(yaw),0,-sin(yaw))*.59
	var desired := aim+orbit*distance_camera
	var cast := PhysicsRayQueryParameters3D.create(pivot,desired)
	cast.exclude = [player.get_rid()]
	var result := player.get_world_3d().direct_space_state.intersect_ray(cast)
	if not result.is_empty():
		desired = result.position-orbit*.22
	camera.position = desired
	camera.look_at(aim,Vector3.UP)

func _physics_process(delta: float) -> void:
	if not is_visible_in_tree(): return
	clock += delta
	var w_held := Input.is_physical_key_pressed(KEY_W)
	if _w_was_physically_held and not w_held:
		_double_tap_sprint = false
	_w_was_physically_held = w_held
	var steer := Vector2.ZERO
	if not locked:
		steer = Vector2(_pressed(KEY_D,KEY_RIGHT)-_pressed(KEY_A,KEY_LEFT),_pressed(KEY_S,KEY_DOWN)-_pressed(KEY_W,KEY_UP)).normalized()
	var direction := Vector3.ZERO
	if steer.length_squared() > .01:
		_gps_follow_active = false
		cancel_auto_movement()
		direction = Vector3(steer.x,0,steer.y).rotated(Vector3.UP,yaw)
	elif _nav_active and not locked:
		direction = _step_navigation(delta)
	elif _auto_walk_active and not locked:
		direction = Vector3(0.0, 0.0, -1.0).rotated(Vector3.UP, yaw)
	elif _gps_follow_active and not locked:
		var delta_local := _gps_target_local_xz - Vector2(player.position.x, player.position.z)
		var dist_local := delta_local.length()
		if dist_local <= 0.35:
			_gps_follow_active = false
		else:
			direction = Vector3(delta_local.x / dist_local, 0, delta_local.y / dist_local)
	explorer.moving = direction.length_squared()>.01
	var shift_held := Input.is_physical_key_pressed(KEY_SHIFT)
	var manual_sprint := steer.length_squared() > 0.01 and (shift_held or _double_tap_sprint)
	var nav_sprint := _nav_active and (_nav_sprint or shift_held)
	var auto_sprint := _auto_walk_active and shift_held
	var gps_sprint := _gps_follow_active and _gps_target_local_xz.distance_to(Vector2(player.position.x, player.position.z)) > 12.0
	explorer.running = manual_sprint or nav_sprint or auto_sprint or gps_sprint
	var speed := 7.1 if explorer.running else 3.9
	player.velocity.x = direction.x*speed
	player.velocity.z = direction.z*speed
	player.velocity.y = clampf(player.velocity.y-delta*19,-22.,0.)
	player.move_and_slide()
	var global_xz := current_global_xz()
	if player.position.y < -12.0:
		place_at_global_xz(global_xz, true)
		global_xz = current_global_xz()
	if explorer.moving:
		explorer.rotation.y = lerp_angle(explorer.rotation.y,atan2(direction.x,direction.z),1.-exp(-delta*14))
	_recenter_floating_origin(global_xz)
	_update_nav_marker()
	location_provider.sync_from_player(global_xz)
	chunk_manager.update_focus(global_xz)
	_camera(1.-exp(-delta*11))
	_move_pets()
	_sense()
	_network_step(delta)

func _pressed(key: Key,other: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(key) or Input.is_physical_key_pressed(other) else 0.0

func _move_pets() -> void:
	for id in pets:
		var pet = pets[id]
		var home: Vector2 = Dex.species[id].field_location
		var phase:=fmod(clock+float(Dex.species[id].index)*1.63,9.)
		var t:=clampf(phase/6.,0.,1.)*TAU
		var x:=home.x+.59*sin(t)
		var z:=home.y+.40*cos(t)
		pet.locomotion(phase<6.)
		pet.position = Vector3(x,VALLEY.ground(x,z),z)
		pet.rotation.y = lerp_angle(pet.rotation.y,atan2(.59*cos(t),-.40*sin(t)) if phase<6. else .2,.09)

func _sense() -> void:
	if is_instance_valid(valley) and not valley.visible:
		nearest = ""
		focus_id = ""
		distance = INF
		for id in pets:
			pets[id].get_node("FieldName").visible = false
		return
	var best := INF
	nearest = ""
	for id in pets:
		var d := player.position.distance_to(pets[id].position)
		if d < best:
			nearest = id
			best = d
	focus_id = target if pets.has(target) else nearest
	distance = player.position.distance_to(pets[focus_id].position)
	for id in pets:
		pets[id].get_node("FieldName").visible = id==focus_id and distance<16

func investigate() -> void:
	if not locked and not focus_id.is_empty() and distance<=3.25 and Session.status.is_empty() and not Session.lobby.get("busy",false) and not Session.lobby.get("ready",false):
		cancel_auto_movement()
		engage.emit(focus_id)

func navigate_to(goal_global_xz: Vector2, sprint: bool = false) -> bool:
	if locked:
		return false
	_gps_follow_active = false
	_auto_walk_active = false
	var start_xz := current_global_xz()
	var result: Dictionary = navigator.find_path(self, start_xz, goal_global_xz)
	if not bool(result.get("ok", false)) or result.waypoints.is_empty():
		cancel_auto_movement()
		return false
	_nav_active = true
	_nav_waypoints = result.waypoints
	_nav_index = 0
	_nav_goal_xz = result.goal
	_nav_goal_y = float(result.get("goal_y", ground_at(_nav_goal_xz.x, _nav_goal_xz.y)))
	_nav_sprint = sprint
	_nav_stuck_timer = 0.0
	_nav_last_pos = start_xz
	_nav_replan_count = 0
	_update_nav_marker()
	return true

func toggle_auto_walk() -> bool:
	if locked:
		return false
	if _auto_walk_active:
		_auto_walk_active = false
		return false
	_gps_follow_active = false
	_clear_navigation()
	_auto_walk_active = true
	return true

func cancel_auto_movement() -> void:
	_auto_walk_active = false
	_clear_navigation()

func _clear_navigation() -> void:
	_nav_active = false
	_nav_waypoints = PackedVector2Array()
	_nav_index = 0
	_nav_sprint = false
	_nav_stuck_timer = 0.0
	_nav_replan_count = 0
	if is_instance_valid(_nav_marker):
		_nav_marker.visible = false

func is_navigating() -> bool:
	return _nav_active

func is_auto_walking() -> bool:
	return _auto_walk_active

func is_double_tap_sprinting() -> bool:
	return _double_tap_sprint

func get_nav_waypoints() -> PackedVector2Array:
	return _nav_waypoints

func get_nav_index() -> int:
	return _nav_index

func get_nav_goal_xz() -> Vector2:
	return _nav_goal_xz

func get_nav_remaining_distance() -> float:
	if not _nav_active or _nav_index >= _nav_waypoints.size():
		return 0.0
	var cur := current_global_xz()
	var total := cur.distance_to(_nav_waypoints[_nav_index])
	for i in range(_nav_index, _nav_waypoints.size() - 1):
		total += _nav_waypoints[i].distance_to(_nav_waypoints[i + 1])
	return total

func _step_navigation(delta: float) -> Vector3:
	var cur_xz := current_global_xz()
	while _nav_index < _nav_waypoints.size():
		var wp := _nav_waypoints[_nav_index]
		var thresh := 0.35 if _nav_index == _nav_waypoints.size() - 1 else 0.58
		if cur_xz.distance_to(wp) <= thresh:
			_nav_index += 1
			_nav_stuck_timer = 0.0
			_nav_last_pos = cur_xz
		else:
			break
	if _nav_index >= _nav_waypoints.size():
		_clear_navigation()
		return Vector3.ZERO
	if cur_xz.distance_to(_nav_last_pos) >= 0.22:
		_nav_last_pos = cur_xz
		_nav_stuck_timer = 0.0
	else:
		_nav_stuck_timer += delta
		if _nav_stuck_timer >= 0.9:
			_nav_stuck_timer = 0.0
			if _nav_replan_count < 2:
				_nav_replan_count += 1
				var retry: Dictionary = navigator.find_path(self, cur_xz, _nav_goal_xz)
				if bool(retry.get("ok", false)) and not retry.waypoints.is_empty():
					_nav_waypoints = retry.waypoints
					_nav_index = 0
					_nav_goal_xz = retry.goal
					_nav_goal_y = float(retry.get("goal_y", ground_at(_nav_goal_xz.x, _nav_goal_xz.y)))
					_update_nav_marker()
				else:
					_clear_navigation()
					return Vector3.ZERO
			else:
				_clear_navigation()
				return Vector3.ZERO
	var next_wp := _nav_waypoints[_nav_index]
	var delta_wp := next_wp - cur_xz
	var dist_wp := delta_wp.length()
	if dist_wp <= 0.001:
		return Vector3.ZERO
	return Vector3(delta_wp.x / dist_wp, 0.0, delta_wp.y / dist_wp)

func _update_nav_marker() -> void:
	if not is_instance_valid(_nav_marker):
		return
	if not _nav_active:
		_nav_marker.visible = false
		return
	_nav_marker.visible = true
	var local_xz := _nav_goal_xz - floating_origin_xz
	_nav_marker.position = Vector3(local_xz.x, _nav_goal_y + 0.08, local_xz.y)
	if is_instance_valid(_nav_marker_diamond):
		_nav_marker_diamond.position.y = 0.55 + sin(clock * 3.8) * 0.11
		_nav_marker_diamond.rotation.y = clock * 2.1

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_VISIBILITY_CHANGED:
		_double_tap_sprint = false
		_w_was_physically_held = false
		camera_drag = false

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or locked: return
	if event is InputEventKey and event.physical_keycode == KEY_W and not event.echo:
		if event.pressed:
			var now := Time.get_ticks_msec()
			if now - _last_w_press_msec <= DOUBLE_TAP_WINDOW_MSEC:
				_double_tap_sprint = true
				_last_w_press_msec = -10000
			else:
				_last_w_press_msec = now
		else:
			_double_tap_sprint = false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode==KEY_E:
			investigate()
		elif event.physical_keycode==KEY_R:
			toggle_auto_walk()
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and not event.pressed:
		camera_drag = false
	if event is InputEventMouseMotion and camera_drag:
		yaw -= event.relative.x*.007
		pitch = clampf(pitch+event.relative.y*.005,.045,.98)

func _gui_input(event: InputEvent) -> void:
	if locked or not event is InputEventMouseButton: return
	if event.button_index==MOUSE_BUTTON_RIGHT: camera_drag = event.pressed
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
		distance_camera = clampf(distance_camera+(0.55 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -.55),3.4,10.5)

func _network_step(delta: float) -> void:
	net_clock -= delta
	if net_clock<=0.0:
		net_clock=.11
		Session.field_pose(player.position,explorer.rotation.y)
	for id in remotes.keys():
		var item: Dictionary = remotes[id]
		if Time.get_ticks_msec()-int(item.tick)>1700 or not Session.lobby.get("travelers",{}).has(id):
			_remove_remote(id)
			continue
		var node = item.node
		node.moving = node.position.distance_to(item.pos)>.06
		node.running = item.get("speed",0.)>5.2
		node.position = node.position.lerp(item.pos,1.-exp(-delta*14.0))
		node.rotation.y = lerp_angle(node.rotation.y,item.yaw,1.-exp(-delta*15.0))

func _remote_pose(id: int,pos: Vector3,heading: float) -> void:
	if not is_visible_in_tree(): return
	var looks: Dictionary = Session.lobby.get("travelers",{})
	if not looks.has(id): return
	if not remotes.has(id):
		var other = EXPLORER.new()
		root_3d.add_child(other)
		other.position = pos
		var tag := _nameplate("")
		other.add_child(tag)
		tag.position.y = 2.45
		remotes[id] = {"node":other,"tag":tag,"look":{}}
	var item: Dictionary = remotes[id]
	if item.look != looks[id]:
		item.node.configure(looks[id])
		item.tag.text = looks[id].name
		item.look = looks[id].duplicate()
	var now:=Time.get_ticks_msec()
	var speed:=0.
	if item.has("pos"):
		speed=pos.distance_to(item.pos)*1000./maxf(1.,now-int(item.tick))
	item.merge({"tick":now,"pos":pos,"yaw":heading,"speed":speed},true)

func _remove_remote(id: int) -> void:
	if remotes.has(id):
		remotes[id].node.queue_free()
		remotes.erase(id)
