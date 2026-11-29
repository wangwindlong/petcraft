"""Build the skinned field uniform. Run with blender -b -P art/build_ranger.py."""
import math
from pathlib import Path
import bpy
from mathutils import Vector, Quaternion

OUT = Path(__file__).resolve().parents[1] / "assets/traveler/ranger.glb"
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.fps = 30
pieces = []
palette = {}
def mat(name, hexcolor, metal=0):
    rgb = [int(hexcolor[i:i+2],16)/255 for i in (0,2,4)]
    color = tuple(((v+.055)/1.055)**2.4 if v>.04045 else v/12.92 for v in rgb)+(1,)
    m=bpy.data.materials.new(name)
    m.diffuse_color=color
    m.use_nodes=True
    bs=m.node_tree.nodes.get("Principled BSDF")
    bs.inputs["Base Color"].default_value=color
    bs.inputs["Roughness"].default_value=.76 if not metal else .39
    bs.inputs["Metallic"].default_value=metal
    palette[name]=m
for entry in [('Coat','427e73'),('Skin','dfaa82'),('Breeches','354d56'),('Leather','72472f'),('Seam','ad8050'),('Collar','dc9d50'),('Canvas','738778'),('Ivory','dcc8a0'),('Sole','3c3434'),('Brass','cca65a',.55),('Linen','c8bda4')]:
    mat(*entry)

arm=bpy.data.armatures.new("TrailSkeleton")
rig=bpy.data.objects.new("RangerRig",arm)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active=rig
rig.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
def bone(name,head,tail,parent=None):
    b=arm.edit_bones.new(name)
    b.head=head
    b.tail=tail
    if parent: b.parent=arm.edit_bones[parent]
bone('Hips',(0,0,.79),(0,0,1.02))
bone('Chest',(0,0,1.02),(0,0,1.44),'Hips')
bone('Head',(0,0,1.68),(0,0,1.91),'Chest')
for s,tag in [(-1,'L'),(1,'R')]:
    bone('Arm'+tag,(s*.252,0,1.34),(s*.306,0,1.09),'Chest')
    bone('Fore'+tag,(s*.306,0,1.09),(s*.317,-.033,.90),'Arm'+tag)
    bone('Hand'+tag,(s*.317,-.033,.90),(s*.32,-.042,.80),'Fore'+tag)
    bone('Thigh'+tag,(s*.127,0,.80),(s*.14,-.015,.44),'Hips')
    bone('Shin'+tag,(s*.14,-.015,.44),(s*.14,.012,.13),'Thigh'+tag)
    bone('Foot'+tag,(s*.14,.012,.13),(s*.14,-.145,.077),'Shin'+tag)
bpy.ops.object.mode_set(mode='OBJECT')
def bind(obj,material,weights):
    obj.data.materials.append(palette[material])
    for v in obj.data.vertices:
        p=obj.matrix_world @ v.co
        group_weights=weights(p) if callable(weights) else {weights:1}
        for name,w in group_weights.items():
            vg=obj.vertex_groups.get(name)
            if vg is None: vg=obj.vertex_groups.new(name=name)
            vg.add([v.index], w,'REPLACE')
    pieces.append(obj)
    return obj
def bands(name, rows,material,weights,segments=28):
    # rows store center x/y, height, and elliptical radii, in ascending height order.
    verts=[(x+rx*math.cos(i*math.tau/segments), y+ry*math.sin(i*math.tau/segments), z)
           for x,y,z,rx,ry in rows for i in range(segments)]
    faces=[(r*segments+i,r*segments+(i+1)%segments,(r+1)*segments+(i+1)%segments,(r+1)*segments+i)
           for r in range(len(rows)-1) for i in range(segments)]
    faces += [tuple(reversed(range(segments))),tuple(range(len(verts)-segments,len(verts)))]
    m=bpy.data.meshes.new(name);m.from_pydata(verts,[],faces);m.update()
    ob=bpy.data.objects.new(name,m);scene.collection.objects.link(ob)
    for p in m.polygons:p.use_smooth=len(p.vertices)==4
    return bind(ob,material,weights)
def oval(name,loc,size,material,weights):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=20,ring_count=12,location=loc)
    ob=bpy.context.object;ob.name=name;ob.scale=size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    for f in ob.data.polygons:f.use_smooth=True
    return bind(ob,material,weights)
def block(name,loc,size,material,weights, bevel=.012, tilt=0):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc)
    ob=bpy.context.object;ob.name=name;ob.scale=size
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    ob.rotation_euler.y=tilt
    mod=ob.modifiers.new("Rounded stitch","BEVEL");mod.width=bevel;mod.segments=3
    bpy.ops.object.modifier_apply(modifier=mod.name)
    return bind(ob,material,weights)
def torso(p):
    w=max(0,min(1,(p.z-.93)/.26))
    return {'Chest':w,'Hips':1-w}
def row(z,xr,yr,y=0):return (0,y,z,xr,yr)
bands('Riding coat',[row(.765,.25,.168),row(.782,.267,.177),row(.84,.253,.17),row(.995,.209,.144),row(1.12,.222,.154),row(1.26,.259,.17),row(1.34,.264,.148),row(1.386,.185,.119),row(1.4,.12,.104)],'Coat',torso)
bands('Bound hem',[row(.769,.252,.171),row(.784,.268,.18),row(.792,.266,.179)],'Seam','Hips')
bands('Neck',[row(1.35,.107,.094),row(1.55,.094,.092)],'Skin','Chest')
bands('Scarf',[row(1.333,.188,.129),row(1.359,.196,.143),row(1.416,.153,.127),row(1.445,.117,.108)],'Collar','Chest')
block('Neckerchief',(-.107,-.164,1.261),(.094,.031,.192),'Collar','Chest',.018,-.28)
bands('Belt',[row(.947,.222,.154),row(.956,.225,.159),row(1.003,.217,.155)],'Leather',torso)
block('Buckle',(.025,-.162,.975),(.081,.023,.054),'Brass','Hips',.009)
block('Cross belt',(-.005,-.153,1.171),(.059,.034,.443),'Leather','Chest',.009,-.58)
for z in [1.09,1.17,1.25]:oval('Clasp',(.041,-.156,z),(.012,.009,.012),'Brass','Chest')
for s,t in [(-1,'L'),(1,'R')]:
    def sleeve_weight(p,t=t):
        w=max(0,min(1,(p.z-1.04)/.115))
        return {'Arm'+t:w,'Fore'+t:1-w}
    bands('Sleeve'+t,[(s*.308,-.012,1.042,.065,.069),(s*.305,0,1.09,.077,.086),(s*.29,0,1.20,.081,.089),(s*.261,0,1.295,.098,.108),(s*.252,.004,1.34,.087,.094),(s*.241,0,1.37,.047,.067)],'Coat',sleeve_weight)
    bands('Turned cuff'+t,[(s*.308,-.012,1.034,.067,.071),(s*.306,-.009,1.082,.080,.085)],'Linen','Fore'+t)
    oval('Forearm'+t,(s*.311,-.019,.982),(.061,.064,.113),'Skin','Fore'+t)
    bands('Bracer'+t,[(s*.316,-.026,.90,.058,.062),(s*.313,-.021,.967,.067,.069)],'Leather','Fore'+t)
    oval('Hand'+t,(s*.319,-.04,.858),(.058,.059,.082),'Skin','Hand'+t)
    oval('Thumb'+t,(s*.28,-.081,.862),(.023,.028,.047),'Skin','Hand'+t)
    def pants_weight(p,t=t):
        w=max(0,min(1,(p.z-.405)/.095))
        return {'Thigh'+t:w,'Shin'+t:1-w}
    bands('Trousers'+t,[(s*.141,.01,.21,.071,.081),(s*.14,0,.39,.081,.087),(s*.14,-.012,.445,.095,.101),(s*.139,0,.50,.09,.097),(s*.125,.004,.66,.11,.121),(s*.12,.005,.807,.12,.134),(s*.122,0,.848,.107,.122)],'Breeches',pants_weight)
    bands('Boot leg'+t,[(s*.14,.006,.115,.08,.09),(s*.14,.01,.20,.087,.094),(s*.14,.006,.339,.10,.111),(s*.14,.004,.35,.105,.113)],'Leather','Shin'+t)
    for z in [.298,.327]:
        bands('Cuff piping'+t,[(s*.14,.005,z,.104,.114),(s*.14,.005,z+.012,.104,.114)],'Seam','Shin'+t)
    oval('Leather shoe'+t,(s*.14,-.042,.10),(.104,.166,.092),'Leather','Foot'+t)
    bands('Sole'+t,[(s*.14,-.048,.025,.094,.153),(s*.14,-.048,.040,.107,.168),(s*.14,-.045,.059,.105,.163)],'Sole','Foot'+t)
    block('Pack strap'+t,(s*.155,.03,1.352),(.044,.247,.035),'Leather','Chest')
block('Pack',(0,.179,1.168),(.331,.148,.32),'Leather','Chest',.038)
block('Pack flap',(0,.252,1.253),(.349,.067,.148),'Seam','Chest',.027)
block('Pocket',(0,.254,1.103),(.224,.092,.108),'Leather','Chest',.022)
for s in [-1,1]:
    block('Straps',(s*.101,.291,1.196),(.028,.018,.118),'Leather','Chest',.007)
    block('Clasps',(s*.101,.302,1.169),(.046,.012,.034),'Brass','Chest',.004)
oval('Rolled blanket',(0,.203,1.375),(.223,.084,.079),'Canvas','Chest')
for s in [-1,1]: oval('Bedroll belt',(s*.13,.203,1.375),(.019,.086,.080),'Leather','Chest')
block('Compass pouch',(.207,-.092,.939),(.137,.106,.126),'Leather','Hips',.021)
# Consolidate surfaces into a single skin. The cosmetic frame is a fitted blend shape.
bpy.ops.object.select_all(action='DESELECT')
for ob in pieces:ob.select_set(True)
body=pieces[0];bpy.context.view_layer.objects.active=body
bpy.ops.object.join();body.name="FieldUniform"
body.shape_key_add(name="Basis")
frame=body.shape_key_add(name="Frame")
for vertex in frame.data:
    p=vertex.co
    blend=max(0,min(1,(p.z-.96)/.31))
    p.x *= .98+.15*blend
mod=body.modifiers.new('Field skeleton','ARMATURE');mod.object=rig
body.parent=rig
rig.animation_data_create()
for label,frames in [('Idle',90),('Walk',32),('Run',23)]:
    action=bpy.data.actions.new(label)
    rig.animation_data.action=action
    for f in range(9):
        phase=f*math.tau/8;time=1+frames*f/8
        for pb in rig.pose.bones:
            pb.rotation_mode='QUATERNION';pb.rotation_quaternion=Quaternion();pb.location=(0,0,0)
        def pitch(name,deg):
            pb=rig.pose.bones[name]
            axis=pb.bone.matrix_local.to_quaternion().inverted() @ Vector((1,0,0))
            pb.rotation_quaternion=Quaternion(axis,math.radians(deg))
        move=label!='Idle';run=label=='Run'
        pitch('Chest',(-8 if run else -2)+math.cos(phase*2)*(1.5 if move else .8))
        pitch('Head',2+1.3*math.sin(phase))
        rig.pose.bones['Hips'].location.y=(.040 if run else .021 if move else .004)*(1-math.cos(phase*(2 if move else 1)))*.5
        for s,t in [(-1,'L'),(1,'R')]:
            wave=s*math.sin(phase)
            pitch('Thigh'+t,wave*(37 if run else 24) if move else s*2)
            pitch('Shin'+t,(-max(0,-wave)*(53 if run else 27)-4) if move else -2)
            pitch('Foot'+t,wave*8 if move else 0)
            pitch('Arm'+t,-wave*(34 if run else 21) if move else 2*wave)
            pitch('Fore'+t,(39 if run else 13)+max(0,-wave)*9 if move else 8)
        for pb in rig.pose.bones:pb.keyframe_insert('rotation_quaternion',frame=time,group=pb.name)
        rig.pose.bones['Hips'].keyframe_insert('location',frame=time,group='Hips')
    track=rig.animation_data.nla_tracks.new();track.name=label
    track.strips.new(label,1,action)
    rig.animation_data.action=None
scene.frame_set(1)
bpy.ops.export_scene.gltf(filepath=str(OUT),export_format='GLB',export_animation_mode='NLA_TRACKS',export_morph=True)
