extends RefCounted

# Декоративная панорама за морем. Без коллизий, дорог и игровой высоты.
# В каждом поясе заданы радиус берега, ширина склона, средняя высота и
# число отрезков. Последний отрезок замыкается на первый без шва.
const BELTS := [
	[15200.0, 4900.0, 1260.0, 720, 9],
	[20900.0, 9100.0, 2860.0, 880, 12],
	[30700.0, 9900.0, 4540.0, 1024, 14],
]
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _faces := PackedInt32Array()
var _noise := FastNoiseLite.new()

func build(simple: bool) -> ArrayMesh:
	_noise.seed = 32745
	_noise.frequency = 1.0
	_noise.fractal_octaves = 3
	for i in BELTS.size():
		_belt(i, simple)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	# В Compatibility дальние склоны иногда получают одинаковую глубину.
	# Обратный порядок задаёт обход по часовой стрелке и рисует дальний пояс первым.
	_faces.reverse()
	arrays[Mesh.ARRAY_INDEX] = _faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _belt(layer: int, simple: bool) -> void:
	var spec: Array = BELTS[layer]
	var columns: int = spec[3]
	var rows: int = spec[4]
	if simple:
		columns /= 2
		rows = rows * 2 / 3
	var stride := rows + 1
	var start := _points.size()
	var scale := 0.00029 / (1.0 + 0.25 * layer)
	var offset := layer * 18.2
	for i in columns:
		var a := i * TAU / columns
		var axis := Vector2(sin(a), -cos(a))
		var broad := _noise.get_noise_2d(axis.x * 2.7 + offset, axis.y * 2.7)
		var head := _noise.get_noise_2d(axis.x * 9.7, axis.y * 9.7 + offset)
		var saddle := 1.0 - 0.67 * smoothstep(0.81, 1.0, cos(a - 1.9 - layer * 0.12))
		var radius: float = spec[0] + broad * 1600.0 + head * 520.0
		var width: float = spec[1] * (1.0 + broad * 0.18 + 0.17 * cos(6.0 * a + offset))
		var peaks := 0.98 + 0.38 * cos(4.0 * a + 4.3 * layer) + 0.232 * sin(9.0 * a - offset) + broad * 0.30 + head * 0.19
		var height: float = spec[2] * clampf(peaks, 0.32, 1.63) * saddle
		for j in stride:
			var t := 1.33 * j / rows
			var p := axis * (radius + t * width)
			var front := minf(t, 1.0 - 2.7 * (t - 1.0))
			var detail := _noise.get_noise_2d(p.x * scale, p.y * scale)
			var cut := _noise.get_noise_2d(p.y * scale * 2.75 + 59.03, p.x * scale * 2.75)
			var h := height * front * (1.05 + 0.19 * detail - 0.092 * absf(cut))
			_points.append(Vector3(p.x, -62.0 if j == 0 else h, p.y))
	# Одна сетка на три пояса. Нормали сглаживаются и на замыкающем ребре.
	for i in columns:
		var base := start + i * stride
		var right := start + (i + 1) % columns * stride
		var left := start + posmod(i - 1, columns) * stride
		for j in stride:
			var side := _points[right + j] - _points[left + j]
			var rise := _points[base + mini(j + 1, rows)] - _points[base + maxi(j - 1, 0)]
			_normals.append(side.cross(rise).normalized())
			if j < rows:
				_faces.append(base + j)
				_faces.append(right + j)
				_faces.append(base + j + 1)
				_faces.append(base + j + 1)
				_faces.append(right + j)
				_faces.append(right + j + 1)
