extends RefCounted

# Вымышленная долина. Ряды хребтов задают силуэт, шум дробит склоны.
# Расстояние до берега, ширина склона, высота, число лучей и ярусов.
const RANGES := [
	[1770.0, 970.0, 397.0, 384, 18],
	[2790.0, 1590.0, 985.0, 320, 15],
	[4680.0, 2390.0, 2070.0, 288, 13],
	[7320.0, 2860.0, 2980.0, 272, 12],
	[10150.0, 2910.0, 3460.0, 224, 10],
]
# Центр, полуоси, высота и поворот острова. Внутри озера вершины
# вместе с деревьями ниже 60 м.
const ISLANDS := [
	[Vector2(-650, 76), Vector2(262, 126), 34, -0.28],
	[Vector2(-366, -86), Vector2(73, 40), 12, -0.46],
	[Vector2(612, -566), Vector2(258, 114), 31, 0.39],
	[Vector2(388, -730), Vector2(86, 42), 14, 0.40],
	[Vector2(-147, -1100), Vector2(124, 46), 15, 0.22],
	[Vector2(445, 880), Vector2(207, 127), 34, 0.55],
	[Vector2(-425, 1123), Vector2(160, 64), 28, -0.13],
]

# Небольшое плато на западном острове. Высота и границы жилой части
# одинаковы для обеих плотностей сетки.
const TERRACE := 4.8
const RINGS := [0.0, 0.0, 0.83, 0.70, 0.51, 0.38, 0.26, 0.135, 0.0]
const SIMPLE_RINGS := [0.0, 0.0, 0.83, 0.38, 0.18, 0.0]

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _faces := PackedInt32Array()
var _rim := PackedVector3Array()
var _depth := PackedVector2Array()
var _shelf := PackedInt32Array()
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _trees: Array[Transform3D] = []
var _tint := PackedColorArray()
var _low := false
var _shade := PackedByteArray()

func build(low: bool) -> void:
	_low = low
	_shade.resize(512 * 512)
	_rng.seed = 59304
	_noise.frequency = 1.0
	_noise.seed = 617
	_noise.fractal_octaves = 3
	for layer in RANGES.size():
		_range(layer)
	for i in ISLANDS.size():
		_island(i)

func _range(layer: int) -> void:
	var spec: Array = RANGES[layer]
	var columns: int = spec[3]
	var rows: int = spec[4]
	if _low:
		columns = columns * 5 / 8
		rows = rows * 2 / 3
	var start := _points.size()
	var shore := _rim.size()
	var scale := 0.0028 / (1.0 + layer * 0.6)
	var offset := 31.4 * layer
	for i in columns:
		var a := i * TAU / columns
		var ray := Vector2(sin(a), -cos(a))
		var broad := _noise.get_noise_2d(ray.x * 2.1 + offset, ray.y * 2.1)
		var detail := _noise.get_noise_2d(ray.x * 5.65, ray.y * 5.65 + offset)
		var inlet := smoothstep(0.76, 0.995, cos(a + 0.031))
		var radius: float = spec[0] + broad * 425.0 + detail * 196.0
		if layer == 0:
			radius = maxf(1205.0, radius + 1530.0 * inlet + 320.0 * sin(4.0 * a + 0.7))
			_shallows(ray * radius, ray * (-64.0 - 29.0 * detail))
		var width: float = spec[1] * (1.0 + 0.12 * sin(5.0 * a + offset) + detail * 0.115)
		var shape := 0.87 + 0.24 * sin(4.25 * layer + 4.0 * a + 0.73) + 0.155 * cos(8.0 * a + 2.4 + layer * 1.88) + 0.22 * broad + 0.245 * detail
		var height: float = spec[2] * clampf(shape, 0.27, 1.38)
		height *= 1.0 - inlet * (0.66 - layer * 0.09)
		for j in rows + 1:
			var t := 1.49 * j / rows
			if j == 1:
				t = 0.009
			var r := minf(15750.0, radius + t * width)
			var at := ray * r
			var rock := _noise.get_noise_2d(at.x * scale, at.y * scale)
			var ridge := maxf(0.0, 1.0 - absf(t - 1.0) * (1.0 if t < 1.0 else 2.08))
			if layer < 2:
				ridge = smoothstep(0.0, 1.0, ridge)
			var h := height * ridge * (1.0 + rock * 0.175)
			if layer > 0:
				var cut := _noise.get_noise_2d(at.y * scale * 2.9 + 42.0, at.x * scale * 2.9)
				h += (0.21 - absf(cut)) * minf(220.0, height * 0.34) * ridge
			if j == 1 and layer == 0:
				h = 1.7 + rock
			_points.append(Vector3(at.x, maxf(0.0, h), at.y))
	_surface(start, columns, rows)
	if layer == 0:
		_join(shore, columns, 1, _shelf)
		_grove(start, columns, rows, 3800 if _low else 9250, false)

func _island(index: int) -> void:
	var spec: Array = ISLANDS[index]
	var center: Vector2 = spec[0]
	var size: Vector2 = spec[1]
	var steps := clampi(roundi(size.x * (0.25 if _low else 0.44)), 40, 120)
	var rows := 5 if _low else 8
	var start := _points.size()
	var shore := _rim.size()
	var buildable := PackedVector3Array()
	var rings := SIMPLE_RINGS if _low else RINGS
	for i in steps:
		var a := i * TAU / steps
		var dir := Vector2.from_angle(a)
		var rough := _noise.get_noise_2d(dir.x * 2.2 + index * 17.0, dir.y * 2.2)
		var spoke := (dir * size).rotated(spec[3]) * (1.0 + rough * 0.155 + 0.069 * cos(5.0 * a + index))
		_shallows(center + spoke, spoke.normalized() * minf(66.0, 0.45 * size.y))
		for j in rows + 1:
			var t := float(j) / rows
			if j == 1:
				t = 0.055
			var at := center + spoke * (1.0 - t)
			var rock := _noise.get_noise_2d(at.x * 0.018, at.y * 0.018)
			var h: float = spec[2] * sin(t * PI * 0.5) * clampf(0.85 + rock * 0.32, 0.55, 1.07)
			_points.append(Vector3(at.x, h, at.y))
			if index == 0:
				if j >= 2:
					at = center + (dir * size).rotated(spec[3]) * rings[j]
					h = lerpf(TERRACE, h, smoothstep(0.0, 0.33, 0.38 - rings[j]))
				buildable.append(Vector3(at.x, h, at.y))
	_surface(start, steps, rows)
	_join(shore, steps, 1, _shelf)
	_grove(start, steps, rows, int(size.x * size.y / (47.0 if _low else 25.0)), true, buildable)
	if not buildable.is_empty():
		for i in buildable.size():
			_points[start + i] = buildable[i]
		_normals.resize(start)
		_normals_for(start, steps, rows, true)

func _shallows(edge: Vector2, extension: Vector2) -> void:
	_rim.append(Vector3(edge.x, 0.18, edge.y))
	_rim.append(Vector3(edge.x + extension.x, 0.18, edge.y + extension.y))
	_depth.append(Vector2.ZERO)
	_depth.append(Vector2.RIGHT)

func _surface(start: int, columns: int, rows: int) -> void:
	_normals_for(start, columns, rows)
	_join(start, columns, rows, _faces)

func _normals_for(start: int, columns: int, rows: int, flat := false) -> void:
	for i in columns:
		var k := start + i * (rows + 1)
		var left := start + posmod(i - 1, columns) * (rows + 1)
		var right := start + (i + 1) % columns * (rows + 1)
		for j in rows + 1:
			var side := _points[right + j] - _points[left + j]
			var rise := _points[k + mini(j + 1, rows)] - _points[k + maxi(j - 1, 0)]
			var normal := side.cross(rise).normalized()
			if normal == Vector3.ZERO or (flat and is_equal_approx(_points[k + j].y, TERRACE)):
				normal = Vector3.UP
			_normals.append(-normal if normal.y < 0.0 else normal)

func _join(start: int, columns: int, rows: int, indices: PackedInt32Array) -> void:
	var at := indices.size()
	indices.resize(at + columns * rows * 6)
	for i in columns:
		var a := start + i * (rows + 1)
		var b := start + (i + 1) % columns * (rows + 1)
		for j in rows:
			indices[at] = a + j
			indices[at + 1] = b + j
			indices[at + 2] = a + j + 1
			indices[at + 3] = a + j + 1
			indices[at + 4] = b + j
			indices[at + 5] = b + j + 1
			at += 6

func _sample(points: PackedVector3Array, a: int, b: int, u: float, v: float) -> Vector3:
	if u + v > 1.0:
		return points[b + 1] * (u + v - 1.0) + (1.0 - v) * points[b] + (1.0 - u) * points[a + 1]
	return points[a] * (1.0 - u - v) + u * points[b] + v * points[a + 1]

func _grove(start: int, columns: int, rows: int, count: int, island: bool,
		buildable := PackedVector3Array()) -> void:
	for i in count:
		var col := _rng.randi_range(0, columns - 1)
		var j := _rng.randi_range(1, rows - 2 if island else rows * 3 / 5)
		var a := start + col * (rows + 1) + j
		var b := start + (col + 1) % columns * (rows + 1) + j
		var u := _rng.randf()
		var v := _rng.randf()
		var p := _points[a] * (1.0 - u - v) + u * _points[b] + v * _points[a + 1]
		if u + v > 1.0:
			p = _points[b + 1] * (u + v - 1.0) + (1.0 - v) * _points[b] + (1.0 - u) * _points[a + 1]
		if p.y < 3.2 or _normals[a].y < 0.65:
			continue
		var grove := _noise.get_noise_2d(p.x * 0.027, p.z * 0.027)
		if grove < -0.31:
			continue
		var h := _rng.randf_range(7.0, 18.0) if island else _rng.randf_range(12.0, 33.0)
		var width := h * _rng.randf_range(0.39, 0.61)
		var color := Color("0c383b").lerp(Color("366128"), clampf(grove + 0.2, 0.0, 1.0))
		color.a = _rng.randf()
		if not buildable.is_empty():
			# Сохраняем порядок жеребьёвки деревьев на остальных островах.
			p = _sample(buildable, a - start, b - start, u, v)
			var spec: Array = ISLANDS[0]
			var local := (Vector2(p.x, p.z) - Vector2(spec[0])).rotated(-spec[3])
			var r := (local / Vector2(spec[1])).length()
			var grove_limit := 0.457 if local.y < 0 or local.x < -112 else 0.36
			var coast := r > 0.82 and (local.y < 45.0 or local.x < -136)
			if p.y < 3.1 or (r > grove_limit and not coast):
				continue
		_trees.append(Transform3D(Basis.from_scale(Vector3(width, h, width)), p - Vector3.UP * (0.16 * h)))
		_tint.append(color)
		if island:
			# В пологих рощах рисуем тень в общей карте с шагом шесть метров.
			var start_px := int(256.0 + p.x / 6.0) + 512 * int(256.0 + p.z / 6.0)
			for step in int(h * 0.41):
				var k := start_px + step * 512 + step * 3 / 5
				_shade[k] = maxi(_shade[k], 230 - step * 13)

# Тень посёлка попадает в ту же карту, что и тени рощ.
func shadow(at: Vector3, direction: Vector3, radius: float) -> void:
	var a := Vector2(256, 256) + Vector2(at.x, at.z) / 6.0
	var b := a + Vector2(direction.x, direction.z) / 6.0
	var w := radius / 6.0
	for y in range(floori(minf(a.y, b.y) - w), ceili(maxf(a.y, b.y) + w)):
		for x in range(floori(minf(a.x, b.x) - w), ceili(maxf(a.x, b.x) + w)):
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
			var k := x + y * 512
			_shade[k] = maxi(_shade[k], roundi(215.0 * (1.0 - smoothstep(w * 0.41, w + 0.48, d))))

func shade() -> ImageTexture:
	var image := Image.create_from_data(512, 512, false, Image.FORMAT_R8, _shade)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _mesh(points: PackedVector3Array, indices: PackedInt32Array, land: bool) -> ArrayMesh:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_INDEX] = indices
	if land:
		data[Mesh.ARRAY_NORMAL] = _normals
	else:
		data[Mesh.ARRAY_TEX_UV] = _depth
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return mesh

func slopes() -> ArrayMesh:
	return _mesh(_points, _faces, true)

func shelves() -> ArrayMesh:
	return _mesh(_rim, _shelf, false)

func pines() -> MultiMesh:
	var forest := MultiMesh.new()
	forest.transform_format = MultiMesh.TRANSFORM_3D
	forest.use_colors = true
	forest.mesh = QuadMesh.new()
	forest.instance_count = _trees.size()
	for i in _trees.size():
		forest.set_instance_transform(i, _trees[i])
		forest.set_instance_color(i, _tint[i])
	return forest
