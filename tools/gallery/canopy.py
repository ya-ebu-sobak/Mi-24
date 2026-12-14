"""Перестроить наружное остекление и окантовку выставочной модели.

python tools/gallery/canopy.py showroom/exterior.glb result.glb
Повторная сборка из уже готовой модели даёт тот же результат.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct

import numpy as np


# Перестраиваем рамы, стекло и посадку маленькой вставки. Остальные сетки,
# рисунок и материалы оставляем без изменений. Счётчики в extras отмечают
# начало новой вставки. Индексы исходной версии нужны один раз.
BASE = "78927ad7477d65cddfdecbaae5830ad50923afbfb8292b7822f5243262872d84"
KEY = "gallery_canopy_base"
TRIM, GLASS = 1, 2
RUBBER, FELT = (14, 10), (8, 10)
GREEN, JADE, TAN = (1, 5), (11, 4), (1, 0)
WARM = np.array([1., .875, .758])
SILVER = (0, 0)


class Asset:
    def __init__(self, source):
        raw = source.read_bytes()
        assert raw[:4] == b"glTF"
        length, = struct.unpack_from("<I", raw, 12)
        self.doc = json.loads(raw[20:20+length])
        data = raw[28+length:]
        self.parts = [data[v["byteOffset"]:v["byteOffset"]+v["byteLength"]]
                      for v in self.doc["bufferViews"]]
        self.start = self.doc.get("extras", {}).get(KEY, {})
        if not self.start and hashlib.sha256(raw).hexdigest() != BASE:
            raise ValueError("Ожидался исходный exterior.glb или результат его сборки.")

    def array(self, i):
        item = self.doc["accessors"][i]
        t = {5126: "<f4", 5123: "<u2", 5121: "u1"}[item["componentType"]]
        return np.frombuffer(self.parts[item["bufferView"]], t).reshape(item["count"], -1)

    def put(self, i, values):
        item = self.doc["accessors"][i]
        a = np.asarray(values, dtype=self.array(i).dtype)
        self.parts[item["bufferView"]] = a.tobytes()
        item["count"] = len(a)
        if "min" in item:
            item["min"] = a.min(axis=0).tolist()
            item["max"] = a.max(axis=0).tolist()

    def write(self, dest):
        self.doc.setdefault("extras", {})[KEY] = self.start
        buf = bytearray()
        for v, part in zip(self.doc["bufferViews"], self.parts):
            v["byteOffset"] = len(buf)
            v["byteLength"] = len(part)
            buf.extend(part)
            buf.extend(bytes(-len(buf) % 4))
        self.doc["buffers"][0]["byteLength"] = len(buf)
        meta = json.dumps(self.doc, ensure_ascii=False, separators=(",", ":")).encode()
        meta += b" " * (-len(meta) % 4)
        h = struct.pack("<4s4I", b"glTF", 2, 28+len(meta)+len(buf), len(meta), 0x4E4F534A)
        dest.write_bytes(h + meta + struct.pack("<I4s", len(buf), b"BIN\0") + buf)


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def move_cap(model, data):
    # Маленький отражающий вкладыш движется вместе с обтекателем.
    # Кромку и вкладыш преобразуем вместе, чтобы между ними не было зазора.
    xyz, axes, colours, uv = data
    cap = slice(12038, 12377)
    matrix = np.array([[.72, 0., 0.], [0., 1.24, .058], [0., 0., 2.08]])
    inv = np.linalg.inv(matrix)
    def place(points, normals, section):
        points[section] = ((points[section]-[0, 2.70, -3.85]) @ matrix.T
                           + [0, 2.782, -3.584])
        n = normals[section] @ inv
        # К носу колпак плавно сужается. На вставке масштаб равен единице.
        x, _, z = points[section].T
        t = np.clip((z+3.584)/.285, 0., 1.)
        w = .51+.49*t*t*(3.-2.*t)
        n[:, 0] /= w
        n[:, 2] -= x*n[:, 0]*.49*6.*t*(1.-t)/.285
        x *= w
        normals[section] = unit(n)
    place(xyz, axes, cap)
    uv[12038:12213] = (np.array(TAN)+.5)/16
    colours[12038:12213, :3] = np.rint(colours[12038:12213, :3]*WARM*.795)
    inset = [model.array(i).copy() for i in (12, 13)]
    place(*inset, slice(32, 56))
    model.put(12, inset[0])
    model.put(13, inset[1])


def initial(model, index):
    if index == TRIM:
        # Два старых прямых переплёта. Поперечные
        # дужки сохраняем целиком, меняем только краску снаружи.
        attrs, refs = [4, 5, 6, 7], 8
        drop = [(3724, 4305), (7939, 8520)]
    else:
        # Сохраняем обе задние половины.
        attrs, refs = [9, 10], 11
        drop = [(0, 273), (546, 819)]
    data = [model.array(i).copy() for i in attrs]
    faces = model.array(refs).reshape(-1, 3).astype(int)
    if str(index) in model.start:
        n, f = model.start[str(index)]
        return [a[:n] for a in data], faces[:f]
    if index == TRIM:
        move_cap(model, data)
        _, _, colors, uv = data
        for base in [4305, 8520, 5358, 9573]:
            paint = slice(base, base + 210)
            uv[paint] = (np.array(TAN)+.5) / 16
            if base in (4305, 8520):
                colors[base+84:base+94, :3] = 246
            colors[paint, :3] = np.rint(colors[paint, :3] * WARM * .746)
        for base in [6411, 10626]:
            uv[base:base+210] = (np.array(GREEN)+.5) / 16
    keep = np.ones(len(data[0]), dtype=bool)
    for a, b in drop:
        keep[a:b] = False
    assert np.all(keep[faces].all(1) == keep[faces].any(1))
    faces = (keep.cumsum()-1)[faces[keep[faces].all(1)]]
    model.start[str(index)] = [int(keep.sum()), len(faces)]
    return [a[keep] for a in data], faces


class Surface:
    """Исходная палитра и цвет вершин без дополнительных материалов."""
    def __init__(self, model, index):
        self.model = model
        self.index = index
        attrs, faces = initial(model, index)
        self.n = len(attrs[0])
        self.cols = [[a] for a in attrs]
        self.tris = [faces]

    def add(self, p, faces, paint=None, strength=1., normals=None):
        p = np.asarray(p).reshape(-1, 3)
        f = np.array(faces).reshape(-1, 3)
        if normals is None:
            a, b, c = p[f].transpose(1, 0, 2)
            n = unit(np.cross(b-a, c-a))
            normals = np.zeros_like(p)
            for corners in f.T:
                np.add.at(normals, corners, n)
            normals = unit(normals)
        self.cols[0].append(p)
        self.cols[1].append(normals.reshape(-1, 3))
        if paint:
            color = np.ones((len(p), 4))
            color[:, :3] *= strength
            self.cols[2].append(np.rint(color.clip(0, 1)*255))
            self.cols[3].append(np.tile((np.array(paint)+.5)/16, (len(p), 1)))
        self.tris.append(f+self.n)
        self.n += len(p)

    def strip(self, inside, outside, color, strength=1.):
        n = len(inside)
        k = np.arange(n)
        j = (k+1) % n
        self.add(np.vstack([inside, outside]), np.stack([k, j, j+n, k, j+n, k+n], 1),
                 color, strength)

    def write(self):
        offset = 4 if self.index == TRIM else 9
        arrays = [np.vstack(col) for col in self.cols]
        f = np.vstack(self.tris)
        assert f.min() == 0 and f.max() < self.n < 65536
        assert all(np.isfinite(a).all() for a in arrays)
        a, b, c = arrays[0].astype("<f4")[f].transpose(1, 0, 2)
        assert np.min(np.linalg.norm(np.cross(b-a, c-a), axis=1)) > 1e-9
        for i, col in enumerate(arrays):
            self.model.put(offset+i, col)
        self.model.put(offset+len(arrays), f.reshape(-1, 1))
        print(self.index, self.n, "вершин,", len(f), "треугольников")


def front(u, t):
    # Центр слегка выпуклый, боковые стёкла плавно заворачивают к борту.
    # Координаты стыков совпадают с кромкой носа и средней дужкой.
    w = .209 - .084*t + .017*np.sin(np.pi*t)
    centre = 2.139 + .551*t
    aft = -4.634 + .810*t
    edge = -4.550 + 1.013*t
    a = np.minimum(np.abs(u)/.21, 1)
    phi = np.maximum(np.abs(u)-.21, 0)*np.pi/.64
    x = w*a + (.470-w)*np.sin(phi)
    y = 2.073 + (centre-.003*a*a-2.073)*np.cos(phi)
    z = edge+(aft-edge)*np.cos(phi)
    bulge = np.sin(np.pi*t)*np.cos(phi)*(.010+.020*np.sin(phi))
    return np.stack([np.sign(u)*x, y+bulge, z-.65*bulge], -1)


def normal(u, v):
    du = front(u+.0001, v)-front(u-.0001, v)
    dv = front(u, v+.0001)-front(u, v-.0001)
    return unit(np.cross(dv, du))


def curve(uv, offset=0.):
    u, v = uv.T
    return front(u, v)+normal(u, v)*offset


def border(grid):
    return np.concatenate([grid[0, :-1], grid[:-1, -1], grid[-1, :0:-1], grid[:0:-1, 0]])


def pane(glass, frame, centre, sign):
    # У трёх проёмов общий наружный контур, но разные радиусы скругления.
    # Переход от квадрата к окружности в углах без разрыва сетки.
    n = 22
    edge_t = .5-.5*np.cos(np.linspace(0, np.pi, n+1))
    x, y = np.meshgrid(edge_t, edge_t)
    def outline(gap):
        if centre:
            left, right = -.182-gap, .182+gap
            bot, top = .064-gap, .922+gap
            r = np.where(y < .5, .072, .145)+gap
        else:
            left, right = .254-gap, .506+gap
            bot, top = .088-gap, .906+gap
            r = np.where(y < .5, .057, .063)+gap
        u = left+(right-left)*x
        v = bot+(top-bot)*y
        i = np.clip(u, left+r, right-r)
        j = np.clip(v, bot+r, top-r)
        u, v = (i+(u-i)*np.sqrt(1-.5*((v-j)/r)**2),
                j+(v-j)*np.sqrt(1-.5*((u-i)/r)**2))
        if not centre:
            v += (.053*(1.-x)**2+.04*x**2)*(1.-y)**2
            u -= .044*x**3*(1.-y)**2
        return np.stack([sign*u, v], axis=-1)
    pane_uv = outline(0.)
    uv = pane_uv.reshape(-1, 2)
    k = np.arange((n+1)**2).reshape(n+1, n+1)[:-1, :-1].ravel()
    f = np.stack([k, k+n+1, k+n+2, k, k+n+2, k+1], 1).reshape(-1, 3)
    glass.add(curve(uv), f[:, ::sign], normals=normal(*uv.T))
    rect = .436*x-.218 if centre else .218+.312*x
    edge = np.stack([sign*rect, y], axis=-1)
    previous = curve(border(pane_uv)[::sign], -.012)
    frame.strip(curve(border(edge)[::sign], -.012), previous, (11, 5), .72)
    for gap, h, paint, shade in [(.001,.005,RUBBER,.89), (.009,.008,FELT,1.),
                                  (.012,.014,GREEN,.78), (.016,.018,JADE,.97)]:
        ring = curve(border(outline(gap))[::sign], h)
        frame.strip(previous, ring, paint, shade)
        previous = ring
    # Чуть темнее у стыков и под уплотнителем.
    finish = curve(border(edge)[::sign], .018)
    alpha = .94+.038*np.sin(87*finish[:, 2]+21*finish[:, 0])
    frame.strip(previous, finish, GREEN, np.r_[alpha*.94, alpha][:, None])


def stud(trim, pos, axis, radius):
    x = unit(np.cross(axis, [0., 0., 1.]))
    y = np.cross(axis, x)
    phase = np.arange(8)[:, None]*np.pi/4
    ring = radius*(x*np.cos(phase)+y*np.sin(phase))
    base = pos+axis*radius*.34
    trim.strip(pos+ring, base+.72*ring, RUBBER)
    cap = base+axis*radius*.25
    trim.strip(base+.72*ring, cap+.55*ring, SILVER, .65)
    trim.add(cap+.55*ring, [[0, i, i+1] for i in range(1, 7)], SILVER, .74)


def ridge(trim, stations, color, tint):
    # Сечения по длине фонаря: координата, полуширина, нижняя и верхняя кромки.
    z, w, low, high = np.asarray(stations).T
    t = np.clip((z+3.824)/.831, 0., 1.)
    y = 2.690+.073*t+.038*np.sin(np.pi*t)
    x = np.array([-1., -1., -.87, -.71, .71, .87, 1., 1.])
    r = np.array([0., .44, .85, 1., 1., .85, .44, 0.])
    p = np.stack([w[:, None]*x, (low+y)[:, None]+(high-low)[:, None]*r,
                  z[:, None]+np.zeros_like(x)], axis=-1)
    for i, amount in enumerate([.46, .8, 1., .92, 1., .8, .46, .32]):
        # Отдельные грани оставляют блик на фаске.
        sides = np.vstack([p[:, i], p[:, (i+1)%8]])
        a = np.arange(len(z)-1)
        b = a + len(z)
        f = np.stack([a, a+1, b+1, a, b+1, b], 1)
        trim.add(sides, f, color, tint*amount)
    for end in [0,-1]:
        trim.add(p[end], [[0, i, i+1] for i in range(1, 7)] if end == 0
                 else [[0, i+1, i] for i in range(1, 7)], color, tint*.69)


def crown(trim):
    # По центру идёт узкая лента. Тёмная подкладка отделяет её от стекла.
    foot = [(-3.871,.036), (-3.800,.044), (-3.716,.039), (-3.636,.033),
            (-3.570,.032), (-3.500,.031), (-3.411,.029), (-3.323,.028),
            (-3.259,.026), (-3.180,.025), (-3.084,.026), (-3.030,.029), (-2.979,.031)]
    ridge(trim, [(z, w+.004, -.010, .015) for z,w in foot], FELT, .73)
    ridge(trim, [(z, w, .006, .038) for z,w in foot], TAN, WARM*.813)
    plate = [(-3.626,.03), (-3.602,.060), (-3.54,.105), (-3.50,.118),
             (-3.32,.115), (-3.282,.082), (-3.267,.064)]
    ridge(trim, [(z, w+.006, -.012, .019) for z,w in plate], FELT, .85)
    ridge(trim, [(z, w, .017, .044) for z,w in plate], TAN, WARM*.75)
    # Светлая накладка на нижнюю перемычку.
    q = np.array([[-.016, .006], [.016, .006], [.021, .014], [.021, .032],
                  [.014, .041], [-.014, .041], [-.021, .032], [-.021, .014]])
    foot = curve(q, .014)
    rim = curve(q, .022)
    top = curve(q*[.75, .78]+[0., .005], .025)
    trim.strip(foot, rim, FELT)
    trim.strip(rim, top, SILVER, .63)
    trim.add(top, [[0, i+1, i] for i in range(1, 7)], (11, 1))
    for s in [-1, 1]:
        for t in [.136,.297,.455,.618,.772,.873]:
            u = s*.218
            axis = normal(u, t)
            stud(trim, front(u,t)+axis*.0165, axis, .006)
        for x in [.062,.126,.296,.368]:
            u, t = x*s, .034
            axis = normal(u, t)
            stud(trim, front(u,t)+axis*.016, axis, .0078)
        for z, y in [(-3.46,2.799),(-3.356,2.811)]:
            stud(trim, np.array([s*.087,y,z]), np.array([0.,1.,0.]), .008)


def build(src, dst):
    model = Asset(src)
    trim, glass = Surface(model, TRIM), Surface(model, GLASS)
    pane(glass, trim, True, 1)
    for sign in [-1, 1]:
        pane(glass, trim, False, sign)
    crown(trim)
    glass.write()
    trim.write()
    model.write(dst)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    cli.add_argument("target", type=Path)
    args = cli.parse_args()
    build(args.source, args.target)
