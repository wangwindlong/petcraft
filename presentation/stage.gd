extends SubViewportContainer
const CLEARING = preload("res://world/clearing.gd")
const EXPLORER = preload("res://presentation/explorer.gd")
var focus_y := .61
const ACTOR = preload("res://presentation/pet_actor.gd")
const FLOOR = preload("res://assets/arena/tileBrickB_large.glb")
const TRIM = preload("res://assets/arena/tileBrickA_large.glb")
const INLAY = preload("res://assets/arena/floorDecoration_tilesLarge.glb")
const PIER = preload("res://assets/arena/template-corner.glb")
const STEP = preload("res://assets/arena/stairs-wide.glb")
const WALL = preload("res://assets/arena/template-wall-half.glb")
var viewport_3d := SubViewport.new()
var world := Node3D.new()
var camera := Camera3D.new()
var subjects := {}
var fronts := []
var inspected
var yaw := 0.38
var pitch := 0.23
var zoom := 2.55
var dragging := false
var field := false

func _ready() -> void:
	stretch = true
	viewport_3d.transparent_bg = true
	viewport_3d.own_world_3d = true
	viewport_3d.msaa_3d = Viewport.MSAA_2X
	add_child(viewport_3d)
	viewport_3d.add_child(world)
	world.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("a6b6ab")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fcf0dd")
	env.ambient_light_energy = 0.54
	var atmosphere := WorldEnvironment.new()
	atmosphere.environment = env
	world.add_child(atmosphere)
	_light(Vector3(-50,-32,-15),Color("fff5e8"),0.82,true)
	_light(Vector3(-25,148,0),Color("c2ece8"),0.42,false)

func _light(angle: Vector3, color: Color, energy: float, shadows: bool) -> void:
	var lamp := DirectionalLight3D.new()
	world.add_child(lamp)
	lamp.rotation_degrees = angle
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.shadow_enabled = shadows

func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.91
	return mat

func _disc(radius: float, height: float, y: float, color: Color, parent: Node3D) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 80
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _material(color)
	node.position.y = y
	parent.add_child(node)
	return node

func exhibit(id: String) -> void:
	inspected = ACTOR.new()
	world.add_child(inspected)
	inspected.setup(id)
	_disc(1.16,0.07,-0.095,Color("657666"),world)
	_disc(1.16,0.025,-0.05,Color("d7b975"),world)
	_disc(1.14,0.073,-0.003,Color("748175"),world)
	_orbit()

func fitting_room(look: Dictionary) -> void:
	inspected = EXPLORER.new()
	world.add_child(inspected)
	inspected.configure(look)
	_disc(.80,.10,-.06,Color("657666"),world)
	_disc(.80,.023,-.002,Color("d7b975"),world)
	_disc(.77,.02,.008,Color("9faa8e"),world)
	focus_y = 1.07
	pitch = .095
	yaw = .32
	zoom = 2.76
	_orbit()

func _orbit() -> void:
	camera.size = zoom
	var focus := Vector3(0,focus_y,0)
	camera.position = focus + Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))*8.0
	camera.look_at(focus)

func _gui_input(event: InputEvent) -> void:
	if field:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom + (-0.18 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.18),2.1,4.0)
			_orbit()
	if event is InputEventMouseMotion and dragging and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		yaw -= event.relative.x * 0.012
		pitch = clampf(pitch + event.relative.y*0.009,-0.04,1.15)
		_orbit()

func _tile(scene: PackedScene, pos: Vector3, scale_factor: Vector3, tint: Color) -> Node3D:
	var tile: Node3D = scene.instantiate()
	world.add_child(tile)
	tile.position = pos
	tile.scale = scale_factor
	for part in tile.find_children("*","MeshInstance3D",true,false):
		part.material_override = _material(tint)
	return tile

func arena(state: Dictionary) -> void:
	field = true
	fronts = state.front.duplicate()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if state.kind=="wild":
		var glade = CLEARING.new()
		glade.biome = Dex.species[state.teams[1][0].id].element
		world.add_child(glade)
	else:
		_stadium()
	var trainers: Array = state.get("trainers",[])
	for side in trainers.size():
		if trainers[side].is_empty(): continue
		var keeper = EXPLORER.new()
		world.add_child(keeper)
		var sign_side := 1 if side==0 else -1
		keeper.position = Vector3(-3.85*sign_side,.06,2.3*sign_side)
		keeper.rotation.y = 2.25 if side==0 else -.89
		keeper.configure(trainers[side])
	var sign_z := 1 if state.side == 0 else -1
	var focus := Vector3(0,0.25,0)
	camera.size = 10.5
	camera.position = focus + Vector3(sign_z*sin(0.13)*cos(deg_to_rad(50)),sin(deg_to_rad(50)),sign_z*cos(0.13)*cos(deg_to_rad(50)))*15
	camera.look_at(focus)
	for side in 2:
		var sign_side := 1 if side == 0 else -1
		var reserve := 0
		for i in state.teams[side].size():
			var pet: Dictionary = state.teams[side][i]
			if pet.hp <= 0:
				continue
			var active: bool = i == state.front[side]
			var x := 0.0
			var z := 1.37
			if not active:
				x = (-2.45 if reserve == 0 else 2.45)*sign_side
				z = 3.42
				reserve += 1
			var mark := Node3D.new()
			world.add_child(mark)
			mark.position = Vector3(x,0.015,z*sign_side)
			_disc(0.93 if active else 0.74,0.04,0.015,Color("3a715f") if side == state.side else Color("b67655"),mark)
			_disc(0.85 if active else 0.67,0.045,0.042,Color("8b9983"),mark)
			var actor = ACTOR.new()
			mark.add_child(actor)
			actor.position.y = 0.08
			actor.rotation.y = PI if side == 0 else 0.0
			actor.setup(pet.id)
			subjects[Vector2i(side,i)] = actor

func animate_event(event: Dictionary) -> void:
	if event.type in ["swap","enter"]:
		var previous = subjects.get(Vector2i(event.side,fronts[event.side]))
		var next = subjects.get(Vector2i(event.side,event.slot))
		if previous and next:
			var old_pad: Node3D = previous.get_parent()
			var new_pad: Node3D = next.get_parent()
			var destination := old_pad.position
			var movement := create_tween().set_parallel(true)
			movement.tween_property(old_pad,"position",new_pad.position,0.28)
			movement.tween_property(new_pad,"position",destination,0.28)
			if event.type == "enter":
				old_pad.hide()
		fronts[event.side] = event.slot
		return
	if event.type != "strike":
		return
	var attacker = subjects.get(Vector2i(event.side,event.slot))
	var defender = subjects.get(Vector2i(1-event.side,event.target))
	if attacker:
		attacker.play("attack")
	if attacker and defender:
		_projectile(attacker,defender,event)

func _impact(actor: Node3D, damage: int, color: Color) -> void:
	actor.play("hurt")
	var number := Label3D.new()
	number.text = "−%d" % damage
	number.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	number.modulate = color.lightened(0.45)
	number.outline_modulate = Color("24352b")
	number.font_size = 86
	number.pixel_size = 0.009
	number.no_depth_test = true
	world.add_child(number)
	number.position = actor.global_position + Vector3.UP*1.5
	var float_up := create_tween()
	float_up.tween_property(number,"position:y",number.position.y+0.65,0.38)
	float_up.tween_property(number,"modulate:a",0.0,0.18)
	float_up.tween_callback(number.queue_free)

func _projectile(attacker: Node3D, target: Node3D, event: Dictionary) -> void:
	var palette := {"雷":"fbc449","冰":"8bdbec","暗":"ae8bc8","毒":"aec85e","":"dacea4"}
	var color := Color(palette[event.bonus])
	var dart := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	dart.mesh = sphere
	var material := _material(color)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dart.material_override = material
	world.add_child(dart)
	dart.position = attacker.global_position + Vector3.UP*0.85
	var flight := create_tween()
	flight.tween_property(dart,"position",target.global_position+Vector3.UP*0.82,0.22)
	flight.tween_callback(_impact.bind(target,event.damage,color))
	flight.tween_property(dart,"scale",Vector3.ONE*1.8,0.08)
	flight.tween_callback(dart.queue_free)

func _arena_surroundings() -> void:
	# Stepped stands outside the combat lanes, with team pennants along the rim.
	for side in [-1,1]:
		for tier in 3:
			var p := Vector3(side*(6.18+tier*.64),-.50+tier*.29,0)
			_tile(FLOOR,p,Vector3(.16,.37,1.77),Color("778572") if tier%2 else Color("667969"))
		for z in [-3,0,3]:
			var p := Vector3(side*6.22,.85,z)
			var pole := _disc(.053,2.05,0,Color("756651"),world)
			pole.position = p
			var flag := MeshInstance3D.new()
			var fabric := BoxMesh.new()
			fabric.size = Vector3(.54,.80,.045)
			flag.mesh = fabric
			flag.material_override = _material(Color("a65e49") if side==1 else Color("4c887a"))
			flag.position = p+Vector3(.26,.58,0)
			world.add_child(flag)
	var lawn := MeshInstance3D.new()
	var base := PlaneMesh.new()
	base.size = Vector2(43,43)
	lawn.mesh = base
	lawn.position.y = -1.6
	lawn.material_override = _material(Color("687d5f"))
	world.add_child(lawn)

func _stadium() -> void:
	for z in range(-1,2):
		for x in range(-1,2):
			_tile(FLOOR,Vector3(x*3.72,-0.64,z*3.72),Vector3(0.62,0.6,0.62),Color("495950") if (x+z)%2==0 else Color("536456"))
			_tile(INLAY,Vector3(x*3.72,-0.035,z*3.72),Vector3(0.58,0.52,0.58),Color("637362"))
	# A sunken courtyard bordered by low walls and lantern piers.
	for side in [-1,1]:
		for z in range(-2,3):
			var wall := _tile(WALL,Vector3(side*5.42,-0.05,z*1.83),Vector3(.92,.10,.37),Color("42574d"))
			wall.rotation.y = side*PI/2.0
		for z in [-1,1]:
			var location := Vector3(side*5.15,-0.02,z*4.7)
			_tile(TRIM,location,Vector3(.23,.29,.23),Color("485c50"))
			var pier := _tile(PIER,location+Vector3.UP*.25,Vector3(.22,.30,.22),Color("586a5b"))
			_disc(1.65,0.32,4.2,Color("a38a5e"),pier)
		var step := _tile(STEP,Vector3(0,-1.5,side*5.44),Vector3(.44,.19,.32),Color("667666"))
		step.rotation.y = PI if side==1 else 0.0
	_arena_surroundings()
