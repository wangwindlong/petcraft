extends Node3D
signal action_finished(action: String)
signal action_interrupted(action: String)
const STATES = preload("res://presentation/skeletal_states.gd")
var definition
var model: Node3D
var player: AnimationPlayer
var skeleton: Skeleton3D
var graph
var current := ""
var base_state := "idle"
var motion: Tween
var rest_roll := 0.

func setup(pet_id: String) -> void:
	definition = Dex.species[pet_id]
	model = definition.model.instantiate()
	add_child(model)
	rest_roll=model.rotation.z
	model.scale *= definition.model_scale
	model.position.y += definition.lift
	for mesh in model.find_children("*","MeshInstance3D",true,false):
		for slot in definition.surface_materials:
			if slot < mesh.get_surface_override_material_count():
				mesh.set_surface_override_material(slot,definition.surface_materials[slot])
	var players := model.find_children("*","AnimationPlayer",true,false)
	var bones := model.find_children("*","Skeleton3D",true,false)
	player = players.front() if not players.is_empty() else null
	skeleton = bones.front() if not bones.is_empty() else null
	current = "idle"
	if not player: return
	var mapping := {}
	var generated := AnimationLibrary.new()
	for action in ["idle","walk","attack","hurt"]:
		var clip: String = definition.animation_map.get(action,"")
		if clip!="" and player.has_animation(clip):
			mapping[action]=clip
		elif skeleton and skeleton.find_bone(definition.motion_bone)>=0:
			generated.add_animation(action,_gesture(action))
			mapping[action]="field/"+action
	if generated.get_animation_list().size()>0:
		player.add_animation_library("field",generated)
	if mapping.has("idle"):
		graph=STATES.new()
		model.add_child(graph)
		graph.bind(player,mapping,["idle","walk"])
		graph.animation_finished.connect(_clip_finished)

func _gesture(action: String) -> Animation:
	# Preserve the imported idle pose, then animate the species' torso bone in local space.
	var clip := Animation.new()
	var idle: String = definition.animation_map.get("idle","")
	if player.has_animation(idle):
		clip = player.get_animation(idle)
	var duration := 0.42 if action=="hurt" else (0.60 if action=="attack" else 1.05)
	var previous := maxf(.001,clip.length)
	var result := Animation.new()
	result.length=duration
	var bone_path := NodePath(str(player.get_node(player.root_node).get_path_to(skeleton))+":"+definition.motion_bone)
	var pivot := skeleton.get_bone_rest(skeleton.find_bone(definition.motion_bone)).basis.get_rotation_quaternion()
	for t in clip.get_track_count():
		if clip.track_get_path(t)==bone_path and clip.track_get_type(t)==Animation.TYPE_ROTATION_3D:
			if clip.track_get_key_count(t): pivot=clip.track_get_key_value(t,0)
			continue
		var copy := result.add_track(clip.track_get_type(t))
		result.track_set_path(copy,clip.track_get_path(t))
		for k in clip.track_get_key_count(t):
			result.track_insert_key(copy,duration*clip.track_get_key_time(t,k)/previous,clip.track_get_key_value(t,k))
	var track := result.add_track(Animation.TYPE_ROTATION_3D)
	result.track_set_path(track,bone_path)
	var angles: Array = {"hurt":[0,-.46,.16,.0],"attack":[0,.28,-.62,.0],"walk":[0,.16,-.16,.0],"idle":[0,.04,-.04,.0]}[action]
	for i in angles.size():
		result.rotation_track_insert_key(track,duration*i/3.,pivot*Quaternion(Vector3.RIGHT,angles[i]))
	return result

func locomotion(moving: bool) -> void:
	base_state = "walk" if moving and graph and graph.clips.has("walk") else "idle"
	if current in ["idle","walk"] and current!=base_state: play(base_state)

func play(action: String) -> void:
	if action==current and action in ["idle","walk"]: return
	if motion:
		motion.kill()
		motion=null
		model.rotation.z=rest_roll
	if current not in ["","idle","walk"]: action_interrupted.emit(current)
	current=action
	if graph and graph.clips.has(action):
		graph.switch(action,action not in ["idle","walk"])
	elif action not in ["idle","walk"]:
		# Unrigged user-supplied scenes also honor the action completion contract.
		motion=create_tween()
		motion.tween_property(model,"rotation:z",rest_roll+.18,.12)
		motion.tween_property(model,"rotation:z",rest_roll,.16)
		motion.tween_callback(_finish.bind(action))

func _clip_finished(clip: StringName) -> void:
	if current not in ["idle","walk"] and graph.clips.get(current,"")==clip:
		_finish(current)

func _finish(action: String) -> void:
	if action!=current: return
	current=""
	play(base_state)
	action_finished.emit(action)
