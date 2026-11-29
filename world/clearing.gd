extends "res://world/valley.gd"
## A compact habitat set around the flat six battle positions.
const MEADOW = preload("res://world/meadow.gdshader")
var biome := "wood"

func _ready() -> void:
	rng.seed = 1553 + biome.hash()
	_mesh_library()
	var ecology := {"metal":["81965a","afa477"],"wood":["526f4e","8e9868"],"water":["78938b","baaf89"],
		"fire":["97775d","b69b76"],"earth":["7e8970","a99f81"]}
	var colors: Array = ecology.get(biome,ecology.wood)
	var terrain := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(32,32)
	terrain.mesh = plane
	terrain.position.y = -.025
	var mat := ShaderMaterial.new()
	mat.shader = MEADOW
	mat.set_shader_parameter("soil",Color(colors[0]))
	mat.set_shader_parameter("clearing",Color(colors[1]))
	terrain.material_override = mat
	add_child(terrain)
	for side in [-1,1]:
		for i in 14:
			var x: float = rng.randf_range(5.1,9.4)*side
			var z := rng.randf_range(-8.5,8.5)
			var p := Vector3(x,0,z)
			var h := rng.randf_range(.6,2.2)
			if biome in ["metal","wood"] and i%3==0:
				_stamp("post",p+Vector3.UP*h*.63,Vector3(.27,h*1.27,.27),"64543c")
				for j in 3:
					var canopy := p+Vector3(cos(j*2.4)*.51,h*1.45+sin(j)*.32,sin(j*2.4)*.5)
					_stamp("rock",canopy,Vector3(2.2,1.84,1.95),"ba9852" if biome=="metal" else "648354",Vector3(0,j,0))
			else:
				_stamp("rock",p+Vector3.UP*h*.18,Vector3(h*1.45,h,h*.97),"9c826e" if biome=="fire" else "819281",Vector3(.18,z,.1))
			if biome=="fire":
				_stamp("rock",p+Vector3(.62,h*.5,.23),Vector3(.53,h*1.65,.57),"be8059",Vector3(.15,0,.24))
		for i in 65:
			var x: float = rng.randf_range(3.9,8.2)*side
			var p := Vector3(x,0,rng.randf_range(-7,7))
			_stamp("cone",p+Vector3.UP*.14,Vector3(.09,.33,.11),"708253",Vector3(.09,x,.18))
			if i%3==0:
				_stamp("rock",p+Vector3.UP*.31,Vector3(.124,.085,.125),"dcb35e" if biome=="metal" else "cec7a5")
	if biome=="earth":
		_ruin(-4.7,-5.2,2.5,.54)
		for i in 4:
			_kit(PIER,Vector3(5.7,0,-4.8+i*2.9),Vector3(.18,.33,.18),"98a18c")
	if biome=="water":
		var bank := MeshInstance3D.new()
		var stream := PlaneMesh.new()
		stream.size = Vector2(3.3,34)
		bank.mesh=stream
		bank.position=Vector3(7.1,-.015,0)
		bank.rotation.y=.12
		var water_mat:=ShaderMaterial.new()
		water_mat.shader=WATER
		water_mat.set_shader_parameter("brush",BRUSH)
		bank.material_override=water_mat
		add_child(bank)
	_flush()

func _process(_delta: float) -> void:
	pass
