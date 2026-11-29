extends Node
const BATTLE = preload("res://core/encounter.gd")
const ACTOR = preload("res://presentation/pet_actor.gd")
var failed := false
var shared_pose := false

func check(condition: bool, reason: String) -> void:
	if not condition:
		failed = true
		push_error(reason)

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--rules" in args:
		await _field_flow()
		await _geo_streaming()
		await _rules()
	elif "--restore" in args:
		check(Session.avatar.name=="石溪" and Session.avatar.hair==3 and Session.avatar.height==4,"restart restores customized avatar")
	elif "--listen" in args or "--guest" in args:
		await _listen(args)
	else:
		await _network(args)
	if not failed:
		print("PROBE PASS")
	get_tree().quit(1 if failed else 0)

func _field_flow() -> void:
	var app = preload("res://main.tscn").instantiate()
	add_child(app)
	check(app.tab=="creator","first-time trainer enters creator")
	var draft := {"name":"石溪","gender":1,"face":2,"height":4,"build":0,"hair":3,"coat":2}
	app.creator.draft.merge(draft,true)
	app.creator._save()
	check(app.tab=="wild" and Session.avatar.name=="石溪","new avatar enters field")
	await _field_geometry(app.field)
	await _navigation_and_sprint(app)
	var saved = JSON.parse_string(FileAccess.get_file_as_string(Session.avatar_file))
	check(Session.LOOK.normalize(saved)==Session.avatar,"cosmetic choices persisted")
	for target in ["gdbot","beetle"]:
		app._tab("atlas")
		app._select(target)
		var travel: Button
		for b in app.surface.find_children("*","Button",true,false):
			if b.text=="前往野外缔契":
				travel=b
				break
		check(travel!=null,"uncaught species has travel action")
		if not travel: return
		travel.pressed.emit()
		check(app.field.target==target,"atlas passes exact target to world")
		var other := "beetle" if target=="gdbot" else "gdbot"
		app.field.place_traveler(Dex.species[other].field_location)
		app.field._sense()
		app.field.investigate()
		check(Session.battle.is_empty(),"tracking cannot silently substitute the nearby species")
		app.field.place_traveler(Dex.species[target].field_location)
		app.field._sense()
		app.field.investigate()
		check(not Session.battle.is_empty() and Session.battle.teams[1][0].id==target,"server honors selected species")
		Session.command("flee")
		await get_tree().create_timer(.57).timeout
		Session.command("done")
		check(app.field.visible and app.tab=="wild","battle returns to same field")
	Session.command("wild","unknown")
	check(Session.battle.is_empty(),"invalid target is rejected")
	app.queue_free()
	await get_tree().process_frame

func _geo_streaming() -> void:
	const LOCATION = preload("res://world/location_provider.gd")
	const CACHE = preload("res://world/chunk_cache.gd")
	const GENERATOR = preload("res://world/chunk_generator.gd")

	# 1. LocationProvider projection & PC/Mobile modes
	var lp := LOCATION.new()
	add_child(lp)
	lp.configure(31.2304, 121.4737, 48.0)
	var p_test := Vector2(120.0, -96.0)
	var geo: Dictionary = lp.world_to_gps(p_test)
	var roundtrip: Vector2 = lp.gps_to_world(geo.lat, geo.lon)
	check(roundtrip.distance_to(p_test) < 0.05, "GPS ENU projection roundtrip accurate")
	check(geo.lat > 31.2304 and geo.lon > 121.4737, "north (-Z) raises lat and east (+X) raises lon")

	var chunk_events := []
	lp.chunk_changed.connect(func(n, _o): chunk_events.append(n))
	lp.sync_from_player(Vector2(52.0, 10.0), true)
	check(lp.current_chunk == Vector2i(1, 0) and Vector2i(1, 0) in chunk_events, "walking across 48m border updates GPS chunk")

	lp.set_mode(LOCATION.Mode.MOBILE_GPS)
	check(not lp.ingest_native_gps(geo.lat, geo.lon, 95.0, 1000), "mobile GPS rejects low-accuracy fix")
	check(lp.ingest_native_gps(31.2304, 121.4737, 5.0, 1000, true), "mobile GPS accepts valid fix")
	check(not lp.ingest_native_gps(31.3000, 121.6000, 5.0, 1500), "mobile GPS rejects impossible velocity spike")
	var step_geo: Dictionary = lp.world_to_gps(Vector2(6.0, 0.0))
	check(lp.ingest_native_gps(step_geo.lat, step_geo.lon, 6.0, 2500), "mobile GPS accepts plausible walk fix")
	check(lp.current_world_xz.x > 0.5 and lp.current_world_xz.x < 6.0, "EMA smoothing dampens mobile GPS step")
	lp.queue_free()

	# 2. ChunkCache binary format + negative coord + checksum validation
	var cache := CACHE.new("user://test_chunks_probe/")
	cache.clear_cache()
	var gen := GENERATOR.new(54803)
	var raw_chunk: Dictionary = gen.generate_chunk(-3, -2, 48.0, 24)
	check(cache.save_chunk(raw_chunk), "binary chunk save succeeds")
	check(cache.has_chunk(-3, -2), "binary chunk file exists on disk")
	var loaded: Dictionary = cache.load_chunk(-3, -2, 54803)
	check(not loaded.is_empty() and loaded.cx == -3 and loaded.cz == -2, "negative chunk coordinates load cleanly")
	check(loaded.heights.size() == raw_chunk.heights.size() and loaded.props.size() == raw_chunk.props.size(), "binary chunk heights and props match")
	check(is_equal_approx(loaded.heights[0], raw_chunk.heights[0]), "binary height value preserved")
	# Corrupt one byte and verify checksum rejection
	var path: String = cache.chunk_path(-3, -2)
	var bytes := FileAccess.get_file_as_bytes(path)
	bytes[bytes.size() - 6] = bytes[bytes.size() - 6] ^ 0xFF
	var cf := FileAccess.open(path, FileAccess.WRITE)
	cf.store_buffer(bytes)
	cf.close()
	check(cache.load_chunk(-3, -2, 54803).is_empty(), "checksum catches corrupted binary chunk")
	cache.clear_cache()

	# 3. Full Field integration: walking triggers simulated GPS + ChunkManager streaming & cache hit on return
	var app = preload("res://main.tscn").instantiate()
	add_child(app)
	app._tab("wild")
	await get_tree().physics_frame
	var field = app.field
	field.clear_chunk_cache()
	var start_lat: float = field.location_provider.current_lat
	# Walk south beyond Windrest Valley (z = 60 -> chunk (0, 1))
	field.place_at_global_xz(Vector2(4.0, 60.0), true)
	field.location_provider.sync_from_player(Vector2(4.0, 60.0), true)
	await get_tree().process_frame
	check(field.location_provider.current_lat < start_lat, "moving south lowers simulated latitude")
	check(field.chunk_manager.is_chunk_active(Vector2i(0, 1)), "outer chunk (0,1) streamed around traveler")
	var first_meta: Dictionary = field.chunk_manager.get_chunk_meta(Vector2i(0, 1))
	check(not first_meta.get("from_cache", true), "first visit generates and caches chunk")
	check(field.chunk_manager.cache.has_chunk(0, 1), "chunk (0,1) persisted to binary cache")

	# Move far away via simulated GPS to trigger Floating Origin + unload of (0,1)
	var far_geo: Dictionary = field.location_provider.world_to_gps(Vector2(1800.0, 1800.0))
	field.location_provider.simulate_gps_fix(far_geo.lat, far_geo.lon, 3.0)
	await get_tree().process_frame
	check(field.floating_origin_xz.length() > 700.0, "far GPS jump activates floating origin")
	check(not field.valley.visible, "core valley hides when far away")
	check(not field.chunk_manager.is_chunk_active(Vector2i(0, 1)), "distant chunk (0,1) unloaded past hysteresis radius")
	check(Vector2(field.player.position.x, field.player.position.z).length() < 96.0, "player stays near local render origin")

	# Return to (4, 60) and confirm chunk (0,1) reloads directly from binary cache
	field.place_at_global_xz(Vector2(4.0, 60.0), true)
	await get_tree().process_frame
	var second_meta: Dictionary = field.chunk_manager.get_chunk_meta(Vector2i(0, 1))
	check(second_meta.get("from_cache", false), "returning loads chunk (0,1) from local binary cache")
	check(field.chunk_manager.cache.hits >= 1, "cache hit counter incremented")
	field.clear_chunk_cache()
	app.queue_free()
	await get_tree().process_frame

func _field_geometry(field) -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	# The shortest selectable frame puts the crown of the head at about 1.68 m.
	for id in field.pets:
		var actor = field.pets[id]
		var highest := -INF
		for part: MeshInstance3D in actor.model.find_children("*","MeshInstance3D",true,false):
			var bounds: AABB = part.global_transform * part.get_aabb()
			highest = maxf(highest,bounds.end.y-actor.global_position.y)
		check(highest>0 and highest<1.68,"overworld pet fits below the shortest trainer: "+id)
	var body: CharacterBody3D = field.player
	var info:=KinematicCollision3D.new()
	var hit:=body.test_move(Transform3D(Basis.IDENTITY,Vector3(4,3,-4)),Vector3(-9,0,0),info)
	check(hit and info.get_collider().name=="CanyonRock","mountain stops the trainer capsule")
	var foot:=Vector3(-11,field.VALLEY.ground(-11,4.5)+.18,4.5)
	check(not body.test_move(Transform3D(Basis.IDENTITY,foot+Vector3(0,0,1.3)),Vector3(0,0,-2.6)),"stone arch opening stays walkable")
	check(body.test_move(Transform3D(Basis.IDENTITY,foot+Vector3(2.65,0,1.5)),Vector3(0,0,-3)),"arch pier blocks the trainer capsule")
	var tower:=Vector3(1,field.VALLEY.ground(1,-25),-25)
	for ray in [[tower+Vector3(0,2,4),tower+Vector3(0,2,0),1.5],
			[tower+Vector3(0,11,0),tower+Vector3(0,6,0),8.2]]:
		var result:=body.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(ray[0],ray[1]))
		check(not result.is_empty(),"windmill has wall and roof collision")
		if not result.is_empty():
			check(result.position.distance_to(tower)>ray[2],"collision matches windmill surface")
	var rig = field.explorer
	var graph: AnimationTree = rig.graph
	graph.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var leg: int=rig.skeleton.find_bone("ThighL")
	check(leg>=0,"trainer has skinned leg bones")
	for state in ["walk","run","idle"]:
		rig.moving=state!="idle"
		rig.running=state=="run"
		rig._process(.01)
		graph.advance(.01)
		check(graph.playback.get_current_node()==StringName(state),"avatar plays "+state)
		graph.advance(.19)
		if state!="idle":
			var first: Quaternion=rig.skeleton.get_bone_pose_rotation(leg)
			var excursion:=0.
			for sample in 12:
				graph.advance(.027)
				excursion=maxf(excursion,first.angle_to(rig.skeleton.get_bone_pose_rotation(leg)))
			check(excursion>.05,"leg moves during "+state)
	graph.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE

func _navigation_and_sprint(app) -> void:
	var field = app.field
	field.place_traveler(Vector2(6.0, 18.4))
	await get_tree().physics_frame

	# 1. Double-tap W sprint detection
	var w_down := InputEventKey.new()
	w_down.physical_keycode = KEY_W
	w_down.pressed = true
	var w_up := InputEventKey.new()
	w_up.physical_keycode = KEY_W
	w_up.pressed = false
	field._input(w_down)
	check(not field.is_double_tap_sprinting(), "single W press walks without sprinting")
	field._input(w_up)
	await get_tree().create_timer(0.06).timeout
	field._input(w_down)
	check(field.is_double_tap_sprinting(), "double-tap W activates sprint")
	field._input(w_up)
	check(not field.is_double_tap_sprinting(), "releasing W ends double-tap sprint")

	# 2. Auto-walk toggle via R key
	var r_down := InputEventKey.new()
	r_down.physical_keycode = KEY_R
	r_down.pressed = true
	var before_auto: Vector2 = field.current_global_xz()
	field._input(r_down)
	check(field.is_auto_walking(), "R toggles auto-walk on")
	for _i in 12:
		await get_tree().physics_frame
	check(field.current_global_xz().distance_to(before_auto) > 0.2, "auto-walk moves traveler forward")
	field._input(r_down)
	check(not field.is_auto_walking(), "second R toggles auto-walk off")

	# 3. Pathfinding routes across river bridge and around landmarks
	field.place_traveler(Vector2(4.5, 20.0))
	await get_tree().physics_frame
	var bridge_path: Dictionary = field.navigator.find_path(field, Vector2(4.5, 20.0), Vector2(21.0, 28.0))
	check(bridge_path.ok and not bridge_path.waypoints.is_empty(), "pathfinder finds route across river")
	var bridge_center := Vector2(field.VALLEY.river(29.0), 29.0)
	var crossed_via_bridge := false
	var prev_pt := Vector2(4.5, 20.0)
	for wp: Vector2 in bridge_path.waypoints:
		var closest := Geometry2D.get_closest_point_to_segment(bridge_center, prev_pt, wp)
		if closest.distance_to(bridge_center) < 1.8:
			crossed_via_bridge = true
			break
		prev_pt = wp
	check(crossed_via_bridge, "river crossing routes over the southern bridge")

	# Route around fence at x=6.5, z=4..12 (from west of fence to mooring deck east of fence)
	field.place_traveler(Vector2(4.0, 8.0))
	await get_tree().physics_frame
	var fence_path: Dictionary = field.navigator.find_path(field, Vector2(4.0, 8.0), Vector2(7.5, 14.0))
	check(fence_path.ok and not fence_path.waypoints.is_empty(), "pathfinder routes around fence to mooring deck")
	var crossed_fence := false
	prev_pt = Vector2(4.0, 8.0)
	for wp: Vector2 in fence_path.waypoints:
		if Geometry2D.segment_intersects_segment(prev_pt, wp, Vector2(6.5, 4.0), Vector2(6.5, 12.0)) != null:
			crossed_fence = true
			break
		prev_pt = wp
	check(not crossed_fence, "fence path does not clip through wooden fence")

	# Route from Windrest start to gobot across the river and beetle in the northwest valley
	field.place_traveler(Vector2(6.0, 18.4))
	await get_tree().physics_frame
	for sp_id in ["gobot", "bat", "beetle"]:
		var sp_goal: Vector2 = Dex.species[sp_id].field_location + Dex.species[sp_id].approach_offset
		var sp_path: Dictionary = field.navigator.find_path(field, Vector2(6.0, 18.4), sp_goal)
		check(sp_path.ok and sp_path.goal.distance_to(sp_goal) < 2.5, "pathfinder reaches species habitat: " + sp_id)

	field.place_traveler(Vector2(-11.0, 7.2))
	await get_tree().physics_frame
	var arch_path: Dictionary = field.navigator.find_path(field, Vector2(-11.0, 7.2), Vector2(-11.0, 1.8))
	check(arch_path.ok and not arch_path.waypoints.is_empty(), "pathfinder routes through stone arch opening")

	# 4. Clicking map navigates and moves traveler
	field.place_traveler(Vector2(4.0, 18.0))
	await get_tree().physics_frame
	const MAP_SCRIPT = preload("res://ui/field_map.gd")
	var map_node = null
	for child in app.surface.get_children():
		if child.get_script() == MAP_SCRIPT:
			map_node = child
			break
	check(map_node != null, "minimap control is mounted in wild UI")
	if map_node != null:
		var dest := Vector2(4.0, 26.0)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = map_node.project(dest, map_node.get_center_world())
		map_node._gui_input(click)
		check(field.is_navigating(), "clicking minimap starts navigation")
		check(field.get_nav_goal_xz().distance_to(dest) < 1.5, "minimap click unprojects to expected world target")
		var d_start: float = field.current_global_xz().distance_to(dest)
		for _i in 24:
			await get_tree().physics_frame
		check(field.current_global_xz().distance_to(dest) < d_start - 0.5, "traveler walks toward clicked map point")
		check(not field.explorer.running, "single map click walks without sprinting")

		var dbl_click := InputEventMouseButton.new()
		dbl_click.button_index = MOUSE_BUTTON_LEFT
		dbl_click.pressed = true
		dbl_click.double_click = true
		dbl_click.position = map_node.project(Vector2(6.0, 28.0), map_node.get_center_world())
		map_node._gui_input(dbl_click)
		await get_tree().physics_frame
		check(field.is_navigating() and field.explorer.running, "double-click on map sprints toward target")
	field.cancel_auto_movement()

func _rules() -> void:
	var starter := {"team":["bee","gobot"],"pets":{"bee":1,"gobot":1}}
	var game = BATTLE.new("duel",[starter,starter])
	check(not game.submit(0,0,"skill","strike"),"stale turn")
	check(not game.submit(0,1,"skill","shade"),"foreign skill")
	check(not game.submit(0,1,"capture",""),"duel capture")
	check(game.submit(0,1,"swap","1"),"valid switch")
	check(not game.submit(0,1,"skill","storm"),"duplicate order")
	game.teams[0][1].hp = 45
	game.submit(1,1,"skill","strike")
	game.resolve()
	check(game.front[0]==1 and game.active(0).hp==45+17-22,"switch priority and elemental healing")
	check(game.events.size()==2 and game.turn==2,"turn advanced once")
	for element in Dex.ELEMENTS:
		var weak: String = Dex.OVERCOMES[element]
		check(Dex.multiplier(element,weak)==1.5 and Dex.multiplier(weak,element)==0.75,"element cycle")
	for id in Dex.order:
		var player := {"team":[id],"pets":{id:1}}
		game = BATTLE.new("duel",[player,player])
		var skill: String = Dex.species[id].skills[1]
		game.submit(0,1,"skill",skill)
		game.submit(1,1,"skill",skill)
		game.resolve()
		var pet: Dictionary = game.active(0)
		check(pet.hp==pet.max_hp-pet.attack-Dex.skills[skill].power-Dex.skills[skill].extra,"bonus damage "+id)
		check(not game.submit(0,2,"skill",skill),"energy validation")
		var actor = ACTOR.new()
		add_child(actor)
		actor.setup(id)
		check(actor.skeleton != null and actor.graph.active and actor.graph.state=="idle","model idle "+id)
		actor.locomotion(true)
		check(actor.graph.state=="walk","blended pet movement "+id)
		var interruptions: Array=[]
		actor.action_interrupted.connect(func(action): interruptions.append(action))
		actor.play("hurt")
		actor.play("attack")
		check(interruptions==["hurt"],"action interruption "+id)
		actor.locomotion(false)
		await actor.action_finished
		check(actor.current=="idle","finish dispatch "+id)
		actor.queue_free()
	game = BATTLE.new("duel",[starter,starter])
	game.teams[0][0].speed = 99
	game.teams[1][0].hp = 1
	game.submit(0,1,"skill","strike")
	game.submit(1,1,"skill","storm")
	game.resolve()
	check(game.front[1]==1 and game.active(0).hp==game.active(0).max_hp,"KO cancels old order")
	var food: int = Session.profile.food
	Session.command("wild")
	var wild = Session.expeditions[1]
	wild.active(1).hp = 1
	var caught: String = wild.active(1).id
	Session.command("capture")
	check(Session.battle.winner==0 and Session.profile.pets.has(caught),"guaranteed low-health capture")
	Session.command("flee")
	check(Session.profile.food==food+3,"single reward")
	Session.command("done")
	Session.command("add",caught)
	check(Session.profile.team.size()==3 and caught not in Session.profile.team,"three-slot limit")
	Session.command("remove","gobot")
	Session.command("add",caught)
	Session.command("lead",caught)
	Session.command("train",caught)
	var saved := Session.profile.duplicate(true)
	Session.leave()
	check(Session.profile==saved and Session.profile.team[0]==caught,"roster and training persist")

func until(predicate: Callable, reason: String) -> bool:
	var expires := Time.get_ticks_msec()+10000
	while not predicate.call():
		if Time.get_ticks_msec()>expires:
			check(false,reason)
			return false
		await get_tree().create_timer(0.025).timeout
	return true

func _network(args: PackedStringArray) -> void:
	var port := args[-1].to_int()
	var first := "--first" in args
	var own_name := "雪原" if first else "岩岸"
	check(Session.dress({"name":own_name,"hair":2 if first else 3}),"save personal look")
	check(Session.join("127.0.0.1",port)==OK,"join starts")
	if not await until(func(): return not Session.lobby.is_empty(),"server profile"): return
	if not await until(func(): return Session.lobby.get("count",0)==2,"two travelers"): return
	var pose := Vector3(2,0,3) if first else Vector3(-3,0,-2)
	Session.field_update.connect(func(_id,pos,_yaw):
		if pos!=pose: shared_pose=true)
	for step in 15:
		Session.field_pose(pose,.5)
		await get_tree().create_timer(.04).timeout
	check(shared_pose,"peer walk pose relayed through dedicated server")
	if first:
		Session.command("train","bee")
		if not await until(func(): return Session.profile.pets.bee==2,"authority training"): return
		Session.command("wild","beetle")
		if not await until(func(): return not Session.battle.is_empty(),"remote expedition"): return
		check(Session.battle.teams[1][0].id=="beetle","remote exact target")
		var attempts := 0
		while Session.battle.winner < 0:
			var turn: int = Session.battle.turn
			var foe: Dictionary = Session.battle.teams[1][0]
			var ally: Dictionary = Session.battle.teams[0][Session.battle.front[0]]
			var rate := Dex.multiplier(Dex.species[ally.id].element,Dex.species[foe.id].element)
			var hit := roundi((ally.attack+Dex.skills.strike.power)*rate)
			if foe.hp > hit and foe.hp > foe.max_hp*0.25:
				Session.command("skill","strike")
			else:
				Session.command("capture")
			if not await until(func(): return Session.battle.winner>=0 or Session.battle.turn!=turn,"wild resolution"): return
			attempts += 1
			if attempts > 25:
				check(false,"wild outcome")
				return
		check(Session.battle.caught=="beetle" and Session.profile.pets.has("beetle") and Session.profile.pets.size()==4,"remote catch recorded")
		Session.command("done")
		if not await until(func(): return Session.battle.is_empty(),"return from wild"): return
	Session.command("ready")
	if not await until(func(): return Session.battle.get("kind","")=="duel","two ready clients"): return
	var state := Session.battle
	check(state.trainers[state.side].name==own_name and state.trainers[1-state.side].name!=own_name,"both duel trainers retain their identities")
	var captured_rounds := {}
	while Session.battle.winner < 0:
		state = Session.battle
		captured_rounds[state.turn] = JSON.stringify(state.teams).sha256_text()
		var side: int = state.side
		var active: Dictionary = state.teams[side][state.front[side]]
		var skill: String = Dex.species[active.id].skills[1] if active.energy>=2 else "strike"
		if state.turn==1 and not first:
			Session.command("swap","2")
		else:
			Session.command("skill",skill)
		if not await until(func(): return Session.battle.turn!=state.turn or Session.battle.winner>=0,"duel resolution"): return
	print("ROUND DIGEST ",JSON.stringify(captured_rounds))
	print("FINAL DIGEST ",JSON.stringify(Session.battle.teams).sha256_text()," winner ",Session.battle.winner)
	var saved := Session.profile.duplicate(true)
	Session.command("done")
	if not await until(func(): return Session.battle.is_empty(),"finish and dismiss"): return
	Session.leave()
	await get_tree().create_timer(0.25).timeout
	Session.join("127.0.0.1",port)
	if not await until(func(): return not Session.lobby.is_empty(),"reconnect"): return
	check(saved==Session.profile,"server restores the same trainer")
	Session.leave()

func _listen(args: PackedStringArray) -> void:
	var host := "--listen" in args
	var port := args[-1].to_int()
	if host:
		check(Session.host(port)==OK,"listen server")
	else:
		check(Session.join("127.0.0.1",port)==OK,"join host")
	if not await until(func(): return Session.lobby.get("count",0)==2,"listen room full"): return
	Session.command("ready")
	if not await until(func(): return Session.battle.get("kind","")=="duel","listen duel"): return
	if host:
		Session.command("skill","storm")
		check(Session.battle.locked,"host order locked")
		Session.countdown = 0.05
	if not await until(func(): return Session.battle.turn==2,"timeout default action"): return
	if host:
		if not await until(func(): return Session.battle.winner>=0,"disconnect result"): return
		check(Session.battle.winner==Session.battle.side and Session.profile.food==8,"disconnect reward")
		Session.command("done")
		check(not Session.lobby.busy and Session.lobby.count==1,"room reusable")
	Session.leave()
