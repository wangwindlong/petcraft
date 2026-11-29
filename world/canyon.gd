@tool
extends Node3D
## Blender-sculpted modules are batched for rendering. Rock collision uses the same
## transformed triangles, including overhangs, terraces and inclined faces.
const KIT = preload("res://assets/canyon/canyon_kit.glb")
const STONE = preload("res://world/crag.gdshader")
const FALL = preload("res://world/falls.gdshader")
const MIST = preload("res://world/spray.gdshader")
const NOISE = preload("res://assets/canyon/brush_noise.png")
var land
var rng := RandomNumberGenerator.new()
var meshes := {}
var transforms := {}
var rock_faces := {}
var cliff_collision := PackedVector3Array()
var cliff_serial := 0

func build(valley) -> void:
	land=valley
	rng.seed=855123
	var kit: Node3D=KIT.instantiate()
	for m in kit.find_children("*","MeshInstance3D",true,false):
		meshes[str(m.name)]=m.mesh
		transforms[str(m.name)]=[]
		if str(m.name).begins_with("Crag"):
			rock_faces[str(m.name)]=m.mesh.get_faces()
	kit.free()
	for key in ["CrownSpray","MountainPine","BrakeFern","MeadowTuft","Foxgloves","Reeds"]:
		land.meshes[key]=meshes[key]
	_ridges()
	_river_props()
	_waterfall(Vector3(11.2,12.3,-30.7),4.0,-.59,4.4)
	_waterfall(Vector3(15.0,23.0,-41.5),2.75,11.4,4.9)
	_mist(Vector3(11.2,.05,-26.3),4.8)
	_mist(Vector3(15.,12.0,-36.6),3.2)
	_commit()
	var wall:=StaticBody3D.new()
	wall.name="CanyonRock"
	add_child(wall)
	var shape:=ConcavePolygonShape3D.new()
	shape.backface_collision=true
	shape.set_faces(cliff_collision)
	var col:=CollisionShape3D.new()
	col.shape=shape
	wall.add_child(col)
	cliff_collision=PackedVector3Array()

func _put(key: String,p: Vector3,scale_by: Vector3,rot := Vector3.ZERO) -> Transform3D:
	var t:=Transform3D(Basis.from_euler(rot).scaled_local(scale_by),p)
	transforms[key].append(t)
	return t

func _crag(x: float,z: float,base: float,w: float,h: float,depth: float,trees := true,turn := 0.) -> void:
	var key:="Crag%d"%(cliff_serial%4)
	cliff_serial+=1
	var t:=_put(key,Vector3(x,base,z),Vector3(w,h,depth),Vector3(0,turn,0))
	cliff_collision.append_array(t*rock_faces[key])
	if trees and h>2.:
		var count:=rng.randi_range(2,4)
		for j in count:
			var px:=rng.randf_range(-.34,.34)
			var pz:=rng.randf_range(-.35,.35)
			var at:=t*_ledge(key,px,pz)
			land.grove_tree(at,rng.randf_range(2.1,4.2),false,false)
		for j in 5:
			var at:=t*_ledge(key,rng.randf_range(-.38,.38),rng.randf_range(-.38,.38))
			_put("BrakeFern",at,Vector3.ONE*rng.randf_range(.6,1.16),Vector3(0,rng.randf()*TAU,0))

func _ledge(key: String,x: float,z: float) -> Vector3:
	var faces: PackedVector3Array=rock_faces[key]
	var start:=Vector3(x,1.5,z)
	var best:=Vector3(x,0.,z)
	for i in range(0,faces.size(),3):
		var hit=Geometry3D.ray_intersects_triangle(start,Vector3.DOWN,faces[i],faces[i+1],faces[i+2])
		if hit!=null and hit.y>best.y: best=hit
	return best

func _ridges() -> void:
	# The rear divide has a notch for the two falls. Side ridges leave the five
	# habitat approach trails open; large boulders project into the playable map.
	for i in range(-6,7):
		var x:=i*7.4
		var h:=22.+5.8*sin(i*1.73)+rng.randf_range(-2.,2.)
		var z:=-46.-4.2*cos(i*.84)
		_crag(x,z,-2.,12.,h,12.,true,rng.randf_range(-.22,.22))
		if x<6 or x>19:
			_crag(x-1.8,z+6.4,-2.,9.9,h*.72,10.2,true,.17*sin(i))
	_crag(14.8,-46.0,0.,12.,23.5,11.,true,-.05)
	_crag(10.7,-35.35,-2.,12.4,14.7,12.7,true,.02)
	_crag(16.9,-35.7,-2.,7.0,14.9,10.3,true,.14)
	for s in [-1,1]:
		for j in range(-5,6):
			var z:=j*7.5
			var x: float=s*(36.8+2.9*sin(j+1.2))
			var h:=13.+8.7*(.5+.5*sin(j*1.38+.4))+rng.randf_range(0,3.)
			_crag(x,z,-1.8,12.,h,12.,true,rng.randf_range(-.34,.34))
			_crag(x+s*6.,z-2.,-.6,13.,h*1.48,12.,true,.32)
			if j%2==0:
				_crag(x-s*4.,z+2.,-1.7,7.,h*.42,7.3,true,.4)
	# A set of staggered buttresses on either bank gives the river a visible course.
	for r in [[-4.,-4.,9.,11.3,8.],[-6.,-10.,10.,15.,10.],[-2.,-13.,7.8,9.,8.],
			[1.0,-15.8,5.,5.2,5.],[-4.,-20.,7.,12.,8.],[-4.8,1.5,6.4,6.9,7.1],
			[-1.5,.2,4.,2.9,3.7],[24.4,2.6,9.,12.5,8.],[23.2,-4.,8.3,17.,10.],
			[20.6,-8.7,5.4,8.3,5.9],[24.8,-10.4,9.1,13.0,7.], [20.1,-28.,6.,10.,7.6]]:
		_crag(r[0],r[1],land.ground(r[0],r[1])-.85,r[2],r[3],r[4],true,rng.randf_range(-.3,.3))
	for i in range(-4,5):
		if i == 0:
			continue
		_crag(i*10.5,43.+cos(i)*2.,-3.,14.,rng.randf_range(10.,22.),12.,true,.2*i)

func _river_props() -> void:
	for j in 116:
		var z:=rng.randf_range(-29.,34.)
		if absf(z-29)<2.5 or absf(z+21)<2.2: continue
		var side: int=[-1,1][j%2]
		var x: float=land.river(z)+side*(land.river_radius(z)+rng.randf_range(-.4,1.9))
		var base: float=land.ground(x,z)
		var w:=rng.randf_range(.4,2.2)
		if Vector2(x-6.0,z-18.4).length()<2. or Vector2(x-6.2,z-14.).length()<2.4: continue
		_crag(x,z,base-.38,w,rng.randf_range(.38,1.12),w*.86,false,rng.randf()*TAU)
		if j%2==0:
			_put("BrakeFern",Vector3(x+side*.65,land.ground(x+side*.65,z),z),Vector3.ONE*rng.randf_range(.57,1.03),Vector3(0,z,0))
	for i in 37:
		var z:=rng.randf_range(-25.,27.)
		var x: float=land.river(z)+(1 if i%2 else -1)*(land.river_radius(z)-rng.randf_range(.70,2.1))
		_put("LotusRaft",Vector3(x,-.56,z),Vector3.ONE*rng.randf_range(.84,1.48),Vector3(0,rng.randf()*TAU,0))
	# Mooring deck meets the western walking trail.
	for i in 18:
		var x:=5.2+i*.24
		var p:=Vector3(x,.22,14.)
		land._block(p,Vector3(.227,.16,2.12+.08*sin(i)),["937350","ab8660","987957"][i%3])
	land._obstacle(Vector3(7.23,.18,14),Vector3(4.35,.22,2.12))
	for x in [5.5,7.2,9.12]:
		for z in [12.98,15.02]:
			var low:=Vector3(x,-1.95,z)
			var high:=Vector3(x,.83,z)
			land._beam(low,high,.19,"735c43")
			land._obstacle((low+high)*.5,Vector3(.19,2.78,.19))
			for k in 3:
				land._stamp("post",high-Vector3.UP*(.10+k*.056),Vector3(.23,.037,.23),"bdac84")
	_put("MooringCoil",Vector3(8.0,.306,14.4),Vector3.ONE,Vector3(0,.26,0))
	_put("Skiff",Vector3(10.1,-.64,12.7),Vector3.ONE*.91,Vector3(0,-.42,0))
	land._beam(Vector3(9.12,.68,12.98),Vector3(10.6,-.03,11.35),.035,"b8a079")

func _waterfall(top: Vector3,width: float,bottom: float,reaching: float) -> void:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows:=18
	var cols:=9
	for j in rows:
		for i in cols:
			for uv in [Vector2(i,j),Vector2(i+1,j),Vector2(i+1,j+1),Vector2(i,j),Vector2(i+1,j+1),Vector2(i,j+1)]:
				var u: float=uv.x/cols
				var v: float=uv.y/rows
				var p:=Vector3((u-.5)*width*(.82+.31*v)+.20*sin(v*3.7),lerpf(top.y,bottom,v*v),
					top.z+reaching*v+sin(u*TAU*2.3)*.105+sin(v*8.+u*4.)*.085)
				p.x+=top.x
				st.set_uv(Vector2(u,v))
				st.set_normal(Vector3.FORWARD)
				st.add_vertex(p)
	var ribbon:=MeshInstance3D.new()
	ribbon.mesh=st.commit()
	var m:=ShaderMaterial.new()
	m.shader=FALL
	m.set_shader_parameter("brush",NOISE)
	ribbon.material_override=m
	ribbon.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ribbon)

func _mist(at: Vector3,width: float) -> void:
	var mat:=ShaderMaterial.new()
	mat.shader=MIST
	mat.set_shader_parameter("brush",NOISE)
	for j in 6:
		var n:=MeshInstance3D.new()
		n.mesh=QuadMesh.new()
		n.material_override=mat
		n.position=at+Vector3((j/5.-.5)*width,.55+.48*sin(j*1.84),.29*cos(j))
		n.scale=Vector3(width*.93,width*.57,1.)
		n.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)

func _commit() -> void:
	var rock_material:=ShaderMaterial.new()
	rock_material.shader=STONE
	rock_material.set_shader_parameter("brush",NOISE)
	for key: String in transforms:
		var instances: Array=transforms[key]
		if instances.is_empty(): continue
		var mm:=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.use_custom_data=key.begins_with("Crag")
		mm.mesh=meshes[key]
		mm.instance_count=instances.size()
		for i in instances.size():
			mm.set_instance_transform(i,instances[i])
			if mm.use_custom_data: mm.set_instance_custom_data(i,Color(rng.randf(),0,0,1))
		var n:=MultiMeshInstance3D.new()
		n.name=key
		n.multimesh=mm
		if mm.use_custom_data:n.material_override=rock_material
		add_child(n)
