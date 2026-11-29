extends AnimationTree
## A per-instance graph. Clips live in the model's AnimationPlayer libraries.
var playback: AnimationNodeStateMachinePlayback
var state := ""
var clips := {}

func bind(player: AnimationPlayer, mapping: Dictionary, loops: Array) -> void:
	clips = mapping.duplicate()
	var machine := AnimationNodeStateMachine.new()
	for key: String in clips:
		var sequence := AnimationNodeAnimation.new()
		sequence.animation = clips[key]
		sequence.use_custom_timeline = true
		sequence.timeline_length = player.get_animation(clips[key]).length
		sequence.loop_mode = Animation.LOOP_LINEAR if key in loops else Animation.LOOP_NONE
		machine.add_node(key,sequence)
	for source: String in clips:
		for dest: String in clips:
			if source==dest: continue
			var fade := AnimationNodeStateMachineTransition.new()
			fade.xfade_time = .16 if dest in loops else .09
			machine.add_transition(source,dest,fade)
	tree_root = machine
	anim_player = get_path_to(player)
	root_node = get_path_to(player.get_node(player.root_node))
	active = true
	playback = get("parameters/playback")
	switch("idle")

func switch(next: String, restart := false) -> void:
	if not clips.has(next) or (next==state and not restart): return
	if state.is_empty() or next==state:
		playback.start(next,true)
	else:
		playback.travel(next)
	state = next
