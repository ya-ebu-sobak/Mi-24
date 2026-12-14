extends RefCounted

# Сетка одного участка. В сборке проходим все ряды сразу. Без готового
# меша продолжаем со следующего ряда в пределах времени кадра.
const Terrain = preload("res://terrain.gd")
const CHUNKS := 6
const CELLS := Terrain.GRID_N / CHUNKS
const SEA_FLOOR := Color("2c351c")
const SAND := Color("8a7a58")
const GRASS := Color("61753f")
const FIELD := Color("5f6b3a")
const HILL := Color("6e6a5e")
const RIDGE := Color("7b7466")
const SNOW := Color("cfd4d8")

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
# У всех участков одинаковая сетка. Индексы сохраняются и при смене очереди.
var _indices := PackedInt32Array()

func fill(hs: PackedFloat32Array, key: Vector2i, first: int, deadline: int) -> int:
	var cells := CELLS
	var cx := key.x
	var cz := key.y
	var step := Terrain.SIZE / float(Terrain.GRID_N)
	var x0 := -Terrain.SIZE / 2.0 + cx * cells * step
	var z0 := -Terrain.SIZE / 2.0 + cz * cells * step
	if first == 0:
		var count := (cells + 1) * (cells + 1)
		_vertices.resize(count)
		_normals.resize(count)
		_colors.resize(count)
	# Цвет и нормаль общие для соседних треугольников, включая стыки участков.
	var n := Terrain.GRID_N
	var stride := n + 1
	var seabed := Color(SEA_FLOOR, 0.0)
	for i in range(first, cells + 1):
		var x := cx * cells + i
		var row := x * stride
		var left := maxi(0, x - 1) * stride
		var right := mini(n, x + 1) * stride
		var px := x0 + i * step
		for j in cells + 1:
			var z := cz * cells + j
			var k := row + z
			var h := hs[k]
			var idx := i * (cells + 1) + j
			_vertices[idx] = Vector3(px, h, z0 + j * step)
			var dx := hs[right + z] - hs[left + z]
			var dz := hs[row + mini(n, z + 1)] - hs[row + maxi(0, z - 1)]
			# В открытом море цвет и нормаль постоянны. На склонах дна
			# и у кромки воды оставляем обычный расчёт.
			if h == Terrain.SEA_DEPTH and dx == 0.0 and dz == 0.0:
				_normals[idx] = Vector3.UP
				_colors[idx] = seabed
				continue
			if x == 0 or x == n:
				dx *= 2
			if z == 0 or z == n:
				dz *= 2
			_normals[idx] = Vector3(-dx, 2 * step, -dz).normalized()
			# Отмечаем также низкий сухой берег. Высоты и треугольники не меняем.
			var wet := h < Terrain.WATER_LEVEL
			if not wet and h < 6.0 and x > 0 and x < n and z > 0 and z < n:
				wet = minf(minf(hs[k - stride], hs[k + stride]), minf(hs[k - 1], hs[k + 1])) < Terrain.WATER_LEVEL
			# Смешиваем цвета здесь, чтобы не вызывать функцию для каждой вершины.
			var tint: Color
			if h < 0.0:
				tint = SEA_FLOOR.lerp(SAND, smoothstep(-4.0, 0.0, h))
			elif h < 10.0:
				tint = SAND.lerp(GRASS, smoothstep(0.5, 10.0, h))
			elif h < 100.0:
				tint = GRASS.lerp(FIELD, smoothstep(10.0, 100.0, h))
			elif h < 250.0:
				tint = FIELD.lerp(HILL, smoothstep(100.0, 250.0, h))
			elif h < 420.0:
				tint = HILL.lerp(RIDGE, smoothstep(250.0, 420.0, h))
			else:
				tint = RIDGE.lerp(SNOW, smoothstep(420.0, 580.0, h))
			_colors[idx] = Color(tint, 0.0) if wet else tint
		if i > 0 and _indices.size() < i * cells * 6:
			# Та же диагональ, что в Terrain.surface(). Добавляем по одному ряду.
			for j in range(1, cells + 1):
				var k := i * (cells + 1) + j
				_indices.append(k - cells - 2)
				_indices.append(k - 1)
				_indices.append(k - cells - 1)
				_indices.append(k - 1)
				_indices.append(k)
				_indices.append(k - cells - 1)
		if Time.get_ticks_usec() >= deadline:
			return i + 1
	return cells + 1

func commit() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
