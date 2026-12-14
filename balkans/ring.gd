extends RefCounted

# Уровень состоит из 6×6 квадратов. В середине оставляем место 3×3
# под более частую сетку. У самого ближнего уровня отверстия нет.
const TICKS := 1920
const UNIT := 64.0
const BEACH := Color("b6a682")
const GRASS := Color("668151")
const WOODS := Color("294b38")
const ALPINE := Color("706e52")
const ROCK := Color("9d9585")
const SEA := Color("20586600")
var center: Vector2i
var pitch: int
var hole: int
var mesh: ArrayMesh
var _size: int
var _grid := PackedFloat32Array()
var _overlap := PackedFloat32Array()
var _delta := Vector2i.ZERO
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _uv := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _row := 0
var _surface := 0
var _fan := 0
var _palette := true

func _init(at: Vector2i, interval: int, block: int, opening: int, reuse = null, palette := true) -> void:
	center = at
	_palette = palette
	pitch = interval
	_size = block * 6
	hole = opening
	if reuse == null:
		return
	_delta = (center - reuse.center) / pitch
	if _delta == Vector2i.ZERO:
		# Центр остался на месте, но сдвинулся вырез под соседний уровень.
		_grid = reuse._grid
		_vertices = reuse._vertices
		_normals = reuse._normals
		_colors = reuse._colors
		_uv = reuse._uv
		_row = _size + 5
		_surface = _size + 1
	elif maxi(absi(_delta.x), absi(_delta.y)) < _size:
		_overlap = reuse._grid

# Сохраняем состояние между кадрами. На каждом уровне за раз считаем
# один ряд. За внешним краем нужны ещё две точки для нормалей.
func advance(source: Object, layouts: Dictionary, deadline: int) -> bool:
	var stride := _size + 5
	if _row == 0:
		_grid.resize(stride * stride)
	var rows := source.has_method("sample_node_row")
	while _row < stride:
		var south := center.y + (_row - stride / 2) * pitch
		var east := center.x - stride / 2 * pitch
		var latitude := -float(south) / TICKS
		# У соседних окон до двух третей отсчётов совпадает.
		var old_row := _row + _delta.y
		var repeat := not _overlap.is_empty() and old_row >= 0 and old_row < stride
		var sampled: bool = rows and not repeat and source.sample_node_row(
			float(east) / TICKS, latitude, float(pitch) / TICKS, _grid, _row * stride, stride)
		if not sampled:
			for i in stride:
				var pos := _row * stride + i
				if repeat and i + _delta.x >= 0 and i + _delta.x < stride:
					_grid[pos] = _overlap[old_row * stride + i + _delta.x]
				else:
					_grid[pos] = source.sample(float(east + i * pitch) / TICKS, latitude)
		_row += 1
		if Time.get_ticks_usec() >= deadline:
			return false
	if _surface == 0:
		var count := (_size + 1) * (_size + 1)
		_vertices.resize(count)
		_normals.resize(count)
		_colors.resize(count)
		_uv.resize(count)
	while _surface <= _size:
		_surface_row(_surface)
		_surface += 1
		if Time.get_ticks_usec() >= deadline:
			return false
	_overlap = PackedFloat32Array()
	var key := _size * 5 + hole
	if not layouts.has(key):
		while _fan < _size:
			_index_row(_fan)
			_fan += 2
			if Time.get_ticks_usec() >= deadline:
				return false
		layouts[key] = _indices
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = layouts[key]
	mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return true

func _surface_row(z: int) -> void:
	var stride := _size + 5
	var p := (z + 2) * stride + 2
	var j := z * (_size + 1)
	var dz := (z - _size / 2) * pitch
	for x in _size + 1:
		var dx := (x - _size / 2) * pitch
		var h := _grid[p]
		_vertices[j] = Vector3(dx * UNIT, h, dz * UNIT)
		# Текстура остаётся на месте при переносе начала координат.
		_uv[j] = Vector2((center.x + dx - 22 * TICKS) * 43, (center.y + dz + 42 * TICKS) * 58)
		# На внешнем краю берём тот же шаг, что на внутреннем краю соседа.
		var edge := x == 0 or z == 0 or x == _size or z == _size
		var r := 2 if edge or hole == 0 else 1
		var nx := _grid[p - r] - _grid[p + r]
		var nz := _grid[p - r * stride] - _grid[p + r * stride]
		var normal := Vector3(nx, 2.0 * r * pitch * UNIT, nz).normalized()
		_normals[j] = normal
		# В шейдере пейзажа нужен только признак суши в альфа-канале.
		_colors[j] = _color(h, normal.y) if _palette else (SEA if h <= 0.0 else GRASS)
		p += 1
		j += 1

func _color(h: float, vertical: float) -> Color:
	if h <= 0:
		return SEA
	var grass := BEACH.lerp(GRASS, smoothstep(0, 14, h))
	var mature := grass.lerp(WOODS, smoothstep(180, 810, h))
	var alpine := mature.lerp(ALPINE, smoothstep(1420, 1940, h))
	return alpine.lerp(ROCK, maxf(smoothstep(0.02, 0.16, 1.0 - vertical), smoothstep(1950, 2500, h)))

# Обходим по периметру квадрата 2×2. На внешней стороне пропускаем
# середину ребра. Один такой отрезок точно равен ребру крупной сетки.
# В углу пропускаем сразу две середины. Вырожденных треугольников нет.
func _index_row(z: int) -> void:
	var side := _size + 1
	var ring := [0, 1, 2, side + 2, 2 * side + 2, 2 * side + 1, 2 * side, side, 0]
	var x0 := (1 + ((hole - 1) & 1)) * (_size / 6)
	var z0 := (1 + ((hole - 1) >> 1)) * (_size / 6)
	for x in range(0, _size, 2):
		if hole != 0 and z >= z0 and z < z0 + _size / 2 and x >= x0 and x < x0 + _size / 2:
			continue
		var base := z * side + x
		var a := base
		for i in range(1, 9):
			if (i == 1 and z == 0) or (i == 3 and x == _size - 2) or (i == 5 and z == _size - 2) or (i == 7 and x == 0):
				continue
			var b := base + int(ring[i])
			_indices.append(base + side + 1)
			_indices.append(a)
			_indices.append(b)
			a = b

# Идём от мелкой сетки к крупной. Если точка попала в отверстие,
# её уже обработал предыдущий уровень.
func surface_height(east: float, south: float) -> float:
	var u := east / pitch + _size * 0.5
	var v := south / pitch + _size * 0.5
	if minf(u, v) < 0 or maxf(u, v) > _size:
		return -1.0
	var x := mini(int(u), _size - 1)
	var z := mini(int(v), _size - 1)
	u -= x
	v -= z
	var a := _corner(x, z)
	var b := _corner(x + 1, z)
	var c := _corner(x, z + 1)
	var d := _corner(x + 1, z + 1)
	# Диагонали соседних ячеек сходятся в центре квадрата 2×2.
	var weight := minf(u, v) if (x + z) % 2 == 0 else maxf(0.0, u + v - 1.0)
	return maxf(0.0, a + (b - a) * u + (c - a) * v + (a - b - c + d) * weight)

func _corner(x: int, z: int) -> float:
	var stride := _size + 5
	var i := (z + 2) * stride + x + 2
	# На границе сеток середину длинного ребра пропускаем в _index_row.
	if (x == 0 or x == _size) and z % 2 == 1:
		return 0.5 * (maxf(0.0, _grid[i - stride]) + maxf(0.0, _grid[i + stride]))
	if (z == 0 or z == _size) and x % 2 == 1:
		return 0.5 * (maxf(0.0, _grid[i - 1]) + maxf(0.0, _grid[i + 1]))
	return maxf(0.0, _grid[i])
