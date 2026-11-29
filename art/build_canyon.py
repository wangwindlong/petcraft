"""Author reusable shoreline meshes in Blender; all origins are at their placement pivots."""
from pathlib import Path
import bpy, math, random
from mathutils import Vector
from math import sin,cos,pi
rng=random.Random(72219)
OUT=Path(__file__).resolve().parents[1]/'assets/canyon/canyon_kit.glb'
bpy.ops.wm.read_factory_settings(use_empty=True)
mats={}
def material(name,color,metal=0):
    vals=[int(color[k:k+2],16)/255 for k in (0,2,4)]
    c=tuple((v/12.92 if v<.04045 else ((v+.055)/1.055)**2.4) for v in vals)+(1,)
    m=bpy.data.materials.new(name);m.diffuse_color=c;m.use_nodes=True
    bs=m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=c;bs.inputs['Metallic'].default_value=metal;bs.inputs['Roughness'].default_value=.79
    mats[name]=m
for n,c in dict(Stone='a49b91',Bark='66523e',Crown='679848',Frond='63964d',Shoot='80a85b',Shadow='427744',
                Spruce='467864',Needles='638e6a',Plank='a47d51',Hull='805b40',Rim='ba9464',Pitch='4a5146',
                Meadow='809b4b',Blade='acb760',Foxglove='b894bd',Ochre='d0a255',Ivory='f6dfae',Rope='c8ad78',Pad='648f48',Vein='95b65b',Pink='d777a6',Petal='f1b4cc',Gold='e8b45e').items():material(n,c)
class Mesh:
    def __init__(self): self.verts=[];self.faces=[];self.slots=[];self.used=[]
    def add(self,vs,fs,mat):
        if mat not in self.used:self.used.append(mat)
        n=len(self.verts);self.verts.extend(tuple(v) for v in vs)
        self.faces.extend(tuple(n+j for j in f) for f in fs);self.slots.extend([self.used.index(mat)]*len(fs))
    def tube(self,points,radii,mat,sides=8):
        if isinstance(radii,(int,float)):radii=[radii]*len(points)
        vs=[];fs=[];last=None
        for j,p in enumerate(map(Vector,points)):
            direction=(Vector(points[min(j+1,len(points)-1)])-Vector(points[max(0,j-1)])).normalized()
            axis=(last-direction*last.dot(direction)).normalized() if last is not None else direction.orthogonal().normalized()
            last=axis
            side=direction.cross(axis)
            for i in range(sides):vs.append(p+(axis*cos(i*2*pi/sides)+side*sin(i*2*pi/sides))*radii[j])
            if j:
                for i in range(sides):fs.append(((j-1)*sides+i,(j-1)*sides+(i+1)%sides,j*sides+(i+1)%sides,j*sides+i))
        fs.extend([tuple(reversed(range(sides))),tuple(range(len(vs)-sides,len(vs)))])
        self.add(vs,fs,mat)
    def leaf(self,base,tip,width,mat):
        a,b=Vector(base),Vector(tip);d=b-a
        across=Vector((-d.y,d.x,0)).normalized()*width
        mid=a+d*.48;ridge=mid+Vector((0,0,width*.36))
        self.add([a,mid-across,ridge,mid+across,b],[(0,2,1),(0,3,2),(1,2,4),(2,3,4)],mat)
    def make(self,name,bevel=0,smooth=False):
        mesh=bpy.data.meshes.new(name);mesh.from_pydata(self.verts,[],self.faces);mesh.update()
        for mat in self.used:mesh.materials.append(mats[mat])
        for i,p in enumerate(mesh.polygons):p.material_index=self.slots[i];p.use_smooth=smooth
        o=bpy.data.objects.new(name,mesh);bpy.context.collection.objects.link(o)
        if bevel:
            bpy.context.view_layer.objects.active=o
            m=o.modifiers.new('Weather-rounded edges','BEVEL');m.width=bevel;m.segments=3;m.limit_method='ANGLE';m.angle_limit=.38
            bpy.ops.object.modifier_apply(modifier=m.name)
            n=o.modifiers.new('Stone planes','WEIGHTED_NORMAL');n.keep_sharp=True
            bpy.ops.object.modifier_apply(modifier=n.name)
        return o

for variant in range(4):
    # Long fracture planes broken by two receding ledges and an inclined crown.
    m=Mesh();verts=[];faces=[]
    outline=[(-.49,-.31),(-.34,-.5),(-.02,-.47),(.32,-.49),(.49,-.31),(.46,-.03),(.50,.30),(.30,.46),(-.07,.5),(-.36,.44),(-.50,.23),(-.46,-.03)]
    outline=[(x+rng.uniform(-.045,.045),y+rng.uniform(-.045,.045)) for x,y in outline]
    slope=rng.uniform(-.28,.28);side=rng.uniform(-.20,.18)
    ledge=rng.uniform(.22,.45); shoulder=rng.uniform(.57,.78)
    shelves=[(-.04,1.0),(.08,1.03),(ledge,.96),(ledge+.055,.90),(shoulder,.89),(shoulder+.06,.76),(.92,.71),(1.0,.56)]
    folds=[rng.uniform(-.07,.07) for _ in outline]
    n=len(outline)
    for j,(z,r) in enumerate(shelves):
        for i,(x,y) in enumerate(outline):
            sc=r+rng.uniform(-.035,.035)
            verts.append((x*sc+z*.06,y*sc+sin(z*4+variant)*.035,z+(x*slope+y*side)*min(1,z*3)+folds[i]*sin(pi*z)+rng.uniform(-.026,.026)))
        if j:
            for i in range(n):faces.append(((j-1)*n+i,(j-1)*n+(i+1)%n,j*n+(i+1)%n,j*n+i))
    faces+=[tuple(reversed(range(n))),tuple(range(len(verts)-n,len(verts)))]
    m.add(verts,faces,'Stone')
    # Narrow fault spurs merge into the main escarpment. Their sloping crowns
    # break the wide vertical planes and cast shadows across the lower shelves.
    faults=random.Random(1328+variant)
    for j in range(5):
        angle=2*pi*(j+faults.uniform(-.23,.23))/5
        cx,cy=.41*cos(angle),.41*sin(angle)
        height=faults.uniform(.27,.79)
        width=faults.uniform(.11,.18)
        spur=[];planes=[]
        for level,(z,extent) in enumerate([(-.04,1.10),(.13,1.),(.71,.83),(.90,.77),(1.,.39)]):
            for k in range(7):
                a=2*pi*k/7+angle
                px=cx+(cos(a)*extent+z*.25*cos(angle))*width
                py=cy+(sin(a)*extent+z*.25*sin(angle))*width
                spur.append((px,py,z*height+.04*cos(a+angle)*max(z,0)))
                if level:
                    lo=(level-1)*7
                    hi=level*7
                    planes.append((lo+k,lo+(k+1)%7,hi+(k+1)%7,hi+k))
        planes.extend([tuple(reversed(range(7))),tuple(range(28,35))])
        m.add(spur,planes,'Stone')
    m.make('Crag'+str(variant),.016)

# Arched, creased meadow blades, bell-shaped foxgloves and seed-bearing marsh reeds.
for name in ['MeadowTuft','Foxgloves','Reeds']:
    m=Mesh()
    for j in range(23 if name=='MeadowTuft' else 13):
        a=j*2.39996
        r=rng.uniform(.04,.33)
        base=Vector((cos(a)*r,sin(a)*r,-.015))
        reach=rng.uniform(.10,.29)
        tip=base+Vector((cos(a)*reach,sin(a)*reach,rng.uniform(.14,.38) if name!='Reeds' else rng.uniform(.48,.84)))
        m.leaf(base,tip,rng.uniform(.015,.034),'Meadow' if j%3 else 'Blade')
    if name!='MeadowTuft':
        for j in range(5):
            a=j*2.39996
            p=Vector((cos(a)*.23,sin(a)*.23,0))
            tip=p+Vector((.06*cos(a),.06*sin(a),rng.uniform(.4,.65) if name=='Foxgloves' else rng.uniform(.73,1.15)))
            m.tube([p,tip],[.012,.008],'Meadow',5)
            if name=='Reeds':
                m.tube([tip,tip+Vector((0,0,.11)),tip+Vector((0,0,.19))],[.021,.028,.014],'Ochre',7)
            else:
                for k in range(5):
                    bend=Vector((cos(a+k*2),sin(a+k*2),0))*.051
                    q=tip-Vector((0,0,.042*k))
                    m.tube([q,q+bend*.67,q+bend-Vector((0,0,.028))],[.010,.023,.032],'Ivory' if j%3==0 else 'Foxglove',5)
    m.make(name)
# Each pinnate frond has a curved rachis and paired folded leaflets.
fern=Mesh()
for j in range(11):
    a=j*2.39996;r=rng.uniform(.43,.79);h=rng.uniform(.42,.75)
    def point(t):
        return Vector((cos(a)*r*t,sin(a)*r*t,h*sin(t*pi*.69)))
    fern.tube([point(i/6) for i in range(7)],[.013,.012,.011,.009,.007,.005,.002],'Shoot',5)
    for i in range(2,14,2):
        t=i/16;leaflen=.12*sin(pi*t)**.64
        for s in [-1,1]:
            normal=Vector((-sin(a),cos(a),0))*s
            fern.leaf(point(t),point(t+.083)+normal*leaflen+Vector((0,0,.028)),leaflen*.33,'Shoot' if j%3==0 else 'Frond')
fern.make('BrakeFern')
# Crown boughs carry hundreds of clustered, folded leaves for close and skyline trees.
canopy=Mesh()
for j in range(80):
    a=rng.random()*2*pi;v=rng.uniform(-1,1);radius=rng.uniform(.31,.50)
    rim=math.sqrt(1-v*v)
    p=Vector((cos(a)*rim*radius,sin(a)*rim*radius,v*radius*.73))
    for k in range(3):
        angle=a+k*1.55
        end=p+Vector((cos(angle)*.105,sin(angle)*.105,.045+k*.008))
        canopy.leaf(p,end,.043,['Shadow','Crown','Shoot'][int((v+1)*1.45)])
canopy.make('CrownSpray')
pine=Mesh()
pine.tube([(0,0,0),(0,0,.77),(0,0,1)],[.047,.021,.003],'Bark')
for layer in range(8):
    for i in range(9):
        a=i*2*pi/9+layer*.72
        width=.33*(1-layer*.109)*rng.uniform(.86,1.12)
        z=.19+layer*.095
        base=Vector((0,0,z+.16));tip=Vector((cos(a)*width,sin(a)*width,z))
        pine.tube([base,tip],[.014,.003],'Bark',5)
        for j in range(6):
            t=j/6
            p=base.lerp(tip,t)
            for s in [-1,1]:
                q=p+Vector((cos(a+s*.66),sin(a+s*.66),-.23))*width*(.7-.52*t)
                pine.leaf(p,q,width*(.23-.13*t),'Spruce' if layer<3 else 'Needles')
pine.make('MountainPine')
pad=Mesh()
for j in range(6):
    a=j*2.4;r=rng.uniform(.15,.27)
    x=cos(a)*.4;y=sin(a)*.4
    vs=[(x,y,.015)]+[(x+cos(a+.19+i*.225)*r,y+sin(a+.19+i*.225)*r,.023+.009*cos(i)) for i in range(27)]
    pad.add(vs,[(0,i,i+1) for i in range(1,27)],'Pad')
    for i in [2,7,13,18,23]:
        q=Vector(vs[i]);pad.tube([(x,y,.026),(x*.14+q.x*.86,y*.14+q.y*.86,.032)],[.005,.001],'Vein',3)
for tier in range(3):
    for j in range(9):
        a=(j+tier*.55)*2*pi/9
        pad.leaf((0,0,.02+tier*.015),(cos(a)*(.177-.034*tier),sin(a)*(.177-.034*tier),.085+.035*tier),.044-.005*tier,'Pink' if tier==0 else 'Petal')
pad.tube([(0,0,.07),(0,0,.117)],[.037,.030],'Gold',9);pad.make('LotusRaft')
boat=Mesh()
def hull(t,level,s):
    return (s*(.12+.67*(1-abs(t)**2.2))*(.25+level*.75),t*2.05,.06+(abs(t)**2)*.29+level*(.63+.09*abs(t)))
for s in [-1,1]:
    for k in range(6):
        vs=[];fs=[]
        for j in range(17):
            t=-1+j/8;vs += [hull(t,(k+.025)/6,s),hull(t,(k+.99)/6,s)]
            if j:fs.append((j*2-2,j*2,j*2+1,j*2-1))
        boat.add(vs,fs,'Hull' if k%3 else 'Plank')
    boat.tube([hull(-1+j/8,1,s) for j in range(17)],.035,'Rim',8)
for y in [-.94,0,.84]:
    w=.66*(1-.15*abs(y));boat.add([(-w,y-.14,.48),(w,y-.14,.48),(w,y+.14,.48),(-w,y+.14,.48)],[(0,1,2,3)],'Plank')
for i in range(5):
    x=(i-2)*.095
    boat.add([(x-.044,-1.64,.20),(x+.044,-1.64,.20),(x+.044,1.64,.20),(x-.044,1.64,.20)],[(0,1,2,3)],'Rim')
boat.tube([(-.29,-1.67,.55),(.29,1.52,.7)],.035,'Rim')
boat.leaf((.25,1.32,.7),(.33,1.93,.72),.109,'Plank')
boat.make('Skiff')
coil=Mesh()
pts=[]
for i in range(220):
    a=i*.112;r=.14+i*.00105
    pts.append((cos(a)*r,sin(a)*r,.027+.009*sin(3*a)))
coil.tube(pts,.021,'Rope',7);coil.make('MooringCoil')
bpy.ops.export_scene.gltf(filepath=str(OUT),export_format='GLB',export_animations=False)
