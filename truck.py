import bpy,math,os
from mathutils import Vector
from math import pi,cos,sin
bpy.ops.wm.read_factory_settings(use_empty=True)
# Краска, резина, отделка и фары
colors=['cf903e','e7dfbf','963f29','24262a','46484a','adb0a6','eee5c8','e0b36d','e66728','af2820','64635b','263949','925732','191b1b','8d9087','faf0ce']
ochre,cream,red,tire,steel,silver,lamp,gold,amber,stop,grey,dark,brown,black,rim,white=range(16)
glass=16
def rgb(code):return [pow(int(code[i:i+2],16)/255,2.2) for i in (0,2,4)]+[1]
palette=[rgb(c) for c in colors]
atlas=bpy.data.images.new('Эмали',width=128,height=128,alpha=False,float_buffer=True)
atlas.pixels=[c for y in range(128) for x in range(128) for c in palette[(y//32)*4+x//32]]
atlas.filepath_raw=os.path.abspath('paint.png')
atlas.file_format='PNG'
atlas.save()
materials=[]
for name,rough,met in [('Эмаль',.52,.09),('Стекло',.22,.46)]:
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    bs=m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Metallic'].default_value=met
    bs.inputs['Roughness'].default_value=rough
    if not materials:
        tex=m.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image=bpy.data.images.load(atlas.filepath_raw)
        m.node_tree.links.new(tex.outputs['Color'],bs.inputs['Base Color'])
    else:bs.inputs['Base Color'].default_value=rgb('496678')
    materials.append(m)
def face(points,c,out):
    a,b,d=[Vector(p) for p in points[:3]]
    indices=list(range(len(verts),len(verts)+len(points)))
    if (b-a).cross(d-a).dot(Vector(out))<0:indices.reverse()
    verts.extend(points)
    faces.append(indices)
    paints.append(c)
def box(x,y,z,w,l,h,c,b=0):
    a=w*.5
    d=l*.5
    b=min(a*.9,d*.9,b) if near else 0
    outline=[(-a+b,-d),(a-b,-d),(a,-d+b),(a,d-b),(a-b,d),(-a+b,d),(-a,d-b),(-a,-d+b)] if b else [(-a,-d),(a,-d),(a,d),(-a,d)]
    hull([(x+u,y+v,z-h*.5) for u,v in outline],[(x+u,y+v,z+h*.5) for u,v in outline],c,(x,y,z))
def hull(a,b,c,ctr):
    for loop in (a,b):face(loop,c,sum(map(Vector,loop),Vector())/len(loop)-Vector(ctr))
    for i,p in enumerate(a):
        pts=[a[i-1],p,b[i],b[i-1]]
        face(pts,c,sum(map(Vector,pts),Vector())*.25-Vector(ctr))
def bar(a,b,r,c,n=6):
    a,b=Vector(a),Vector(b)
    v=(b-a).normalized()
    u=v.orthogonal().normalized()
    w=v.cross(u)
    ring=[r*(u*cos(i*2*pi/n)+w*sin(i*2*pi/n)) for i in range(n)]
    hull([a+d for d in ring],[b+d for d in ring],c,(a+b)*.5)
def side(s,x,y,z,l,h,c):
    face([(s*x,y+i*l/2,z+j*h/2) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],c,(s,0,0))
def end(y,x,z,w,h,c):
    face([(x+i*w/2,y,z+j*h/2) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],c,(0,y,0))
def wheel(s,y):
    if not near:
        bar((s*.75,y,.48),(s*1.13,y,.48),.48,tire,8)
        face([(s*1.132,y+.25*cos(i*pi/3),.48+.25*sin(i*pi/3)) for i in range(6)],rim,(s,0,0))
        return
    def lathe(rows,n):
        last=None
        for x,r,c in rows:
            ring=[(s*x,y+r*cos(i*2*pi/n),.48+r*sin(i*2*pi/n)) for i in range(n)]
            if last is None:face(ring,c,(-s,0,0))
            else:
                for i,p in enumerate(ring):
                    ang=2*pi*(i-.5)/n
                    face([last[i-1],last[i],p,ring[i-1]],c,(s*(prev_r-r),(x-prev_x)*cos(ang),(x-prev_x)*sin(ang)))
            prev_x,prev_r=x,r
            last=ring
        face(last,c,(s,0,0))
    lathe([(.81,.394,tire),(.84,.46,tire),(.88,.48,tire),(1.07,.48,tire),(1.11,.457,tire),(1.135,.375,tire),(1.12,.266,tire),(1.128,.256,silver),(1.13,.232,rim),(1.092,.204,grey),(1.082,.161,steel),(1.123,.136,rim),(1.13,.09,silver),(1.155,.084,steel)],20)
    if y<0:lathe([(.52,.4,tire),(.57,.48,tire),(.745,.48,tire),(.786,.4,tire)],16)
    for i in range(8):
        t=i*pi/4
        bar((1.122*s,y+.111*cos(t),.48+.111*sin(t)),(1.144*s,y+.111*cos(t),.48+.111*sin(t)),.015,grey,5)
def cargo():
    box(0,-1.14,2.355,2.348,4.52,2.27,cream,.034)
    for s in (-1,1):
        if near:
            for z in [1.27,3.44]:
                box(s*1.177,-1.14,z,.026,4.53,.10,silver)
                side(s,1.191,-1.14,z-.035,4.5,.013,grey)
            for y in [-3.354,1.075]:
                box(s*1.177,y,2.355,.026,.09,2.08,silver)
                for j in range(8):
                    side(s,1.191,y,1.415+j*.268,.023,.023,grey)
            for j in range(34):
                y=-3.23+j*.126
                for z,h in [(1.573,.505),(2.8175,1.145)]:
                    box(1.177*s,y,z,.016,.035,h,cream,.006)
        side(s,1.178,-1.14,2.07,4.33,.35,red)
        side(s,1.178,-1.14,1.861,4.33,.061,ochre)
        for offset in [0,.2,.4]:
            face([(s*1.18,.01+offset,1.895),(s*1.18,.11+offset,1.895),(s*1.18,.36+offset,2.245),(s*1.18,.26+offset,2.245)],gold,(s,0,0))
        if near:
            for y in [-3.22, .93]:
                box(s*1.17,y,1.277,.043,.129,.05,amber)
            box(s*.563,-3.411,2.36,1.096,.028,2.104,cream)
            end(-3.427,.563*s,2.07,1.092,.35,red)
            end(-3.427,.563*s,1.861,1.092,.061,ochre)
            bar((s*.19,-3.431,1.31),(s*.19,-3.431,3.4),.018,grey)
            box(.318*s,-3.437,1.85,.29,.025,.045,steel)
            for z in [1.49,2.4,3.26]:
                box(1.025*s,-3.434,z,.263,.024,.073,rim)
                box(1.118*s,-3.439,z,.035,.019,.121,grey)
    end(-3.428,0,2.36,.023,2.12,steel)
    if not near:end(-3.412,0,2.07,2.29,.35,red)
def cab():
    box(0,2.286,1.359,2.22,2.052,.71,ochre,.126)
    def deck(w,y,z):
        a=1.26
        pts=[(-w,a),(w,a),(w,y),(-w,y)] if not near else [(-w+.09,a),(w-.09,a),(w,a+.09),(w,y-.142),(w-.142,y),(-w+.142,y),(-w,y-.142),(-w,a+.09)]
        return [(x,v,z) for x,v in pts]
    hull(deck(1.11,3.312,1.714),deck(1.052,3.085,2.636),ochre,(0,2.25,2.1))
    def wind(x,z):return (x,3.312-.227*(z-1.714)/.922+.008,z)
    face([wind(-.917,1.786),wind(.917,1.786),wind(.876,2.524),wind(-.876,2.524)],glass,(0,1,0))
    end(3.315,0,1.339,1.264,.522,black)
    box(0,3.33,.665,2.286,.24,.208,steel,.062)
    if near:
        box(0,2.163,2.655,2.179,1.895,.084,ochre,.125)
        box(0,2.158,2.702,2.034,1.75,.05,ochre,.18)
        end(3.452,0,.676,1.94,.034,silver)
        end(3.453,0,.676,.482,.145,cream)
        for i in range(8):
            box(0,3.335,1.125+i*.061,1.26,.042,.022,grey)
        for x in [-.637,0,.637]:
            box(x,3.346,1.338,.028,.035,.522,silver)
        box(0,3.373,1.379,.123,.025,.087,ochre)
        box(0,3.31,.908,2.07,.114,.247,ochre,.05)
        end(3.368,0,.915,1.16,.085,black)
        for x in [-.38,0,.38]:
            end(3.37,x,.915,.022,.085,ochre)
        bar(wind(0,1.785),wind(0,2.53),.018,tire)
        for z,w in [(1.788,.918),(2.523,.875)]:
            bar(wind(-w,z),wind(w,z),.021,tire)
    for s in [-1,1]:
        def win(y,z):return (s*(1.116-.058*(z-1.714)/.922),y,z)
        pts=[win(1.447,1.79),win(3.07,1.79),win(2.859,2.518),win(1.447,2.518)]
        face(pts,glass,(s,0,0))
        end(3.316,s*.82,1.203,.333,.257,steel)
        end(3.317,s*.82,1.203,.265,.194,lamp)
        if not near:continue
        for i,p in enumerate(pts):bar(p,pts[i-1],.019,tire)
        bar(win(2.714,1.79),win(2.66,2.518),.021,steel)
        bar(wind(.917*s,1.786),wind(.876*s,2.524),.022,tire)
        bar((.21*s,3.35,1.72),(.57*s,3.305,1.944),.014,steel)
        bar((.307*s,3.32,1.883),(.83*s,3.295,2.008),.016,tire)
        for z in [1.76,2.366]:
            bar((1.079*s,3.048,z),(1.32*s,3.015,2.05+(z-2)*.48),.016,steel)
        box(1.312*s,3.006,2.088,.157,.087,.359,tire,.029)
        end(2.96,1.312*s,2.088,.132,.337,silver)
        end(3.318,s*.82,1.437,.265,.091,amber)
        side(s,1.112,3.077,1.44,.164,.078,amber)
        for y in [1.411,3.062]:side(s,1.112,y,1.362,.013,.686,brown)
        side(s,1.112,2.238,1.027,1.665,.017,brown)
        side(s,1.113,1.621,1.598,.23,.078,brown)
        box(s*1.125,1.619,1.607,.046,.18,.029,silver)
        side(s,1.117,2.222,1.241,1.983,.066,gold)
        box(s*1.005,1.55,.793,.206,.54,.481,ochre)
        box(s*1.073,1.543,.515,.202,.543,.059,steel)
        box(s*1.052,3.086,.893,.143,.364,.247,ochre)
        for i in range(10):
            def arch(j,r):return (1.125*s,2.35+r*cos(pi*j/10),.48+r*sin(pi*j/10))
            face([arch(i,.513),arch(i,.586),arch(i+1,.586),arch(i+1,.513)],tire,(s,0,0))
            face([arch(i,.586),arch(i+1,.586),(.849*s,*arch(i+1,.586)[1:]),(.849*s,*arch(i,.586)[1:])],steel,(0,cos(pi*(i+.5)/10),sin(pi*(i+.5)/10)))
def chassis():
    box(0,-.01,.908,1.43,6.44,.616,steel)
    box(0,-3.352,.592,2.219,.196,.137,steel)
    for s in [-1,1]:
        end(-3.451,s*.89,.59,.313,.105,stop)
        for y in [-1.98,2.35]:wheel(s,y)
        if near:
            end(-3.452,s*1.003,.59,.082,.105,amber)
            box(s*.65,-3.182,.817,.078,.076,.678,steel)
            box(s*.87,-1.98,1.082,.566,1.165,.085,steel)
            box(s*.885,-2.558,.647,.521,.04,.824,tire)
            box(s*.854,1.799,.504,.453,.04,.616,tire)
            box(s*.85,-.268,.757,.459,1.774,.563,rim if s==1 else grey,.08)
            for y in [-.805,.267]:box(s*.852,y,.756,.49,.076,.585,steel,.065)
            box(s*.88,-1.117,1.163,.123,4.472,.109,grey)
for near in [True,False]:
    verts,faces,paints=[],[],[]
    cargo()
    cab()
    chassis()
    name='near' if near else 'far'
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    for mat in materials:mesh.materials.append(mat)
    uv=mesh.uv_layers.new(name='Эмаль')
    for f,c in zip(mesh.polygons,paints):
        f.material_index=int(c==glass)
        for j in f.loop_indices:uv.data[j].uv=((c%4+.5)/4,(c//4%4+.5)/4)
    mesh.update()
    obj=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    bpy.context.view_layer.update()
    print('TRUCK',name,tuple(obj.dimensions),sum(len(f.vertices)-2 for f in mesh.polygons))
    bpy.ops.export_scene.gltf(filepath=os.path.abspath('game/'+name+'.glb'),export_format='GLB',export_yup=True)
    bpy.data.objects.remove(obj,do_unlink=True)
