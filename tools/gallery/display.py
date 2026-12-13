"""Сборка собственной выставочной модели. Запуск через python display.py [путь.glb]."""
import json
from pathlib import Path
import struct
import sys

import numpy as np

from livery import RECT, SIZE, atlas

sin, cos, pi = np.sin, np.cos, np.pi
step = np.linspace
parts = {}
paints = {
    'Paint': ('ecf0ef', .462, .264),
    'Pearl': ('d5e3e6', .33, .28),
    'Slate': ('415d76', .39, .24),
    'Ink': ('142332', .6, .18),
    'Dark': ('0c1822', .84, .06),
    'Rubber': ('20242b', .85, .0),
    'Silver': ('a0afb7', .32, .69),
    'Graphite': ('53606c', .37, .72),
    'Seat': ('47525b', .81, .0),
    'Glass': ('1c3547', .128, .27),
}


def point(x, y, z):
    return np.stack(np.broadcast_arrays(x, y, z), -1)


def norm(q):
    return q / np.maximum(1e-12, np.linalg.norm(q, axis=-1, keepdims=True))


def mix(a, b, t):
    return a + (b-a)*t


def smooth(a, b, t):
    k = np.clip((t-a)/(b-a), 0, 1)
    return k*k*(3-2*k)


def profile(rows, t):
    # Кубические сечения без выбросов за заданный контур.
    x = np.array(rows)[:, 0]
    p = np.array(rows)[:, 1:]
    dz = np.diff(x)
    slope = np.diff(p, axis=0) / dz[:, None]
    a, b = slope[:-1], slope[1:]
    den = np.where(a*b > 0, a+b, 1)
    deriv = np.vstack([slope[0], np.where(a*b > 0, 2*a*b/den, 0), slope[-1]])
    i = np.clip(np.searchsorted(x, t)-1, 0, len(x)-2)
    h = dz[i][..., None]
    k = np.clip((t-x[i])[..., None]/h, 0, 1)
    y = mix(p[i], p[i+1], k*k*(3-2*k)) + k*(1-k)*h*((1-k)*deriv[i] - k*deriv[i+1])
    return np.moveaxis(y, -1, 0)


def patch(q, mat='Paint', *, tile=None, u=0, v=0, ao=1., flip=False, loop=False, start=None, end=None):
    # Контроль ориентации и общие вершины соседних четырёхугольников.
    h, w = q.shape[:2]
    du, dv = np.gradient(q, axis=(0, 1))
    if loop:
        dv[:, 0] = dv[:, -1] = q[:, 1]-q[:, -2]
    if tile == 'body':
        dv[:, [0,-1], 1] = 0
    ns = norm(np.cross(du, dv))
    if flip:
        ns *= -1
    if tile:
        x, y, a, b = RECT[tile]
        u = mix(x, a, u)/SIZE[0]
        v = mix(y, b, v)/SIZE[1]
    col = np.broadcast_to(ao, (h, w))
    vertices = np.concatenate([q, ns, point(u, v, col)], -1).reshape(-1, 9)
    tri = np.array([[0,w,w+1], [0,w+1,1]])
    faces = (np.arange(h*w).reshape(h,w)[:-1,:-1].reshape(-1,1,1)+tri).reshape(-1,3)
    # У полюса одно общее острие. Тонкое кольцо схлопывается при сжатии
    # координат и повторном округлении в Mesh.get_faces().
    if start is not None or end is not None:
        for base, axis in [(0,start), ((h-1)*w,end)]:
            if axis is None:
                continue
            assert np.allclose(vertices[base:base+w,:3],vertices[base,:3])
            vertices[base,3:6] = axis
            vertices[base,6:] = vertices[base:base+w,6:].mean(0)
            faces[(faces>=base)&(faces<base+w)] = base
        keep = np.all(np.diff(np.sort(faces, axis=1),axis=1)>0,axis=1)
        used, ids = np.unique(faces[keep],return_inverse=True)
        vertices, faces = vertices[used], ids.reshape(-1,3)
    parts.setdefault(mat, []).append((vertices, faces[:, ::-1] if flip else faces))


def turn(origin, axis, curve, mat, count=24, tile=None):
    # Декоративные кольца и скруглённые ободки.
    direction = norm(np.array(axis, dtype=float))
    up = [1,0,0] if abs(direction[1]) > .9 else [0,1,0]
    a = norm(np.cross(direction, up))
    b = np.cross(a, direction)
    angle = step(0, 2*pi, count+1)[None, :, None]
    path = np.array(curve)
    points = np.array(origin) + direction*path[:, 0, None, None]
    q = points + path[:, 1, None, None]*(cos(angle)*a+sin(angle)*b)
    patch(q, mat, loop=True, tile=tile, u=angle[..., 0]/(2*pi), v=step(0,1,len(curve))[:,None],
          ao=path[:, 2, None] if path.shape[1] > 2 else 1,
          start=-direction if path[0,1]==0 else None, end=direction if path[-1,1]==0 else None)


def rod(p, q, r, mat, end=None, count=12):
    d = np.subtract(q,p)
    length = np.linalg.norm(d)
    out = r if end is None else end
    turn(p,d,[(0,0),(0,r),(.011,r),(length-.011,out),(length,out),(length,0)],mat,count)


def stroke(path, r, mat, count=8):
    tangent = norm(np.gradient(path,axis=0))
    a = norm(np.cross(tangent, [0,0,1] if abs(tangent[0,2]) < .75 else [0,1,0]))
    b = np.cross(a, tangent)
    t = step(0, 2*pi, count+1)[None,:,None]
    patch(path[:,None,:]+r*(cos(t)*a[:,None,:]+sin(t)*b[:,None,:]), mat, loop=True)


def shade(pts, faces):
    # Мягкие тени на стыках. Из разных точек сферы проецируем свою
    # геометрию на сетку и усредняем долю закрытого неба в вершинах.
    p, n = pts[:,:3], pts[:,3:6]
    density = 245/np.linalg.norm(p,axis=1).max()
    a, b, c = p[faces].transpose(1,0,2)
    areas = np.cumsum(np.linalg.norm(np.cross(b-a,c-a),axis=1))
    i = np.arange(460000)
    ids = np.searchsorted(areas,(i+.5)*areas[-1]/len(i))
    u = np.sqrt((i*.75487766625 % 1)[:,None])
    v = (i*.569840291 % 1)[:,None]
    samples = np.vstack([p,mix(a[ids],mix(b[ids],c[ids],v),u)]).astype('f4')
    shadows = np.zeros(len(p))
    steps = 96
    for j in range(steps):
        t = j*2.3999632
        h = 1-(2*j+1)/steps
        r = np.sqrt(1-h*h)
        ray = np.array([r*cos(t),h,r*sin(t)])
        right = np.array([-sin(t),0,cos(t)])
        mat = np.array([right,np.cross(ray,right),ray],dtype='f4')
        x,y,z = np.einsum('ad,bd->ab',mat,samples)
        pix = (x*density+256).astype(int)+512*(y*density+256).astype(int)
        depth = np.full(512*512,-99,dtype='f4')
        np.maximum.at(depth,pix,z)
        gap = depth[pix[:len(p)]]-z[:len(p)]
        facing = np.maximum(0, n@ray)
        shadows += (gap>.062-.032*facing)*facing/(1.+.14*gap*gap)
    light = np.clip(1.-3.69*shadows/steps,.29,1)
    edges = np.vstack([faces,faces[:,::-1]])
    src = edges.ravel()
    dst = np.roll(edges,1,axis=1).ravel()
    for _ in range(2):
        light = .62*light+.38*np.bincount(dst,light[src])/np.bincount(dst)
    pts[:,8] *= light


def bake():
    objects = [item for key, group in parts.items() if key!='Glass' for item in group]
    offsets = np.cumsum([0]+[len(v) for v, _ in objects[:-1]])
    pts = np.vstack([v for v,_ in objects])
    faces = np.vstack([f+k for (_,f),k in zip(objects,offsets)])
    shade(pts, faces)
    for (v,_),start in zip(objects,offsets):
        v[:,8] = pts[start:start+len(v),8]


def export(path):
    raw = bytearray()
    gltf = dict(asset={'version':'2.0','generator':'Стриж · собственная статическая модель'},
                scenes=[{'nodes':[0]}], scene=0, nodes=[{'mesh':0, 'name':'Display'}],
                meshes=[{'primitives':[]}], materials=[], bufferViews=[], accessors=[])

    def block(data):
        raw.extend(b'\0'*(-len(raw) % 4))
        gltf['bufferViews'].append(dict(buffer=0, byteOffset=len(raw), byteLength=len(data)))
        raw.extend(data)
        return len(gltf['bufferViews'])-1

    def array(data, kind=5126, **extra):
        fmt = {5126:'<f4',5123:'<u2',5125:'<u4',5121:'u1'}[kind]
        size = data.shape[-1] if data.ndim > 1 else 1
        gltf['accessors'].append(dict(bufferView=block(data.astype(fmt).tobytes()), componentType=kind,
                                      count=len(data), type='SCALAR' if size==1 else f'VEC{size}', **extra))
        return len(gltf['accessors'])-1

    gltf['images'] = [dict(bufferView=block(atlas()), mimeType='image/png', name='Livery')]
    gltf['textures'] = [dict(source=0)]
    tris = verts = 0
    for key, sub in parts.items():
        hex_color, roughness, metallic = paints[key]
        rgb = (np.array(list(bytes.fromhex(hex_color)))/255)**2.2
        color = [*rgb, .69 if key == 'Glass' else 1.]
        pbr = dict(baseColorFactor=color, roughnessFactor=roughness, metallicFactor=metallic)
        material = dict(name=key, pbrMetallicRoughness=pbr)
        if key == 'Glass':
            material.update(alphaMode='BLEND')
        if key == 'Paint':
            pbr['baseColorTexture'] = dict(index=0)
        pts = np.vstack([v for v, _ in sub])
        offsets = np.cumsum([0]+[len(v) for v, _ in sub[:-1]])
        indices = np.vstack([faces+n for (_, faces), n in zip(sub, offsets)])
        # Запас по краям кадра при повороте в галерее.
        pos = (pts[:,:3]*.92).astype('<f4')
        assert np.isfinite(pts).all() and np.allclose(np.linalg.norm(pts[:,3:6],axis=1), 1)
        attrs = dict(POSITION=array(pos, min=pos.min(0).tolist(), max=pos.max(0).tolist()),
                     NORMAL=array(pts[:,3:6]))
        if key == 'Paint':
            attrs['TEXCOORD_0'] = array(np.rint(pts[:,6:8]*65535),5123,normalized=True)
        if pts[:,8].min() < 1:
            shade = np.clip(pts[:,8:9]*255,0,255)
            rgba = np.column_stack([np.repeat(shade,3,1),np.full(len(pts),255)])
            attrs['COLOR_0'] = array(rgba,5121,normalized=True)
        prim = dict(attributes=attrs, indices=array(indices.ravel(),5123 if len(pts)<65536 else 5125),
                    material=len(gltf['materials']))
        gltf['materials'].append(material)
        gltf['meshes'][0]['primitives'].append(prim)
        tris += len(indices)
        verts += len(pts)
    raw.extend(b'\0'*(-len(raw) % 4))
    gltf['buffers'] = [dict(byteLength=len(raw))]
    header = json.dumps(gltf, separators=(',',':')).encode()
    header += b' '*(-len(header)%4)
    blob = struct.pack('<4s4I', b'glTF', 2, 28+len(header)+len(raw), len(header), 0x4e4f534a)
    path.write_bytes(blob+header+struct.pack('<I4s',len(raw),b'BIN\0')+raw)
    print(path.name, verts, 'вершин,', tris, 'треугольников,', path.stat().st_size, 'байт')



# Рисунок силуэта задан сечениями в координатах витрины. Плоскость пола — Y=0.
BODY = [
    (-8.95,0,1.69,1.69,1.69), (-8.81,.11,1.70,1.81,1.59),
    (-8.35,.24,1.75,2.01,1.531), (-7.48,.395,1.84,2.248,1.464),
    (-6.7,.483,1.933,2.39,1.46), (-6.1,.518,1.984,2.464,1.464),
    (-5.18,.587,2.047,2.562,1.482), (-4.3,.71,2.116,2.705,1.497),
    (-3.72,.868,2.138,2.792,1.523), (-3.36,1.023,2.135,2.856,1.552),
    (-2.45,1.269,2.104,2.728,1.587), (-1.45,1.492,2.052,2.525,1.552),
    (.12,1.69,2.015,2.36,1.486), (1.52,1.796,1.975,2.274,1.477),
    (3.44,1.777,1.948,2.21,1.514), (4.6,1.641,1.924,2.161,1.566),
    (5.54,1.288,1.909,2.116,1.625), (6.26,.56,1.899,2.087,1.679),
    (6.97,.289,1.89,2.055,1.717), (7.84,.236,1.884,2.036,1.737),
    (8.47,.194,1.875,2.017,1.758), (8.76,.128,1.874,1.984,1.792),
    (8.96,0,1.88,1.88,1.88)
]
BUBBLE = [
    (-6.65,.033,2.375), (-6.37,.245,2.554), (-5.84,.362,2.869),
    (-5.05,.412,3.094), (-4.35,.441,3.184), (-3.91,.425,3.175),
    (-3.58,.392,3.109), (-3.25,.334,2.973), (-3.00,.22,2.858), (-2.87,.04,2.762)
]


def crown(z, x):
    w, mid, top, _ = profile(BODY,z)
    spine = smooth(-5.53,-2.4,z)*smooth(6.7,3.4,z)
    curve = np.sqrt(np.maximum(0,1-(x/np.maximum(w,1e-8))**2))
    return mid+(top-mid)*curve*(1-(1-np.exp(-3*x**2))*.61*spine)


def hull():
    z = np.r_[step(-8.95,-6.65,15)[:-1],step(-6.65,-2.87,55)[:-1],step(-2.87,8.96,71)][:,None]
    a = np.r_[step(0,.9,19)[:-1],step(.9,pi/2,7)[:-1],step(pi/2,pi,16)][None,:]
    w, mid, _, bottom = profile(BODY,z)
    x = w*sin(a)
    roof = crown(z,x)
    width, _ = profile(BUBBLE,z)
    edge = crown(z,width)
    # Небольшое углубление под фонарём.
    well = smooth(-6.54,-5.89,z)*smooth(-3.01,-3.62,z)*smooth(.916,.60,x/width)
    roof = mix(roof,edge-.092,well)
    y = np.where(a<=pi/2,roof,mid+(mid-bottom)*cos(a))
    y += .399*smooth(-2.55,-1.38,z)*smooth(.66,-.62,z)*smooth(.171,.73,x)*np.maximum(0,-cos(a))
    ao = 1-.3*smooth(-6.61,-6.1,z)*smooth(-2.8,-3.17,z)*np.exp(-7*abs(x-width))*(a<1.49)
    ao -= .125*smooth(-2.95,-.6,z)*smooth(7.,4.85,z)*smooth(.3,.92,x)
    ao -= .165*smooth(1.28,1.87,a)
    for side in [-1,1]:
        patch(point(x*side,y,z),tile='body',u=(z+8.95)/17.91,v=a/pi,flip=side<0,ao=ao,
              start=(0,0,-1),end=(0,0,1))


def canopy():
    def glass(z, a, pad=0.):
        width, top = profile(BUBBLE,z)
        edge = crown(z,width)-.021
        return point((width+pad)*sin(a),edge+(top-edge+pad)*cos(a),z)
    z = step(-6.65,-2.87,55)[:,None]
    a = step(-pi/2,pi/2,29)[None,:]
    patch(glass(z,a), 'Glass')
    width,_ = profile(BUBBLE,z)
    x = step(-1,1,13)[None,:]
    patch(point(width*x,crown(z,width)-.039+.093*x*x-.083*abs(x)**6,z),'Ink')
    fade = smooth(-6.72,-6.255,z)*smooth(-2.82,-3.275,z)
    for side in [-1,1]:
        rim = glass(z,side*pi/2)[:,0]
        t = step(0,1,8)[None,:]
        xx = width+fade*(.119*t-.008)
        yy = crown(z,xx)+fade*(.022*cos(t*pi)-.004)
        patch(point(side*xx,yy,z),'Slate',flip=side<0)
        stroke(rim,.036*fade[:,:,None],'Ink')
        stroke(rim+[0,.022,0],.011*fade[:,:,None],'Silver')
    for center, half, bow in [(-6.517,.125,.036),(-5.68,.048,.115),(-4.512,.041,.071),
                              (-3.365,.048,-.044),(-3.004,.126,-.026)]:
        arc = center+bow*cos(a)
        t = step(-half,half,4)[:,None]
        patch(glass(arc+t,a,.012),'Ink')
        patch(glass(arc+t*.71,a,.018),'Slate')
    # Два мягких силуэта под стеклом без внутреннего оборудования.
    def cushion(cx,z,low,high,rx,rz,mat):
        k = np.array([0,.14,.68,.88,.967,.992,1.])[:,None]
        r = np.array([.70,.97,1,.94,.85,.59,0])[:,None]
        t = step(0,2*pi,19)[None,:]
        x = np.sign(cos(t))*abs(cos(t))**.56*r*rx
        p = np.sign(sin(t))*abs(sin(t))**.54*r*rz+z+k*(high-low)*.195
        patch(point(cx+x,mix(low,high,k),p),mat,loop=True,ao=.75+.25*k,end=(0,1,0))
    for s,h in [(-5.071,2.948),(-3.934,3.048)]:
        cushion(0,s,2.245,h-.098,.267,.171,'Ink')
        cushion(0,s+.092,h-.166,h,.148,.092,'Seat')
        for side in [-1,1]:
            cushion(side*.188,s-.065,h-.399,h-.132,.057,.065,'Seat')
        cushion(0,s-.448,h-.63,h-.324,.27,.117,'Ink')


def planes(s, kind, rows, thickness, center):
    # Сужение, скруглённая кромка и неглубокий изгиб формируются одновременно.
    tx = np.array([0,.004,.013,.038,.105,.198,.309,.456,.602,.745,.867,.952,.983,.997,1.])[:,None]
    x = step(rows[0][0],rows[-1][0],23)[None,:]
    span = (x-x.min())/(x.max()-x.min())
    near, far = profile(rows,x)
    z = mix(near,far,tx)
    curve = ((tx+.0005)**.45*(1.001-tx)**.74)*2.2
    edge = smooth(.97,1,span)
    thick = thickness*(1-.728*span)*(1-.72*edge)*curve
    y = center-.086*span+.03*(.5-tx)+thickness*.17*sin(pi*tx)
    ao = 1-.278*np.exp(-span*11)
    for up in [1,-1]:
        patch(point(x*s,y+up*thick,z),tile=kind if up==1 else 'blue',u=tx,v=span,
              flip=s*up<0,ao=ao*(1 if up>0 else .872))
    side = np.array([1,-1])[None,:]
    patch(point(s*x[0,-1],y[:,-1:]+thick[:,-1:]*side,z[:,-1:]),'Slate',flip=s<0)
    for j in [0,-1]:
        up = side.T
        patch(point(s*x,y[j]+thick[j]*up,z[j]),'Slate',flip=(j==0)!=(s<0))


def wings(s):
    planes(s,'wing',[(.895,-1.874,3.58),(1.632,-1.306,3.739),(2.43,-.544,3.916),
                     (5.86,3.033,4.906),(6.13,3.354,5.013),(6.23,3.55,4.944)],.171,2.004)
    planes(s,'chine',[(.62,-4.009,-1.22),(1.18,-3.11,-1.13),(2.12,-1.979,-1.18),
                      (2.253,-1.769,-1.17)],.086,2.105)
    planes(s,'tail',[(1.371,4.51,6.64),(1.665,4.84,7.33),(2.29,5.48,7.628),
                     (3.681,6.85,7.868),(4.031,7.082,7.476),(4.126,7.173,7.364)],.127,1.83)


def fin(s):
    # Плавное расширение у основания.
    rows = [(1.966,2.47,6.011),(2.16,3.122,6.31),(2.398,3.753,6.741),
            (4.324,5.489,7.094),(4.561,5.728,7.08),(4.652,5.922,6.978)]
    tx = np.array([0,.008,.032,.127,.25,.48,.661,.84,.96,.998,1])[:,None]
    y = step(rows[0][0],rows[-1][0],27)[None,:]
    near, far = profile(rows,y)
    span = (y-y.min())/(y.max()-y.min())
    z = mix(near,far,tx)
    x = 1.389+.164*span-.068*tx
    r = (.033+.09*(1-span)**1.5+.23*np.exp(-15*span))*(.094+np.sqrt(tx)*(1-tx)*2.4)
    shade = .61+.39*smooth(.04,.25,span)
    for sign in [-1,1]:
        patch(point((x+sign*r)*s,y,z), tile='fin',u=tx,v=1-span,flip=sign*s>0,ao=shade)
    sign = np.array([1,-1])[None,:]
    patch(point(s*(x[:,-1:]+sign*r[:,-1:]),y[:,-1:],z[:,-1:]),'Pearl',flip=s>0)
    for j in [0,-1]:
        patch(point(s*(x[j]+sign.T*r[j]),y,z[j]),'Slate',flip=(s>0)!=(j==0))



def side_volumes(s):
    rows = [(-1.115,.969,1.548,.483,.468),(-.604,.99,1.521,.51,.504),
            (.61,1.101,1.546,.586,.535),(2.337,1.072,1.58,.598,.598),
            (3.814,1.023,1.663,.613,.607),(5.141,.987,1.731,.571,.579),
            (6.305,.967,1.752,.536,.557),(6.564,.965,1.757,.535,.535)]
    t = step(0,1,46)[:,None]
    z = mix(rows[0][0],rows[-1][0],t)
    x, mid, w, h = profile(rows,z)
    a = step(-pi,pi,37)[None,:]

    def ring(z,x,y,w,h,r,power):
        def curve(f):
            return np.sign(f)*abs(f)**power
        return point(s*(x+w*r*curve(sin(a))),y+h*r*curve(cos(a)),z)

    rounding = .55+.45*smooth(-1.115,3.4,z)
    slope = -.234*cos(a)
    q = ring(z+slope*smooth(.22,0,t),x,mid,w,h,1,rounding)
    ao = .79+.21*smooth(1.04,1.52,abs(q[...,0]))
    ao *= 1-.17*np.exp(-((q[...,1]-1.98)/.17)**2)*smooth(.88,.65,t)
    patch(q,tile='side',u=t,v=abs(a)/pi,flip=s<0,loop=True,ao=ao)
    for values, mat in [
        ([(0,1),(-.024,.985),(-.027,.923),(-.006,.876)],'Slate'),
        ([(-.006,.876),(.023,.814),(.061,.713)],'Graphite'),
        ([(.061,.713),(.183,.54),(.205,0)],'Dark')]:
        dz,r = np.array(values).T[:,:,None]
        front = ring(z[0]+slope*r+dz,x[0],mid[0],w[0],h[0],r,.55)
        patch(front,mat,flip=s>0,loop=True,end=(0,0,-1) if values[-1][1]==0 else None)
    base = [s*.965,1.757,6.564]
    for curve,mat in [
        ([(0,.535),(.054,.55),(.192,.54)],'Graphite'),
        ([(.192,.54),(.299,.527),(.883,.49),(1.132,.426)],'Paint'),
        ([(1.132,.426),(1.163,.42),(1.163,.387),(1.145,.372)],'Silver'),
        ([(1.145,.372,.67),(.939,.377,.49),(.84,.314,.19)],'Graphite'),
        ([(.84,.314,.29),(.834,.182,.16),(.831,0,.1)],'Dark')]:
        turn(base,[0,0,1],curve,mat,56,'rim' if mat=='Paint' else None)


def wheel(x,z,r,width):
    center = [x,r,z]
    # Мягкий край шины и светлый внутренний обод.
    tire = [(0,1),(.082,1),(.123,.974),(.157,1),(.328,.994),
            (.402,.973),(.477,.929),(.5,.827),(.48,.676),(.424,.55)]
    tire = [(-i,j) for i,j in tire[:0:-1]]+tire
    turn(center,[1,0,0],[(u*width,v*r) for u,v in tire],'Rubber',32)
    for sign in [1,-1]:
        axis = [sign,0,0]
        for profile,mat in [
            ([(.383,.582),(.459,.552),(.456,.49),(.376,.452)],'Silver'),
            ([(.376,.452),(.313,.387),(.314,.21)],'Slate'),
            ([(.314,.21),(.423,.225),(.465,.19),(.484,0)],'Silver')]:
            turn(center,axis,[(u*width,v*r) for u,v in profile],mat,32)
        turn(center,axis,[(.434*width,.157*r),(.495*width,.152*r),(.517*width,0)],'Ink',20)
        for t in step(0,2*pi,9)[:-1]:
            center2 = [x+sign*.28*width,r+.337*r*cos(t),z+.337*r*sin(t)]
            turn(center2,axis,[(0,r*.071),(.085*width,r*.057),(.097*width,0)],'Graphite',8)


def stand():
    for s in [-1,1]:
        wheel(s*1.617,2.117,.405,.271)
        wheel(s*.115,-4.019,.257,.133)
        axis = [s*1.432,.405,2.117]
        rod(axis,[s*1.62,.405,2.117],.082,'Graphite')
        rod(axis,[s*1.364,1.473,2.33],.098,'Silver',.141)
        rod([s*1.416,.65,2.166],[s*1.386,1.14,2.26],.121,'Pearl',.143)
        rod([s*1.4,.974,2.22],[s*.838,1.454,2.26],.051,'Graphite',.08)
        turn(axis,[-s*.068,1.068,.213],[(.09,.099),(.129,.152),(.19,.156),(.212,.102)],'Graphite')
        turn(axis,[-s*.068,1.068,.213],[(.599,.123),(.61,.153),(.765,.178),(.824,.13)],'Slate')
        rod([s*.12,.258,-4.019],[s*.05,.267,-4.019],.065,'Graphite')
    rod([0,.267,-4.019],[0,1.644,-4.277],.067,'Silver',.087)
    rod([0,.61,-4.08],[0,1.023,-4.162],.089,'Pearl',.109)
    for y,rad in [(.137,.098),(.702,.127),(.934,.155)]:
        turn([0,.267,-4.019],[0,1.377,-.258],[(y,.068),(y+.017,rad),(y+.071,rad),(y+.091,.075)],'Graphite')
    rod([0,.986,-4.161],[0,1.552,-3.285],.043,'Slate',.068)


if __name__ == '__main__':
    hull()
    canopy()
    for s in [-1,1]:
        wings(s)
        fin(s)
        side_volumes(s)
    stand()
    bake()
    export(Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).with_name('display.glb'))
