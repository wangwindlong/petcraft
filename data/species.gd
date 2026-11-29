extends Resource

@export var id: String
@export var title: String
@export var latin: String
@export var element: String
@export var habitat: String
@export_multiline var note: String
@export var hp: int
@export var attack: int
@export var speed: int
@export var model: PackedScene
@export var portrait: Texture2D
@export var animation_map: Dictionary
@export var model_scale := 1.0
@export var lift := 0.0
@export var skills: PackedStringArray
@export var surface_materials: Dictionary
@export var index: int
@export var field_location: Vector2
@export var approach_offset := Vector2(0,4.6)
@export var motion_bone: String
@export var field_scale := 0.72
