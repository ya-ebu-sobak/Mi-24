"""Проверка двух исходных выставочных моделей Python 3, без сторонних библиотек.

Запуск из корня проекта: python tools/gallery/source_digest.py [путь к проекту]
Сверяемые данные — все треугольники, включая вырожденные и совпадающие.
Вершина хранится как пять float32 с младшим байтом вперёд (X, Y, Z, U, V).
"""
from collections import Counter
from hashlib import sha256
from math import sqrt
from pathlib import Path
from struct import Struct, unpack_from, pack
from zipfile import ZipFile
import json
import sys

XYZ = Struct("<3f")
UV = Struct("<2f")
IDENTITY = (1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0)


def prefix(node, surface, material, corners, transform=IDENTITY):
    label = f"{node}\n{surface}\n{material}\n{corners}\n"
    return label.encode() + pack("<12f", *transform)


def obj_signature(path):
    digest = sha256()
    positions, texels, refs = bytearray(), bytearray(), bytearray()
    corners, uv = bytearray(), bytearray()
    objects, surfaces, materials = set(), set(), Counter()
    obj = group = mat = ""

    def finish():
        if not corners:
            return
        count = len(corners) // XYZ.size
        assert obj and group and mat and group not in surfaces
        objects.add(obj)
        surfaces.add(group)
        materials[mat] += count // 3
        digest.update(prefix(obj, group, mat, count))
        digest.update(corners)
        digest.update(uv)
        corners.clear()
        uv.clear()

    with ZipFile(path) as archive:
        mtl = archive.read("Su-25SM3.mtl").decode("ascii")
        with archive.open("Su-25SM3.obj") as f:
            for line in f:
                row = line.split()
                if not row:
                    continue
                op = row[0]
                if op == b"v":
                    positions.extend(XYZ.pack(*map(float, row[1:])))
                    refs.append(0)
                elif op == b"vt":
                    texels.extend(UV.pack(float(row[1]), -float(row[2])))
                elif op == b"f":
                    assert len(row) == 4
                    for i in (1, 3, 2):
                        v, t = row[i].split(b"/")
                        j = int(v) - 1
                        assert v == t and 0 <= j < len(refs)
                        refs[j] = 1
                        corners.extend(positions[j*12:(j+1)*12])
                        uv.extend(texels[j*8:(j+1)*8])
                elif op in (b"o", b"g", b"usemtl"):
                    finish()
                    name = line.split(None, 1)[1].strip().decode("ascii")
                    if op == b"o":
                        obj, group, mat = name, "", ""
                    elif op == b"g":
                        group, mat = name, ""
                    else:
                        mat = name
            finish()
    assert len(positions)//12 == len(texels)//8
    names = {x.split(None, 1)[1].strip() for x in mtl.splitlines() if x.startswith("newmtl ")}
    assert names == set(materials)
    return dict(objects=len(objects), surfaces=len(surfaces), materials=len(names),
                records=len(refs), referenced=sum(refs), triangles=sum(materials.values()),
                sha256=digest.hexdigest())


def godot_transform(node):
    assert "matrix" not in node and not node.get("children")
    t = node.get("translation", (0, 0, 0))
    sx, sy, sz = node.get("scale", (1, 1, 1))
    q = node.get("rotation", (0, 0, 0, 1))
    length = sqrt(sum(i*i for i in q))
    x, y, z, w = (i/length for i in q)
    columns = [(1-2*(y*y+z*z))*sx, 2*(x*y+z*w)*sx, 2*(x*z-y*w)*sx,
               2*(x*y-z*w)*sy, (1-2*(x*x+z*z))*sy, 2*(y*z+x*w)*sy,
               2*(x*z+y*w)*sz, 2*(y*z-x*w)*sz, (1-2*(x*x+y*y))*sz, *t]
    return tuple(0 if abs(v) < 1e-12 else v for v in columns)


def canonical(keys, indices):
    # Импортёр меняет порядок вершин и граней. Циклический сдвиг
    # сохраняет ориентацию, сортировка сохраняет кратность совпадений.
    rows = []
    for i in range(0, len(indices), 3):
        a, b, c = (keys[indices[i + k]] for k in (0, 2, 1))
        rows.append(min(a+b+c, b+c+a, c+a+b))
    return "".join(sorted(rows)).encode("ascii")


def glb_signature(path):
    digest = sha256()
    with path.open("rb") as stream:
        magic, version, length, n, kind = unpack_from("<4sIII4s", stream.read(20))
        assert magic == b"glTF" and version == 2 and kind == b"JSON"
        data = json.loads(stream.read(n))
        size, kind = unpack_from("<I4s", stream.read(8))
        offset = stream.tell()
        assert offset+size == length and kind == b"BIN\x00"

        def read(index):
            a = data["accessors"][index]
            buf = data["bufferViews"][a["bufferView"]]
            assert "sparse" not in a and buf.get("buffer", 0) == 0
            element = {("VEC3", 5126): 12, ("VEC2", 5126): 8,
                       ("SCALAR", 5123): 2, ("SCALAR", 5125): 4}[a["type"], a["componentType"]]
            stride = buf.get("byteStride", element)
            stream.seek(offset + buf.get("byteOffset", 0) + a.get("byteOffset", 0))
            raw = stream.read(stride * (a["count"]-1) + element)
            return [raw[i*stride:i*stride+element] for i in range(a["count"])]

        active = data["scenes"][data.get("scene", 0)]["nodes"]
        records = referenced = triangles = surfaces = 0
        materials = set()
        for index in active:
            node = data["nodes"][index]
            mesh = data["meshes"][node["mesh"]]
            tr = godot_transform(node)
            for p in mesh["primitives"]:
                assert p.get("mode", 4) == 4
                attrs = p["attributes"]
                xyz = read(attrs["POSITION"])
                uv = read(attrs["TEXCOORD_0"])
                inds = [int.from_bytes(v, "little") for v in read(p["indices"])]
                assert len(xyz) == len(uv) and len(inds) % 3 == 0
                names = [(a+b).hex() for a, b in zip(xyz, uv)]
                mat = data["materials"][p["material"]]["name"]
                digest.update(prefix(node["name"], mat, mat, len(inds), tr))
                digest.update(canonical(names, inds))
                records += len(xyz)
                referenced += len(set(inds))
                triangles += len(inds)//3
                surfaces += 1
                materials.add(mat)
    return dict(objects=len(active), surfaces=surfaces, materials=len(materials),
                records=records, referenced=referenced, triangles=triangles,
                sha256=digest.hexdigest())


def main(project):
    root = Path(project)/"assets"
    for filename, reference in (("su-25/source/Su-25SM3.zip", obj_signature),
                                ("su-30/source/what.glb", glb_signature)):
        print(filename, json.dumps(reference(root/filename)))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
