extends Node3D
## Shared articulated field outfit used by the creator, walking controller and arena.
const LOOK = preload("res://core/appearance.gd")
var figure: Node3D
const UNIFORM = preload("res://assets/traveler/ranger.glb")
const STATES = preload("res://presentation/skeletal_states.gd")
var materials := {}
var moving := false
var running := false
var graph
var skeleton: Skeleton3D
var face_mount: BoneAttachment3D
var head_model: Node3D
var uniform_mesh: MeshInstance3D
func _pivot(parent: Node3D, at: Vector3) -> Node3D:
	var n := Node3D.new()
	parent.add_child(n)
	n.position = at
	return n

func _part(parent: Node3D,mesh: Mesh, at: Vector3, dims: Vector3, color: String) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	if not materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color)
		mat.roughness = .86
		materials[color] = mat
	n.material_override = materials[color]
	parent.add_child(n)
	n.position = at
	n.scale = dims
	return n

func _oval(parent: Node3D, at: Vector3, dims: Vector3, color: String) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radial_segments = 20
	m.rings = 10
	return _part(parent,m,at,dims,color)

func configure(raw: Dictionary) -> void:
	var a := LOOK.normalize(raw)
	if not figure:
		figure = UNIFORM.instantiate()
		add_child(figure)
		skeleton = figure.find_children("*","Skeleton3D",true,false).front()
		uniform_mesh = figure.find_children("*","MeshInstance3D",true,false).front()
		var player = figure.find_children("*","AnimationPlayer",true,false).front()
		graph = STATES.new()
		figure.add_child(graph)
		graph.bind(player,{"idle":"Idle","walk":"Walk","run":"Run"},["idle","walk","run"])
		face_mount = BoneAttachment3D.new()
		skeleton.add_child(face_mount)
		face_mount.bone_name = "Head"
	if head_model: head_model.free()
	head_model = _pivot(face_mount,Vector3.ZERO)
	var rest := skeleton.get_bone_global_rest(skeleton.find_bone("Head"))
	head_model.transform = rest.affine_inverse()*Transform3D(Basis.IDENTITY,Vector3.UP*1.68)
	var breadth := .82+int(a.build)*.09
	figure.scale=Vector3(breadth,.86+int(a.height)*.07,.85+.15*breadth)
	var skin: String = LOOK.COLORS.skin[a.skin]
	var hair: String = LOOK.COLORS.hair_color[a.hair_color]
	var coat: String = LOOK.COLORS.coat[a.coat]
	for slot in uniform_mesh.mesh.get_surface_count():
		var original: Material = uniform_mesh.mesh.surface_get_material(slot)
		if original.resource_name in ["Skin","Coat"]:
			var tint: StandardMaterial3D = original.duplicate()
			tint.albedo_color = Color(skin if original.resource_name=="Skin" else coat)
			uniform_mesh.set_surface_override_material(slot,tint)
	var shape := uniform_mesh.find_blend_shape_by_name("Frame")
	if shape>=0: uniform_mesh.set_blend_shape_value(shape,float(a.gender))
	var head := _pivot(head_model,Vector3.ZERO)
	var face_dims: Vector3 = [Vector3(.54,.53,.48),Vector3(.48,.59,.47),Vector3(.56,.51,.50)][a.face]
	head.scale = face_dims / Vector3(.52,.54,.48)
	_oval(head,Vector3.ZERO,Vector3(.52,.54,.48),skin)
	for sign_x in [-1,1]:
		_oval(head,Vector3(.254*sign_x,-.008,0),Vector3(.10,.132,.085),skin)
		_oval(head,Vector3(.105*sign_x,.005,.217),Vector3(.093,.102,.046),"f4e4cd")
		_oval(head,Vector3(.106*sign_x,.004,.238),Vector3(.061,.080,.028),"403831")
		_oval(head,Vector3(.106*sign_x-.012,.025,.251),Vector3(.018,.022,.009),"fff9da")
		var brow := _oval(head,Vector3(sign_x*.105,.092,.208),Vector3(.106,.028,.039),hair)
		brow.rotation.z = sign_x*.095
	_oval(head,Vector3(0,-.058,.237),Vector3(.074,.067,.075),skin)
	_oval(head,Vector3(0,-.128,.204),Vector3(.083,.016,.029),"a56959")
	_hair(head,int(a.hair),hair)

func _hair(head: Node3D,style: int,col: String) -> void:
	# Shape the hairline as a fitted shell with a short fringe and a lower back.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []
	for j in range(9):
		var ring := PackedVector3Array()
		for i in 32:
			var a := TAU*i/32.0
			var front := cos(a)
			var end := 1.69-front*.62 + .14*sin(3*a+.8)*maxf(front,0)
			var t := lerpf(.018,end,j/8.0)
			ring.append(Vector3(.277*sin(t)*sin(a),.027+.284*cos(t),.251*sin(t)*cos(a)))
		rings.append(ring)
	for j in 8:
		for i in 32:
			var n := (i+1)%32
			for v in [rings[j][i],rings[j+1][n],rings[j+1][i],rings[j][i],rings[j][n],rings[j+1][n]]:
				st.add_vertex(v)
	st.generate_normals()
	var cap := _part(head,st.commit(),Vector3.ZERO,Vector3.ONE,col)
	cap.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	var fringe := _oval(head,Vector3(-.108,.151,.166),Vector3(.32,.116,.124),col)
	fringe.rotation.z = .38
	match style:
		0:
			_oval(head,Vector3(.205,.074,.105),Vector3(.105,.22,.15),col)
		1:
			_oval(head,Vector3(0,.18,-.215),Vector3(.21,.16,.18),"ca9f56")
			var tail := _oval(head,Vector3(0,.025,-.285),Vector3(.22,.46,.23),col)
			tail.rotation.x = .32
		2:
			_oval(head,Vector3(0,-.034,-.17),Vector3(.52,.49,.22),col)
			for sign_x in [-1,1]:
				_oval(head,Vector3(.221*sign_x,-.06,0),Vector3(.114,.39,.21),col)
		3:
			for sign_x in [-1,1]:
				_oval(head,Vector3(.226*sign_x,.198,-.07),Vector3(.22,.23,.22),col)

func _process(_delta: float) -> void:
	if graph:
		graph.switch(("run" if running else "walk") if moving else "idle")
