extends RefCounted

# Светлые борта маршрутного автобуса, терракотовый фургон и жёлтая мастерская.
const WHITE := Color("e2e2d5")
const TEAL := Color("248385")
const CLAY := Color("bd4c2e")
const OCHRE := Color("e3a031")
const INK := Color("242c34")
const GLASS := Color("304858")
const RUBBER := Color("222326")
const ZINC := Color("99a4a8")
const STEEL := Color("515c67")
const PAINT := [WHITE, CLAY, OCHRE]
const WIDTH := [1.016, 0.942, 1.005]
const FRONT := [-3.24, -2.63, -3.04]
const REAR := [3.24, 2.62, -0.68]
const CORNER := [0.21, 0.165, 0.135]

# Метка участка в UV2.x. У колёс UV хранит координаты относительно оси.
enum Part { PLAIN, BUS, VAN, CAB, LOCKER, TIRE, HUB, CHROME, LENS, VENT }
var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uv := PackedVector2Array()
var _tags := PackedVector2Array()
var _index := PackedInt32Array()
var _kind: int
var _w: float
var _axle: float
var _r: float
var _near: bool
var _color: Color

func make(kind: int, base: float, radius: float, detailed: bool) -> ArrayMesh:
	_kind = kind
	_w = WIDTH[kind]
	_axle = base * 0.5
	_r = radius
	_near = detailed
	_color = PAINT[kind]
	var front: float = FRONT[kind]
	var rear: float = REAR[kind]
	var corner: float = CORNER[kind]
	var height := 2.0 * _r + 0.137
	if not _near:
		_distant(front, rear)
	else:
		_box(Vector3(0, 0.544, 0), Vector3(1.36, 0.50, _axle * 2.0 + 1.24), INK)
		_shell([Vector4(0.276, _w, front, rear), Vector4(height, _w, front, rear)], _color, kind + 1, corner, true)
		for side: float in [-1.0, 1.0]:
			_skirt(side, front + corner, rear - corner, height)
		match kind:
			0: _shuttle(height)
			1: _parcel(height)
			2: _service(height)
		_trim(front, rear)
	for s: float in [-1.0, 1.0]:
		_wheel(s, -_axle)
		_wheel(s, _axle)
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = _verts
	data[Mesh.ARRAY_NORMAL] = _normals
	data[Mesh.ARRAY_COLOR] = _colors
	if _near:
		data[Mesh.ARRAY_TEX_UV] = _uv
		data[Mesh.ARRAY_TEX_UV2] = _tags
	data[Mesh.ARRAY_INDEX] = _index
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return result

func _vertex(v: Vector3, n: Vector3, color: Color, part: int, uv := Vector2.ZERO) -> void:
	_verts.append(v)
	_normals.append(n)
	_colors.append(color)
	if _near:
		_uv.append(uv)
		_tags.append(Vector2(part, 0.0))

func _quad(a: int, b: int, c: int, d: int) -> void:
	_index.append_array(PackedInt32Array([a, b, c, a, c, d]))

func _face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color, part: int) -> void:
	var start := _verts.size()
	for v in [a, b, c, d]:
		_vertex(v, normal, color, part)
	if (c - a).cross(b - a).dot(normal) > 0.0:
		_quad(start, start + 1, start + 2, start + 3)
	else:
		_quad(start, start + 3, start + 2, start + 1)

func _box(center: Vector3, size: Vector3, color: Color, part := 0) -> void:
	for axis in 3:
		var normal := Vector3.ZERO
		normal[axis] = 1.0
		var u := Vector3.ZERO
		var v := Vector3.ZERO
		u[(axis + 1) % 3] = size[(axis + 1) % 3] * 0.5
		v[(axis + 2) % 3] = size[(axis + 2) % 3] * 0.5
		for s: float in [-1.0, 1.0]:
			var p := center + normal * (size[axis] * 0.5 * s)
			_face(p - u - v, p + u - v, p + u + v, p - u + v, normal * s, color, part)

# Каждое сечение задаёт высоту, полуширину, передний и задний край.
# Нижний пояс оставляет место под арки между закруглениями бамперов.
func _shell(rows: Array, color: Color, part: int, radius: float, skirt := false, x := 0.0) -> void:
	var count := 5 if radius > 0.10 else 3
	var n := 4 * count
	var first := _verts.size()
	for k in rows.size():
		var p: Vector4 = rows[k]
		var step: Vector4 = rows[mini(k + 1, rows.size() - 1)] - rows[maxi(0, k - 1)]
		for corner in 4:
			var left := corner >= 2
			var front := corner == 0 or corner == 3
			var ox := (p.y - radius) * (-1.0 if left else 1.0)
			var oz := p.z + radius if front else p.w - radius
			for i in count:
				var a := (corner - 1.0 + float(i) / (count - 1)) * PI * 0.5
				var slope := absf(cos(a)) * step.y + sin(a) * (step.z if front else step.w)
				var normal := Vector3(cos(a), -slope / step.x, sin(a)).normalized()
				_vertex(Vector3(x + ox + cos(a) * radius, p.x, oz + sin(a) * radius), normal, color, part)
		if k == 0:
			continue
		var start := first + n * (k - 1)
		for j in n:
			if skirt and j % (2 * count) == count - 1:
				continue
			var a := start + j
			var b := start + (j + 1) % n
			_quad(a, b, b + n, a + n)
	if not skirt:
		var start := _verts.size()
		var p: Vector4 = rows.back()
		_vertex(Vector3(x, p.x, (p.z + p.w) * 0.5), Vector3.UP, color, part)
		for j in n:
			_vertex(_verts[start - n + j], Vector3.UP, color, part)
			_index.append_array(PackedInt32Array([start, start + j + 1, start + (j + 1) % n + 1]))

func _skirt(s: float, front: float, rear: float, height: float) -> void:
	var outer := _r + 0.093
	var cut := asin((_r - 0.276) / outer)
	var previous := front
	var n := Vector3(s, 0, 0)
	for axle: float in ([-_axle] if _kind == 2 else [-_axle, _axle]):
		var last := Vector3.ZERO
		var edge := Vector3.ZERO
		var pivot := Vector3(s * _w, _r, axle)
		for i in 15:
			var a := PI + cut - i * (PI + 2.0 * cut) / 14.0
			var dir := Vector3(0, sin(a), cos(a))
			var v := pivot + dir * outer
			var lip := pivot + dir * (outer - 0.039) + n * 0.012
			if i == 0:
				last = Vector3(v.x, v.y, previous)
			else:
				_face(last, v, lip, edge, n, STEEL if _kind == 0 else INK, 0)
				_face(edge, lip, lip - n * 0.28, edge - n * 0.28, -dir, RUBBER, 0)
			_face(last, v, Vector3(v.x, height, v.z), Vector3(last.x, height, last.z), n, _color, _kind + 1)
			last = v
			edge = lip
		previous = last.z
	_face(Vector3(_w * s, 0.276, previous), Vector3(_w * s, 0.276, rear),
		Vector3(_w * s, height, rear), Vector3(_w * s, height, previous), n, _color, _kind + 1)

func _wheel(s: float, z: float) -> void:
	# Фаски шины и обода вращаются на месте за счёт рисунка в шейдере.
	var n := 24 if _near else 8
	var shape := [Vector2(-0.243, 0.90), Vector2(-0.209, 1.00), Vector2(-0.054, 1.00),
		Vector2(-0.009, 0.924), Vector2(0.003, 0.74), Vector2(-0.016, 0.595)]
	if not _near:
		shape = [Vector2(-0.25, 1.0), Vector2(0.016, 1.0)]
	var start := _verts.size()
	for k in shape.size():
		var pair: Vector2 = shape[k]
		var delta: Vector2 = shape[mini(k + 1, shape.size() - 1)] - shape[maxi(0, k - 1)]
		for j in n:
			var a := TAU * j / n
			var dir := Vector3(0, sin(a), cos(a))
			var pos := Vector3(s * (_w + pair.x), _r, z) + dir * (pair.y * _r)
			var normal := (dir * delta.x - Vector3(s * delta.y * _r, 0, 0)).normalized()
			_vertex(pos, normal, RUBBER, Part.TIRE, Vector2(dir.z, dir.y) * pair.y)
			if k == 0:
				continue
			var v := start + (k - 1) * n + j
			var w := start + (k - 1) * n + (j + 1) % n
			if s > 0.0:
				_quad(v, w, w + n, v + n)
			else:
				_quad(v, v + n, w + n, w)
	var hub := _verts.size()
	var center := Vector3(s * (_w + shape[-1].x), _r, z)
	_vertex(center, Vector3(s, 0, 0), ZINC if _near else STEEL, Part.HUB)
	for j in n:
		var p := _verts[hub - n + j]
		_vertex(p, Vector3(s, 0, 0), ZINC if _near else RUBBER, Part.HUB, Vector2(p.z - z, p.y - _r) / _r)
		var v := hub + 1 + j
		var w := hub + 1 + (j + 1) % n
		_index.append_array(PackedInt32Array([hub, v, w] if s > 0.0 else [hub, w, v]))

func _shuttle(h: float) -> void:
	_shell([Vector4(h, _w, -3.24, 3.24), Vector4(1.11, _w, -3.24, 3.24),
		Vector4(1.23, 1.009, -3.223, 3.24), Vector4(2.24, 0.969, -3.041, 3.20),
		Vector4(2.438, 0.947, -2.985, 3.176), Vector4(2.536, 0.911, -2.91, 3.144),
		Vector4(2.590, 0.828, -2.812, 3.061), Vector4(2.612, 0.72, -2.67, 2.94)], WHITE, Part.BUS, 0.21)
	_shell([Vector4(2.593, 0.591, 0.42, 2.36), Vector4(2.74, 0.59, 0.57, 2.26),
		Vector4(2.788, 0.52, 0.71, 2.20)], WHITE, Part.VENT, 0.092)
	_box(Vector3(0, 2.617, -1.387), Vector3(0.74, 0.041, 0.61), ZINC)
	_box(Vector3(0, 2.641, -1.387), Vector3(0.664, 0.016, 0.535), WHITE)
	for s: float in [-1.0, 1.0]:
		var trim := 1.218 if s > 0.0 else 0.0
		_box(Vector3(s * 1.020, 1.138, trim), Vector3(0.021, 0.022, 5.70 - 2.0 * trim), ZINC, Part.CHROME)
		if s > 0.0:
			_box(Vector3(1.020, 1.138, -2.213), Vector3(0.021, 0.022, 1.274), ZINC, Part.CHROME)
			_box(Vector3(1.043, 0.33, -1.001), Vector3(0.096, 0.054, 0.99), ZINC, Part.CHROME)
		_box(Vector3(s * 1.018, 0.345, 0), Vector3(0.049, 0.125, 2.92), INK)
		_mirror(Vector3(s * 1.086, 1.812, -2.84), 0.122, 0.352)
		_box(Vector3(s * 1.018, 2.006, -2.85), Vector3(0.195, 0.059, 0.072), INK)

func _parcel(h: float) -> void:
	_shell([Vector4(h, _w, -2.63, 2.62), Vector4(0.997, 0.942, -2.605, 2.62),
		Vector4(1.084, 0.937, -2.492, 2.615), Vector4(1.279, 0.915, -2.008, 2.601),
		Vector4(1.96, 0.871, -1.435, 2.568), Vector4(2.085, 0.851, -1.274, 2.56),
		Vector4(2.19, 0.832, -1.077, 2.533), Vector4(2.283, 0.784, -0.845, 2.478),
		Vector4(2.321, 0.70, -0.65, 2.375)], CLAY, Part.VAN, 0.165)
	for s: float in [-1.0, 1.0]:
		_box(Vector3(s * 0.947, 0.324, 0), Vector3(0.037, 0.092, 2.32), INK)
		_box(Vector3(s * 0.96, 1.356, -1.624), Vector3(0.157, 0.058, 0.095), INK)
		_mirror(Vector3(s * 1.047, 1.429, -1.64), 0.153, 0.203)
		_box(Vector3(s * 0.183, 1.064, 2.627), Vector3(0.233, 0.056, 0.05), INK)

func _service(h: float) -> void:
	_shell([Vector4(h, _w, -3.04, -0.68), Vector4(1.294, _w, -3.04, -0.68),
		Vector4(1.472, 0.993, -3.02, -0.68), Vector4(2.264, 0.953, -2.835, -0.715),
		Vector4(2.418, 0.943, -2.768, -0.738), Vector4(2.482, 0.90, -2.681, -0.77),
		Vector4(2.51, 0.821, -2.607, -0.83)], OCHRE, Part.CAB, 0.135)
	_box(Vector3(0, 0.886, 1.181), Vector3(1.42, 0.18, 3.678), INK)
	_box(Vector3(0, 1.077, 1.214), Vector3(2.086, 0.213, 3.642), STEEL)
	_box(Vector3(0, 1.193, 1.214), Vector3(1.29, 0.026, 3.595), STEEL, Part.LOCKER)
	_box(Vector3(0, 1.509, -0.494), Vector3(1.34, 0.137, 0.103), ZINC)
	_box(Vector3(0, 1.35, 2.985), Vector3(1.33, 0.415, 0.118), ZINC, Part.LOCKER)
	_box(Vector3(0, 0.566, 2.944), Vector3(1.979, 0.21, 0.16), INK)
	_box(Vector3(0, 1.111, 3.03), Vector3(2.049, 0.135, 0.043), INK)
	_box(Vector3(0, 0.712, 2.902), Vector3(0.553, 0.575, 0.12), STEEL)
	for s: float in [-1.0, 1.0]:
		_box(Vector3(s * 1.022, 1.604, -2.641), Vector3(0.181, 0.052, 0.069), INK)
		_mirror(Vector3(s * 1.087, 1.753, -2.64), 0.117, 0.315)
		_box(Vector3(s * 0.979, 0.435, -1.085), Vector3(0.201, 0.068, 0.491), INK)
		_box(Vector3(s * 1.004, 0.454, -1.085), Vector3(0.169, 0.046, 0.474), ZINC, Part.CHROME)
		_box(Vector3(s * 0.777, 0.599, 0.2), Vector3(0.454, 0.504, 1.45), STEEL, Part.LOCKER)
		_box(Vector3(s * 0.852, 1.50, 1.216), Vector3(0.388, 0.696, 3.636), WHITE, Part.LOCKER)
		_box(Vector3(s * 0.852, 1.879, 1.216), Vector3(0.415, 0.077, 3.675), ZINC, Part.CHROME)
		_box(Vector3(s * 0.920, 2.018, 1.201), Vector3(0.043, 0.045, 3.505), STEEL)
		for z in [-0.518, 1.19, 2.922]:
			_box(Vector3(s * 0.920, 1.96, z), Vector3(0.046, 0.113, 0.054), STEEL)
		_box(Vector3(s * 0.925, 0.625, 2.486), Vector3(0.246, 0.663, 0.052), RUBBER)
		_box(Vector3(s * 0.810, 0.583, 3.033), Vector3(0.28, 0.119, 0.031), Color("b33321"), Part.LENS)
		_box(Vector3(s * 0.559, 0.766, 2.94), Vector3(0.099, 0.442, 0.116), STEEL)
		_box(Vector3(s * 0.889, 0.907, 1.871), Vector3(0.314, 0.096, 1.301), INK)
		_box(Vector3(s * 0.759, 2.511, -2.344), Vector3(0.219, 0.03, 0.192), INK)
		_box(Vector3(s * 0.759, 2.556, -2.344), Vector3(0.187, 0.074, 0.157), Color("dd7823"), Part.LENS)

func _mirror(p: Vector3, w: float, h: float) -> void:
	var bottom := p.y - h * 0.5
	var top := p.y + h * 0.5
	_shell([Vector4(bottom, w * 0.29, p.z - 0.046, p.z + 0.05),
		Vector4(bottom + 0.028, w * 0.50, p.z - 0.072, p.z + 0.066),
		Vector4(top - 0.028, w * 0.50, p.z - 0.072, p.z + 0.066),
		Vector4(top, w * 0.33, p.z - 0.038, p.z + 0.05)], INK, Part.PLAIN, 0.024, false, p.x)
	_box(p + Vector3(0, 0, 0.067), Vector3(w * 0.74, h - 0.055, 0.009), ZINC, Part.CHROME)

func _trim(front: float, rear: float) -> void:
	for z: float in ([front - 0.029] if _kind == 2 else [front - 0.029, rear + 0.029]):
		_shell([Vector4(0.246, _w - 0.09, z - 0.044, z + 0.044),
			Vector4(0.293, _w - 0.04, z - 0.067, z + 0.067),
			Vector4(0.425, _w - 0.036, z - 0.065, z + 0.065),
			Vector4(0.442, _w - 0.067, z - 0.048, z + 0.048)], INK, Part.PLAIN, 0.04)

# Вдали та же колёсная база и габариты. Краска запечена в вершины.
func _distant(front: float, rear: float) -> void:
	var bus := _kind == 0
	var top: float = [2.57, 2.29, 2.50][_kind]
	var bottom: float = [1.14, 1.25, 1.38][_kind]
	var toe: float = [0.0, 0.446, 0.0][_kind]
	var nose: float = [0.24, 1.217, 0.235][_kind]
	var sill := 0.96 if _kind == 1 else bottom
	var base := TEAL if bus else _color
	var stripe := INK if _kind == 2 else WHITE
	var y: float = [0.996, 0.648, 0.993][_kind]
	var rise := 0.135 if _kind == 1 else 0.0
	var bars := [Vector2(0.27, 0.27), Vector2(0.436, 0.436), Vector2(y, y + rise),
		Vector2(y + 0.134, y + 0.134 + rise), Vector2(sill, sill)]
	for i in 4:
		var lo: Vector2 = bars[i]
		var hi: Vector2 = bars[i + 1]
		for s: float in [-1.0, 1.0]:
			var x := s * _w
			_face(Vector3(x, lo.x, front), Vector3(x, hi.x, front), Vector3(x, hi.y, rear),
				Vector3(x, lo.y, rear), Vector3(s, 0, 0), [INK, base, stripe, base][i], 0)
	_face(Vector3(_w, 0.27, front), Vector3(-_w, 0.27, front), Vector3(-_w, sill, front), Vector3(_w, sill, front), Vector3.FORWARD, base, 0)
	_face(Vector3(_w, 0.27, rear), Vector3(-_w, 0.27, rear), Vector3(-_w, sill, rear), Vector3(_w, sill, rear), Vector3.BACK, base, 0)
	_box(Vector3(0, 0.716, front), Vector3(1.055, 0.414, 0.096), INK)
	var a := Vector3(_w, sill, front)
	var b := Vector3(_w, bottom, front + toe)
	var c := Vector3(_w, top - 0.216, front + nose)
	var d := Vector3(_w, top, c.z + 0.086)
	for pair in [[a, b], [b, c], [c, d]]:
		var u: Vector3 = pair[0]
		var v: Vector3 = pair[1]
		if u.y == v.y:
			continue
		var normal := Vector3(0, v.z - u.z, u.y - v.y).normalized()
		_face(u, v, Vector3(-_w, v.y, v.z), Vector3(-_w, u.y, u.z), normal, GLASS if u == b else _color, 0)
		for s: float in [-1.0, 1.0]:
			var x := s * _w
			var edge := rear if bus or u != b else front + (2.37 if _kind == 1 else 1.91)
			_face(Vector3(x, u.y, u.z), Vector3(x, v.y, v.z), Vector3(x, v.y, edge), Vector3(x, u.y, edge),
				Vector3(s, 0, 0), GLASS if u == b else _color, 0)
			if edge < rear:
				_face(Vector3(x, u.y, edge), Vector3(x, v.y, edge), Vector3(x, v.y, rear), Vector3(x, u.y, rear),
					Vector3(s, 0, 0), _color, 0)
	_face(d, Vector3(-_w, top, d.z), Vector3(-_w, top, rear), Vector3(_w, top, rear), Vector3.UP, _color, 0)
	_face(Vector3(_w, sill, rear), Vector3(_w, top, rear), Vector3(-_w, top, rear),
		Vector3(-_w, sill, rear), Vector3.BACK, GLASS if bus else _color, 0)
	if bus:
		_box(Vector3(0, 2.672, 1.461), Vector3(1.126, 0.22, 1.72), WHITE)
	elif _kind == 2:
		_box(Vector3(0, 0.747, 1.145), Vector3(1.46, 0.773, 3.735), INK)
		_box(Vector3(0, 1.148, 1.212), Vector3(2.076, 0.212, 3.641), STEEL)
		for s: float in [-1.0, 1.0]:
			_box(Vector3(s * 0.847, 1.537, 1.212), Vector3(0.388, 0.752, 3.641), WHITE)
