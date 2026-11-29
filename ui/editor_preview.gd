@tool
extends SubViewportContainer
## Render the same valley in both editor views without building it in the game menu.

const VALLEY = preload("res://world/valley.tscn")

func _ready() -> void:
	if not Engine.is_editor_hint():
		hide()
		return
	show()
	var valley := VALLEY.instantiate()
	add_child(valley)
	var preview := SubViewport.new()
	preview.world_3d = get_viewport().world_3d
	preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(preview)
	var camera := Camera3D.new()
	camera.fov = 52
	camera.far = 180
	preview.add_child(camera)
	camera.position = Vector3(8.1, 4.2, 23.7)
	camera.look_at(Vector3(11.7, 5.2, -23.0))
