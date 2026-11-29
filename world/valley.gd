@tool
extends Node3D
## One continuous height field, with instanced vegetation and authored landmarks.
const PIER = preload("res://assets/arena/template-corner.glb")
const MASONRY = preload("res://assets/arena/tileBrickB_large.glb")
const LEAF = preload("res://world/leaves.gdshader")
const LEAF_TEXTURE = preload("res://assets/field/oaktoonbranchesgreen.png")
const WATER = preload("res://world/water.gdshader")
const CANYON = preload("res://world/canyon.gd")
const BRUSH = preload("res://assets/canyon/brush_noise.png")
const BANK = preload("res://world/riverbank.gdshader")
const LIMIT := 34.0
const CATALOG = preload("res://core/catalog.gd")
var rng := RandomNumberGenerator.new()
var batches := {}
var meshes := {}
var solid: StaticBody3D
var windmill: Node3D
var habitats: Array

static func river(z: float) -> float:
	return 11.2 + sin(z*.083)*2.3

static func river_radius(z: float) -> float:
	return 3.10 + 3.1*exp(-pow(z/18.,2.0)) + 1.25*exp(-pow((z+26.)/8.,2.0))

static func ground(x: float,z: float) -> float:
	var valley := .32*sin(x*.13)+.35*cos(z*.17)+.19*sin((x+z)*.25)
	var ridge := 2.7*exp(-Vector2(x+19,z+19).length_squared()/160.0) + 2.5*exp(-Vector2(x-25,z+23).length_squared()/115.0)
	var shore := absf(x-river(z))
	var radius := river_radius(z)
	return lerpf(-2.05,valley+ridge+.30,smoothstep(radius-1.45,radius+2.25,shore))

static func path_distance(x: float,z: float) -> float:
	var north := absf(x-(2.5*sin(z*.14)-.10*z))
	var crossroad := minf(absf(z-10-.105*x),absf(z+12-.14*x))
	return minf(north,crossroad)

func _on_habitat_trail(pos: Vector2,margin: float) -> bool:
	for species in habitats:
		var home: Vector2 = species.field_location
		var direction: Vector2 = species.approach_offset.normalized()
		var closest:=Geometry2D.get_closest_point_to_segment(pos,home-direction,home+direction*12.)
		if pos.distance_to(closest)<margin: return true
	return false

func _ready() -> void:
	habitats = CATALOG.load_species().values() if Engine.is_editor_hint() else Dex.species.values()
	solid = StaticBody3D.new()
	windmill = Node3D.new()
	rng.seed = 54803
	add_child(solid)
	_mesh_library()
	_ground_mesh()
	_water()
	var canyon := CANYON.new()
	add_child(canyon)
	canyon.build(self)
	_landmarks()
	_plant()
	_flush()

func _mesh_library() -> void:
	meshes.block = BoxMesh.new()
	meshes.leaf = QuadMesh.new()
	var cloud := SphereMesh.new()
	cloud.radial_segments=14
	cloud.rings=6
	meshes.cloud=cloud
	var cyl := CylinderMesh.new()
	cyl.radial_segments = 10
	cyl.height = 1
	meshes.post = cyl
	var cone := CylinderMesh.new()
	cone.radial_segments = 8
	cone.top_radius = 0
	cone.bottom_radius = .5
	cone.height = 1
	meshes.cone = cone
	meshes.rock = _faceted()
	var blade := PrismMesh.new()
	blade.size = Vector3.ONE
	meshes.wedge = blade

func _faceted() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var layers := []
	for j in 5:
		var ring := PackedVector3Array()
		for i in 9:
			var a := TAU*(i+(j%2)*.38)/9.
			var radius: float = [.10,.43,.52,.39,.09][j] * rng.randf_range(.88,1.12)
			ring.append(Vector3(cos(a)*radius,(j-2)*.233+rng.randf_range(-.043,.043),sin(a)*radius))
		layers.append(ring)
	for j in 4:
		for i in 9:
			var k := (i+1)%9
			for v in [layers[j][i],layers[j][k],layers[j+1][k],layers[j][i],layers[j+1][k],layers[j+1][i]]:
				st.add_vertex(v)
	for j in [0,4]:
		for i in 9:
			var k := (i+1)%9
			st.add_vertex(Vector3(0,(j-2)*.24,0))
			st.add_vertex(layers[j][i if j==4 else k])
			st.add_vertex(layers[j][k if j==4 else i])
	st.generate_normals()
	return st.commit()

func _stamp(shape: String,p: Vector3,dimensions: Vector3,color: String,rot := Vector3.ZERO,collidable := false) -> void:
	var key := shape+"|"+color
	if shape in ["CrownSpray","MountainPine","BrakeFern","MeadowTuft","Foxgloves","Reeds","leaf"]:
		key+="|%d,%d"%[floori(p.x/16.),floori(p.z/16.)]
	if not batches.has(key): batches[key] = []
	var t:=Transform3D(Basis.from_euler(rot).scaled_local(dimensions),p)
	batches[key].append(t)
	if collidable: _mesh_collision(meshes[shape],t)

func _flush() -> void:
	var materials := {}
	for key: String in batches:
		var name_color := key.split("|")
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[name_color[0]]
		mm.instance_count = batches[key].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i,batches[key][i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		if name_color[0]=="leaf":
			if not materials.has(name_color[1]):
				var foliage := ShaderMaterial.new()
				foliage.shader = LEAF
				foliage.set_shader_parameter("leaf",LEAF_TEXTURE)
				foliage.set_shader_parameter("tint",Color(name_color[1]))
				materials[name_color[1]]=foliage
			node.material_override=materials[name_color[1]]
		elif name_color[0] in ["MeadowTuft","Foxgloves","Reeds"]:
			node.visibility_range_end=34.
			node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif name_color[0] not in ["CrownSpray","MountainPine","BrakeFern"]:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(name_color[1])
			mat.roughness = .93
			node.material_override = mat
		add_child(node)
	batches.clear()

func _ground_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 1.5
	for i in range(-32,32):
		for j in range(-32,32):
			var x := i*step
			var z := j*step
			for tri in [[Vector2(0,0),Vector2(1,0),Vector2(1,1)],[Vector2(0,0),Vector2(1,1),Vector2(0,1)]]:
				var shade := rng.randf_range(.966,1.034)
				for offset: Vector2 in tri:
					var px := x+offset.x*step
					var pz := z+offset.y*step
					var grass := Color("93ad69").lerp(Color("69895e"),.45+.25*sin(px*.19)+.23*cos(pz*.17))
					var trail := 1.-smoothstep(1.0,2.7,path_distance(px,pz))
					var c := grass.lerp(Color("c5ae7e"),trail)
					c = c.lerp(Color("b8b68a"),1.-smoothstep(river_radius(pz)-.7,river_radius(pz)+2.1,absf(px-river(pz))))
					if px>17 and pz<0:
						c = c.lerp(Color("ad876a"),smoothstep(0.,14.,-pz)*smoothstep(17.,26.,px))
					st.set_color(c.srgb_to_linear()*shade)
					st.set_normal(Vector3(ground(px-.1,pz)-ground(px+.1,pz),.2,ground(px,pz-.1)-ground(px,pz+.1)).normalized())
					st.add_vertex(Vector3(px,ground(px,pz),pz))
	var mesh := st.commit()
	var ground_node := MeshInstance3D.new()
	ground_node.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = BANK
	material.set_shader_parameter("brush",BRUSH)
	ground_node.material_override = material
	add_child(ground_node)
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = mesh.create_trimesh_shape()
	solid.add_child(floor_shape)

func _water() -> void:
	var strip:=SurfaceTool.new()
	strip.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(-43,43):
		for i in 10:
			for v in [Vector2(i,j),Vector2(i+1,j),Vector2(i+1,j+1),Vector2(i,j),Vector2(i+1,j+1),Vector2(i,j+1)]:
				var z: float=v.y
				var u: float=v.x/10.
				strip.set_normal(Vector3.UP)
				strip.set_uv(Vector2(u,z*.06))
				strip.add_vertex(Vector3(river(z)+(u*2.-1.)*(river_radius(z)+2.3),-.59,z))
	var n:=MeshInstance3D.new()
	n.mesh=strip.commit()
	var mat:=ShaderMaterial.new()
	mat.shader=WATER
	mat.set_shader_parameter("brush",BRUSH)
	n.material_override=mat
	n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)

func _obstacle(p: Vector3,dimensions: Vector3, ry := 0.0) -> void:
	if not solid: return
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dimensions
	collision.shape = shape
	collision.position = p
	collision.rotation.y = ry
	solid.add_child(collision)

func _mesh_collision(mesh: Mesh,t: Transform3D) -> void:
	if not solid: return
	var shape:=ConcavePolygonShape3D.new()
	shape.backface_collision=true
	shape.set_faces(t*mesh.get_faces())
	var collider:=CollisionShape3D.new()
	collider.shape=shape
	solid.add_child(collider)

func _base(x: float,z: float) -> Vector3:
	return Vector3(x,ground(x,z),z)

func _block(p: Vector3,d: Vector3,c: String,solid_block := false) -> void:
	_stamp("block",p,d,c)
	if solid_block: _obstacle(p,d)

func _beam(a: Vector3,b: Vector3,width: float,color: String,collidable := false) -> void:
	var axis := b-a
	var rotation := Quaternion(Vector3.UP,axis.normalized()).get_euler()
	_stamp("post",(a+b)*.5,Vector3(width,axis.length(),width),color,rotation,collidable)

func _ruin(x: float,z: float,width: float,size_factor: float) -> void:
	var base := _base(x,z)
	var radius := width*.5
	var rise := size_factor*2.0
	for sign_x in [-1,1]:
		var foot := base+Vector3(sign_x*radius,0,0)
		_block(foot+Vector3.UP*.24,Vector3(1.22,.5,1.38)*size_factor,"8a9487",true)
		for i in 4:
			var at := foot+Vector3.UP*(i+.5)*rise/4.
			_stamp("block",at,Vector3(1.03,rise/(4.*size_factor)-.025,1.02)*size_factor,"afb4a1" if i%2 else "95a593",Vector3(0,sign_x*.02*i,0))
		_obstacle(foot+Vector3.UP*rise*.45,Vector3(size_factor,rise,1.1*size_factor))
		_block(foot+Vector3.UP*rise,Vector3(1.32,.23,1.31)*size_factor,"c1c0aa",true)
	for i in 13:
		var angle := PI*(i+.5)/13.
		var pos := base+Vector3(cos(angle)*radius,rise+sin(angle)*radius,0)
		var keystone := i==6
		var dims:=Vector3(radius*PI/13*1.10,(1.22 if keystone else .89)*size_factor,1.18*size_factor)
		_stamp("block",pos,dims,"d5c59d" if keystone else ("9ea894" if i%3==0 else "b2b49d"),Vector3(0,0,angle-PI/2),true)
	# Narrow pennants hang from the outer piers.
	for s in [-1,1]:
		var pos := base+Vector3(s*(radius+.57*size_factor),rise-.4,0)
		_stamp("block",pos,Vector3(.66,1.8,.06)*size_factor,"a7533b")
		_stamp("block",pos+Vector3(0,.61,.041)*size_factor,Vector3(.66,.076,.04)*size_factor,"e4bd70")

func _kit(scene: PackedScene,p: Vector3,d: Vector3,col: String) -> void:
	var model: Node3D = scene.instantiate()
	add_child(model)
	model.position = p
	model.scale = d
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(col)
	for part in model.find_children("*","MeshInstance3D",true,false):
		part.material_override = mat
		_mesh_collision(part.mesh,global_transform.affine_inverse()*part.global_transform)

func _bridge(z: float) -> void:
	var center := Vector3(river(z),.96,z)
	for i in range(-12,13):
		var x := i*.41
		var deck_y := 1.01-.055*absf(x)
		_stamp("block",Vector3(center.x+x,deck_y,z),Vector3(.39,.18,2.75),"977449" if i%3 else "a88a5e")
	_obstacle(Vector3(center.x,.83,z),Vector3(10.3,.31,2.76))
	for side in [-1,1]:
		for i in range(-2,3):
			var p := center+Vector3(i*2.40,0,side*1.42)
			_stamp("post",p,Vector3(.16,2.1,.16),"775d41")
		_beam(center+Vector3(-4.85,.77,side*1.42),center+Vector3(4.85,.77,side*1.42),.12,"c2ab7d")
		_obstacle(center+Vector3(0,.49,side*1.42),Vector3(9.9,.55,.12))
	# Sloping approach planks also carry collision so travelers can walk onto the bridge.
	for side in [-1,1]:
		var end_x: float = center.x + side*7.8
		var a := Vector3(center.x+side*4.95,.97,z)
		var b := _base(end_x,z)+Vector3.UP*.08
		var d := b-a
		var angle := atan2(d.y,d.x)
		var rot := Vector3(0,0,angle)
		var mid := (a+b)*.5
		_stamp("block",mid,Vector3(d.length(),.13,2.73),"ad9164",rot)
		var shape := CollisionShape3D.new()
		var slab := BoxShape3D.new()
		slab.size = Vector3(d.length(),.13,2.73)
		shape.shape = slab
		solid.add_child(shape)
		shape.position = mid
		shape.rotation = rot

func _landmarks() -> void:
	_ruin(-11,4.5,5.3,1.12)
	_ruin(-13,-20,4.2,1.25)
	_ruin(-18,-25,3.5,.9)
	for i in 5:
		var p := _base(-11+i*2.5,-26)
		_kit(PIER,p,Vector3(.34,.6+i%2*.45,.34),"83917e")
		_kit(MASONRY,p-Vector3.UP*.1,Vector3(.30,.28,.30),"84927c")
	_bridge(29)
	_bridge(-21)
	var tower := _base(1,-25)
	_stamp("post",tower+Vector3.UP*3,Vector3(3.45,6,3.45),"c8b795",Vector3.ZERO,true)
	for y in [.3,3.9,5.9]:
		_stamp("post",tower+Vector3.UP*y,Vector3(3.76,.26,3.76),"846e54",Vector3.ZERO,true)
	_stamp("cone",tower+Vector3.UP*7.3,Vector3(4.55,2.8,4.55),"93513d",Vector3.ZERO,true)
	var door := tower+Vector3(0,1.1,1.71)
	_block(door,Vector3(.95,2.1,.14),"625748",true)
	add_child(windmill)
	windmill.position = tower+Vector3(0,4.83,1.91)
	for i in 4:
		var arm := Node3D.new()
		windmill.add_child(arm)
		arm.rotation.z = i*PI*.5
		for item in [[Vector3(0,1.54,0),Vector3(.105,3.3,.13),"765c41"],[Vector3(.24,2.02,0),Vector3(.57,1.98,.11),"e1cf9b"]]:
			var n := MeshInstance3D.new()
			n.mesh = meshes.block
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(item[2])
			n.material_override = mat
			arm.add_child(n)
			n.position = item[0]
			n.scale = item[1]
	for i in 3:
		var hut := _base(-11-i*2,8+i*2.8)
		_stamp("wedge",hut+Vector3.UP*.91,Vector3(2.9,1.85,3.1),"b76e46" if i==0 else "d7ba7a",Vector3(0,.35,0),true)
	for i in 12:
		var crystal := _base(21+rng.randf_range(-3,7),-21+rng.randf_range(-3,4))
		if _on_habitat_trail(Vector2(crystal.x,crystal.z),1.65): continue
		var h := rng.randf_range(1.2,3.1)
		_stamp("rock",crystal+Vector3.UP*h*.32,Vector3(.70,h,.78),"b36c4a" if i%2 else "d39360",Vector3(.12*i,0,.14),true)

	for z in [4,8,12]:
		var p := _base(6.5,z)
		_stamp("post",p+Vector3.UP*.67,Vector3(.18,1.34,.18),"80684b",Vector3.ZERO,true)
		if z<12:
			var q := _base(6.5,z+4)
			for h in [.57,1.0]:
				_beam(p+Vector3.UP*h,q+Vector3.UP*h,.119,"aa926b",true)
	var signpost := _base(-2.8,9.1)
	_stamp("post",signpost+Vector3.UP*.88,Vector3(.17,1.76,.17),"73583f")
	_obstacle(signpost+Vector3.UP*.66,Vector3(.2,1.3,.2))
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Sans CJK SC","Microsoft YaHei","PingFang SC"])
	for i in 2:
		var center := signpost+Vector3(i*.12,1.62-i*.35,0)
		_stamp("block",center,Vector3(1.52,.29,.12),"746548")
		var sign_label := Label3D.new()
		sign_label.text = ["←  金棘花原","潮间石滩  →"][i]
		sign_label.font = font
		sign_label.font_size = 48
		sign_label.pixel_size = .0037
		sign_label.modulate = Color("f2e1ae")
		sign_label.outline_size = 0
		add_child(sign_label)
		sign_label.position = center+Vector3(0,0,.064)

func grove_tree(p: Vector3,h: float,pine: bool,collidable: bool) -> void:
	var x:=p.x
	var z:=p.z
	_stamp("post",p+Vector3.UP*h*.24,Vector3(h*.115,h*.53,h*.11),"736044")
	if collidable: _obstacle(p+Vector3.UP*h*.27,Vector3(h*.11,h*.54,h*.11))
	if pine:
		_stamp("MountainPine",p,Vector3.ONE*h,"ffffff",Vector3(0,x,0))
	else:
		var golden := x< -12 and z>5 and rng.randf()<.35
		var palette := ["b98740","c69b47","d6ad57"] if golden else ["497e46","61964a","82a64d"]
		for j in 5:
			var angle := j*2.4
			var spread := h*.20 if j else 0.0
			var branch := Vector3(cos(angle)*spread,h*(.76 if j==0 else .59+rng.randf()*.14),sin(angle)*spread)
			if j: _beam(p+Vector3.UP*h*.28,p+branch,h*.075,"796349")
			_stamp("CrownSpray",p+branch,Vector3(.58,.62,.61)*h,"ffffff",Vector3(.12,angle,.09))
			for k in 3:
				var rotation := Vector3(-.55-.14*k,angle+k*PI/3.,sin(angle)*.21)
				_stamp("leaf",p+branch,Vector3(.77,.70,1.)*h,palette[j%3],rotation)

func _plant() -> void:
	for i in 430:
		var x := rng.randf_range(-43,43)
		var z := rng.randf_range(-43,43)
		if path_distance(x,z)<3.6 or absf(x-river(z))<river_radius(z)+3.3: continue
		if x>1 and x<19 and z>2: continue
		if Vector2(x,z).distance_to(Vector2(1,15))<7.1 or Vector2(x,z).distance_to(Vector2(0,9))<8 or Vector2(x,z).distance_to(Vector2(1,-25))<4: continue
		if Vector2(x+13,z-11).length()<6 or Vector2(x+14,z+23).length()<6: continue
		if _on_habitat_trail(Vector2(x,z),3.4): continue
		if x>19 and z<0 and rng.randf()<.74:
			var h := rng.randf_range(.7,2.7)
			var rock := _base(x,z)+Vector3.UP*h*.2
			_stamp("rock",rock,Vector3(h*1.4,h,h),"9c806b",Vector3(.12,x,.07))
			_obstacle(rock,Vector3(h,h*.7,h*.7))
		else:
			grove_tree(_base(x,z),rng.randf_range(3.3,6.2),z< -7 and x< -11,true)
	for i in 6900:
		var x := rng.randf_range(-36,36)
		var z := rng.randf_range(-36,36)
		var dist := path_distance(x,z)
		var bank:=absf(x-river(z))-river_radius(z)
		var p:=_base(x,z)
		if dist<1.3 or bank<-.52: continue
		var size_by:=rng.randf_range(.57,1.28)
		if bank<1.55:
			if cos(z*.8+x*.4)>.06: _stamp("Reeds",p,Vector3.ONE*size_by,"ffffff",Vector3(0,i,0))
		elif i%19==0:
			_stamp("BrakeFern",p,Vector3.ONE*rng.randf_range(.30,.75),"ffffff",Vector3(0,i,0))
		elif i%29==0:
			_stamp("rock",p,Vector3(.40,.23,.31)*size_by,"919886",Vector3(0,i,0))
		else:
			var flowers:=sin(x*1.03+z*.27)+cos(z*.81)>.68 and i%3==0
			_stamp("Foxgloves" if flowers else "MeadowTuft",p,Vector3.ONE*size_by,"ffffff",Vector3(0,i,0))

func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		windmill.rotation.z += delta*.42
