# Разовый скрипт: извлекает Т-55 из FBX-пака Strike Fighters в assets/opfor/t-55.glb (текстуры запечены).
import math
import struct

class FbxNode:
    __slots__ = ("name", "props", "children")
    def __init__(self, name, props):
        self.name = name
        self.props = props
        self.children = []

def read_fbx(path):
    data = open(path, "rb").read()
    assert data[:23] == b"Kaydara FBX Binary  \x00\x1a\x00", data[:23]
    ver = struct.unpack_from("<I", data, 23)[0]
    long_fmt = ver >= 7500
    pos = 27

    def parse_node(pos, depth=0):
        if long_fmt:
            end, nprops, plen = struct.unpack_from("<QQQ", data, pos)
            pos += 24
        else:
            end, nprops, plen = struct.unpack_from("<III", data, pos)
            pos += 12
        nlen = data[pos]; pos += 1
        name = data[pos:pos+nlen].decode("utf-8", "replace"); pos += nlen
        props = []
        for _ in range(nprops):
            pos, p = parse_prop(pos)
            props.append(p)
        node = FbxNode(name, props)
        if pos < end:
            while pos < end - 1:
                pos, child = parse_node(pos, depth+1)
                node.children.append(child)
            pos = end  # skip the 13-byte null terminator region
        return pos, node

    def parse_prop(pos):
        t = data[pos]; pos += 1
        if t == b"Y"[0]: return pos+2, struct.unpack_from("<h", data, pos)[0]
        if t == b"C"[0]: return pos+1, data[pos] != 0
        if t == b"I"[0]: return pos+4, struct.unpack_from("<i", data, pos)[0]
        if t == b"F"[0]: return pos+4, struct.unpack_from("<f", data, pos)[0]
        if t == b"D"[0]: return pos+8, struct.unpack_from("<d", data, pos)[0]
        if t == b"L"[0]: return pos+8, struct.unpack_from("<q", data, pos)[0]
        if t in (b"f"[0], b"d"[0], b"l"[0], b"i"[0], b"b"[0]):
            fmt = {b"f"[0]:"f", b"d"[0]:"d", b"l"[0]:"q", b"i"[0]:"i", b"b"[0]:"b"}[t]
            esize = {"f":4,"d":8,"q":8,"i":4,"b":1}[fmt]
            alen, enc, clen = struct.unpack_from("<III", data, pos); pos += 12
            raw = data[pos:pos+clen]; pos += clen
            if enc:
                import zlib
                raw = zlib.decompress(raw)
            return pos, list(struct.unpack("<%d%s" % (alen, fmt), raw))
        if t == b"S"[0] or t == b"R"[0]:
            n = struct.unpack_from("<I", data, pos)[0]; pos += 4
            v = data[pos:pos+n]; pos += n
            return pos, v.decode("utf-8", "replace") if t == b"S"[0] else v
        raise ValueError("unknown prop type %r at %d" % (chr(t), pos-1))

    root = FbxNode("__root__", [])
    while pos < len(data) - 12:
        # null-block terminator check
        if data[pos:pos+(16 if long_fmt else 13)] == b"\x00" * (16 if long_fmt else 13):
            break
        pos, node = parse_node(pos)
        root.children.append(node)
    return ver, root

def find(node, name, out=None):
    if out is None: out = []
    for c in node.children:
        if c.name == name: out.append(c)
        find(c, name, out)
    return out

def find_all(node, names):
    out = []
    def rec(n):
        for c in n.children:
            if c.name in names: out.append(c)
            rec(c)
    rec(node)
    return out

def props70(node):
    d = {}
    for p in node.children:
        if p.name == "P" and len(p.props) >= 4:
            d[p.props[0]] = p.props[3] if len(p.props) > 3 else p.props[1:]
    return d


import sys
from pathlib import Path
from collections import defaultdict
from pygltflib import GLTF2, Scene, Node, Mesh, Primitive, Material, PbrMetallicRoughness, Texture, TextureInfo, Image, Sampler, BufferView
import struct

REPO = Path(__file__).resolve().parent.parent
PACK = REPO / "assets/opfor/strike-fighters-tanks-pack/source/sf_tanks_pack"
FBX = str(PACK / "sf_tanks_pack.fbx")
TEXDIR = str(PACK)
OUT = str(REPO / "assets/opfor/t-55.glb")
T55 = 917924020

SCALE = 9.6
GROUND_Y = 0.1543874740600586 * SCALE

ver, root = read_fbx(FBX)
objs = find(root, "Objects")[0]
models = {c.props[0]: c for c in objs.children if c.name == "Model"}
geoms = {c.props[0]: c for c in objs.children if c.name == "Geometry"}
conns = find(root, "Connections")[0]
link = defaultdict(list)
for rel in conns.children:
    p = rel.props
    if len(p) >= 3 and p[0] == "OO":
        link[p[2]].append(p[1])

turret_model = link[T55][0]
barrel_model = [u for u in link[turret_model] if u in models][0]
g_hull = [u for u in link[T55] if u in geoms][0]
g_turret = [u for u in link[turret_model] if u in geoms][0]
g_barrel = [u for u in link[barrel_model] if u in geoms][0]

def real(i):
    return ~i if i < 0 else i

def extract(gid):
    g = geoms[gid]
    parts = {c.name: c for c in g.children}
    v = parts["Vertices"].props[0]
    pos = [tuple(v[i:i+3]) for i in range(0, len(v), 3)]
    pvi = parts["PolygonVertexIndex"].props[0]

    def elem(name):
        for c in g.children:
            if c.name == name:
                d = {}
                for x in c.children:
                    if x.name and x.props:
                        d[x.name] = x.props[0] if len(x.props) == 1 else x.props
                return d
        return None

    nrm = elem("LayerElementNormal")
    uvl = elem("LayerElementUV")
    msel = elem("LayerElementMaterial")
    N = nrm["Normals"]
    Nidx = nrm.get("NormalsIndex")
    U = uvl["UV"]
    Uidx = uvl.get("UVIndex")
    M = msel["Materials"] if msel else None
    normals = [tuple(N[i:i+3]) for i in range(0, len(N), 3)]
    uvs = [tuple(U[i:i+2]) for i in range(0, len(U), 2)]
    tris = []
    poly_start = 0
    mi = 0
    for i, enc in enumerate(pvi):
        if enc < 0:
            m = (M[0] if M and len(M) == 1 else M[mi]) if M else 0
            mi += 1
            n_poly = i - poly_start + 1
            idxs = [real(x) for x in pvi[poly_start:i+1]]

            def corner(k):
                vi = idxs[k]
                ci = poly_start + k
                ni = vi if Nidx is None else Nidx[ci]
                ui = vi if Uidx is None else Uidx[ci]
                return (vi, ni, ui)

            for k in range(1, n_poly - 1):
                a, b, c = (pos[idxs[j]] for j in (0, k, k + 1))
                ux, uy, uz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
                vx, vy, vz = c[0] - a[0], c[1] - a[1], c[2] - a[2]
                if abs(uy * vz - uz * vy) + abs(uz * vx - ux * vz) + abs(ux * vy - uy * vx) < 1e-9:
                    continue
                tris.append((m, corner(0), corner(k), corner(k + 1)))
            poly_start = i + 1
    return pos, normals, uvs, tris

pos_h, nrm_h, uv_h, tris_h = extract(g_hull)
pos_t, nrm_t, uv_t, tris_t = extract(g_turret)
pos_b, nrm_b, uv_b, tris_b = extract(g_barrel)
print("tris hull/turret/barrel:", len(tris_h), len(tris_t), len(tris_b))

def xf(p):
    return (-SCALE * p[0], SCALE * p[1] + GROUND_Y, -SCALE * p[2])

def smooth_normals(pos, tris):
    acc = defaultdict(lambda: [0.0, 0.0, 0.0])
    for tri in tris:
        a, b, c = (pos[t[0]] for t in tri[1:])
        ux, uy, uz = b[0] - a[0], b[1] - a[1], b[2] - a[2]
        vx, vy, vz = c[0] - a[0], c[1] - a[1], c[2] - a[2]
        nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
        for t in tri[1:]:
            e = acc[pos[t[0]]]
            e[0] += nx
            e[1] += ny
            e[2] += nz
    out = {}
    for k, v in acc.items():
        L = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]) or 1.0
        out[k] = (-v[0] / L, v[1] / L, -v[2] / L)
    return out

from pygltflib import Buffer
gltf = GLTF2()
gltf.buffers = [Buffer(byteLength=0)]
gltf.asset.version = "2.0"
gltf.asset.generator = "sf_tanks_pack T-55 extractor"
gltf.scene = 0
gltf.scenes = [Scene(nodes=[0])]
gltf.samplers = [Sampler(wrapS=10497, wrapT=10497)]

bin_chunks = []
cursor = 0
def add_view(data, target=None):
    global cursor
    pad = (-cursor) % 4
    if pad:
        bin_chunks.append(b"\x00" * pad)
        cursor += pad
    bin_chunks.append(data)
    bv = BufferView(buffer=0, byteOffset=cursor, byteLength=len(data))
    if target is not None:
        bv.target = target
    gltf.bufferViews.append(bv)
    idx = len(gltf.bufferViews) - 1
    cursor += len(data)
    pad = (-cursor) % 4
    if pad:
        bin_chunks.append(b"\x00" * pad)
        cursor += pad
    return idx

for name, path in (("t55_hull", TEXDIR + "/t55-2.png"), ("t55_turret", TEXDIR + "/t55-1.png")):
    data = open(path, "rb").read()
    gltf.images.append(Image(mimeType="image/png", bufferView=add_view(data)))
gltf.textures = [Texture(sampler=0, source=0), Texture(sampler=0, source=1)]

def make_mat(name, tex):
    m = Material(name=name, doubleSided=True)
    m.pbrMetallicRoughness = PbrMetallicRoughness(metallicFactor=0.0, roughnessFactor=0.9)
    m.pbrMetallicRoughness.baseColorTexture = TextureInfo(index=tex)
    return m

mat_hull = make_mat("t55_hull", 0)
mat_dull = make_mat("t55_hull_dull", 0)
mat_turret = make_mat("t55_turret", 1)
gltf.materials = [mat_hull, mat_dull, mat_turret]

gltf.accessors = []

def prim(pos, uvs, tris, mat_map):
    snorm = smooth_normals(pos, tris)
    groups = defaultdict(list)
    for tri in tris:
        groups[tri[0]].append(tri)
    out = []
    for m, tris_m in sorted(groups.items()):
        table = {}
        P, Nn, Uu, idxs = [], [], [], []
        for _, a, b, c in tris_m:
            for (vi, ni, ui) in (a, b, c):
                key = (vi, ni, ui)
                if key not in table:
                    table[key] = len(P) // 3
                    q = xf(pos[vi])
                    P += [q[0], q[1], q[2]]
                    Nn += list(snorm[pos[vi]])
                    Uu += [uvs[ui][0], 1.0 - uvs[ui][1]]
                idxs.append(table[key])
        bvp = add_view(struct.pack("<%df" % len(P), *P))
        bvn = add_view(struct.pack("<%df" % len(Nn), *Nn))
        bvuv = add_view(struct.pack("<%df" % len(Uu), *Uu))
        bvi = add_view(struct.pack("<%dI" % len(idxs), *idxs), target=34963)
        xs = P[0::3]; ys = P[1::3]; zs = P[2::3]
        pmin = [min(xs), min(ys), min(zs)]
        pmax = [max(xs), max(ys), max(zs)]
        a_p = len(gltf.accessors)
        gltf.accessors.append(make_acc(len(P) // 3, bvp, "VEC3", 5126, pmin, pmax))
        a_n = len(gltf.accessors)
        gltf.accessors.append(make_acc(len(Nn) // 3, bvn, "VEC3", 5126))
        a_u = len(gltf.accessors)
        gltf.accessors.append(make_acc(len(Uu) // 2, bvuv, "VEC2", 5126))
        a_i = len(gltf.accessors)
        gltf.accessors.append(make_acc(len(idxs), bvi, "SCALAR", 5125))
        p = Primitive(attributes={"POSITION": a_p, "NORMAL": a_n, "TEXCOORD_0": a_u}, indices=a_i, material=mat_map[m])
        out.append(p)
    return out

def make_acc(count, bv, typ, comp, pmin=None, pmax=None):
    from pygltflib import Accessor
    a = Accessor(bufferView=bv, componentType=comp, count=count, type=typ)
    if pmin is not None:
        a.min = pmin
        a.max = pmax
    return a

mat_of = {0: 0, 1: 2, 2: 1}
prims = prim(pos_h, uv_h, tris_h, mat_of)
prims += prim(pos_t, uv_t, tris_t, {0: 2})
prims += prim(pos_b, uv_b, tris_b, {0: 2})
gltf.meshes = [Mesh(primitives=prims)]

gltf.nodes = [Node(name="T-55", mesh=0)]

gltf.set_binary_blob(b"".join(bin_chunks))
gltf.buffers[0].byteLength = cursor
gltf.save(OUT)
print("wrote", OUT, "accessors:", len(gltf.accessors), "prims:", len(prims))
