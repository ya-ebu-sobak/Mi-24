extends Node3D

# Высоты превью изолированы от сетки и сохранений кампании.
const Terrain = preload("res://split/terrain.gd")
const Scenery = preload("res://scenery.gd")
const Daylight = preload("res://assets/scenery/daylight.gd")
const CHUNKS := 12
const STREAM_RADIUS := 2
const SEA_FLOOR := preload("res://split/elevation.gd").SEA_FLOOR
var _chunks := {}                # Vector2i → MeshInstance3D или null для ровного дна
var _chunk_queue: Array = []     # недостающие чанки, ближайшие первыми
var _stream_cell := Vector2i(-1, -1)  # последняя ячейка стриминга
var _anchor := Vector2i(-1, -1)  # ближайший узел сетки
var _tm: Material      # общий материал чанков рельефа
var _hs := PackedFloat32Array()

# Координаты камеры в плоскости XZ.
# Камера всегда смотрит на север (−Z). По X она видит до 8 км в обе
# стороны, по Z только вперёд. Сдвигаем окно за пол-чанка до границы,
# чтобы дать очереди 2 км на подготовку даже на широком экране.
func stream(p: Vector2) -> void:
	if _hs.is_empty():
		return
	var grid := (p + Vector2.ONE * (Terrain.SIZE * 0.5)) / (Terrain.SIZE / float(CHUNKS))
	var ci := Vector2i(grid.floor()).clampi(0, CHUNKS - 1)
	var anchor := Vector2i(grid.round()).clampi(0, CHUNKS)
	if ci == _stream_cell and anchor == _anchor:
		return
	_stream_cell = ci
	_anchor = anchor
	for key: Vector2i in _chunks.keys():
		var delta := (key - ci).abs()
		if maxi(delta.x, delta.y) > STREAM_RADIUS + 1:
			if _chunks[key] != null:
				_chunks[key].queue_free()
			_chunks.erase(key)
	var want: Array = []
	var reserve: Array = []
	# 6 × 4 вместо 5 × 5. Последний ряд оставляем для движения назад.
	for dx in range(-STREAM_RADIUS - 1, STREAM_RADIUS + 1):
		for dz in range(-STREAM_RADIUS - 1, 1):
			var key := anchor + Vector2i(dx, dz)
			if key.x < 0 or key.y < 0 or key.x >= CHUNKS or key.y >= CHUNKS:
				continue
			if _chunks.has(key):
				continue
			if _in_view(key):
				want.append(key)
			else:
				reserve.append(key)
	want.sort_custom(func(a, b):
		return Vector2(a).distance_to(Vector2(ci)) < Vector2(b).distance_to(Vector2(ci)))
	# Начинаем показ сразу после сборки видимой части. Запас достраиваем в движении.
	want.append_array(reserve)
	_chunk_queue = want

func _in_view(key: Vector2i) -> bool:
	var delta := key - _stream_cell
	return absi(delta.x) <= STREAM_RADIUS and delta.y >= -STREAM_RADIUS and delta.y <= 0

func view_ready() -> bool:
	return _stream_cell.x >= 0 and (_chunk_queue.is_empty() or not _in_view(_chunk_queue.front()))

# Проверяем бюджет между рядами, а не только между целыми чанками.
const CHUNK_BUDGET_US := 5500
const CHUNK_COMMIT_US := 4000
var _pending := Vector2i(-1, -1)
var _row := 0
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
# У всех участков одинаковая сетка. Индексы сохраняются и при смене очереди.
var _indices := PackedInt32Array()

func _process(_d: float) -> void:
	# Оставляем запас на последний ряд и задержки планировщика.
	var deadline := Time.get_ticks_usec() + CHUNK_BUDGET_US - 1000
	while not _chunk_queue.is_empty() and Time.get_ticks_usec() < deadline:
		var key: Vector2i = _chunk_queue.front()
		if not _chunks.has(key) and not _build_chunk(key.x, key.y, deadline):
			return
		_chunk_queue.pop_front()

# В обоих режимах вода непрозрачна. Проверяем всю сетку, включая общий край,
# чтобы даже островок в одну точку сохранил свою геометрию.
func _flat_seabed(cx: int, cz: int, cells: int) -> bool:
	for x in range(cx * cells, (cx + 1) * cells + 1):
		var start := x * (Terrain.GRID_N + 1) + cz * cells
		for i in range(start, start + cells + 1):
			if _hs[i] != SEA_FLOOR:
				return false
	return true

func _build_chunk(cx: int, cz: int, deadline: int) -> bool:
	var cells := Terrain.GRID_N / CHUNKS      # ячеек чанка (GRID_N кратен CHUNKS)
	var step := Terrain.SIZE / float(Terrain.GRID_N)
	var x0 := -Terrain.SIZE / 2.0 + cx * cells * step
	var z0 := -Terrain.SIZE / 2.0 + cz * cells * step
	if _pending != Vector2i(cx, cz):
		if _flat_seabed(cx, cz, cells):
			_chunks[Vector2i(cx, cz)] = null
			return true
		_pending = Vector2i(cx, cz)
		_row = 0
		var count := (cells + 1) * (cells + 1)
		_vertices.resize(count)
		_normals.resize(count)
		_colors.resize(count)
	# Цвет и нормаль общие для соседних треугольников, в том числе на стыках чанков.
	var n := Terrain.GRID_N
	var stride := n + 1
	var hs := _hs
	var seabed := coast_color(SEA_FLOOR, 1.0)
	for i in range(_row, cells + 1):
		var x := cx * cells + i
		for j in cells + 1:
			var z := cz * cells + j
			var h := hs[x * stride + z]
			var dx := hs[mini(n, x + 1) * stride + z] - hs[maxi(0, x - 1) * stride + z]
			var dz := hs[x * stride + mini(n, z + 1)] - hs[x * stride + maxi(0, z - 1)]
			var idx := i * (cells + 1) + j
			_vertices[idx] = Vector3(x0 + i * step, h, z0 + j * step)
			if h == SEA_FLOOR and dx == 0.0 and dz == 0.0:
				_normals[idx] = Vector3.UP
				_colors[idx] = seabed
				continue
			if x == 0 or x == n:
				dx *= 2
			if z == 0 or z == n:
				dz *= 2
			_normals[idx] = Vector3(-dx, 2 * step, -dz).normalized()
			_colors[idx] = coast_color(h, _normals[idx].y)
		if i > 0 and _indices.size() < i * cells * 6:
			# Индексы одинаковы для всех участков, добавляем по одному ряду.
			for j in range(1, cells + 1):
				var k := i * (cells + 1) + j
				_indices.append(k - cells - 2)
				_indices.append(k - 1)
				_indices.append(k - cells - 1)
				_indices.append(k - 1)
				_indices.append(k)
				_indices.append(k - cells - 1)
		_row = i + 1
		if Time.get_ticks_usec() >= deadline:
			return false
	if Time.get_ticks_usec() + CHUNK_COMMIT_US > deadline:
		return false
	var mi := MeshInstance3D.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = mesh
	mi.material_override = _tm
	add_child(mi)
	_chunks[Vector2i(cx, cz)] = mi
	_pending = Vector2i(-1, -1)
	return true

const GRASS := Color("315637")
const FOREST := Color("172e20")
const SAND := Color("978667")
const ROCK := Color("807d70")

func coast_color(h: float, vertical: float) -> Color:
	var rock := maxf(smoothstep(0.04, 0.21, 1.0 - vertical), smoothstep(780, 1280, h))
	var green := GRASS.lerp(FOREST, smoothstep(20, 350, h))
	return SAND.lerp(green, smoothstep(-1, 6, h)).lerp(ROCK, rock)

func build(grid: PackedFloat32Array) -> bool:
	var side := Terrain.GRID_N + 1
	if not _hs.is_empty() or grid.size() != side * side:
		return false
	_hs = grid
	var grain := Daylight.grain()
	# Только небо и свет. Все горы и берега берём из исходной плитки.
	var sunlight := Daylight.install(self, grain, false)
	var ground := Scenery.enabled("ground")
	var waves := Scenery.enabled("water")
	var heights: ImageTexture
	if ground or waves:
		var image := Image.create_from_data(side, side, false, Image.FORMAT_RF, grid.to_byte_array())
		image.generate_mipmaps()
		heights = ImageTexture.create_from_image(image)
	_tm = _material(preload("res://split/land.gdshader"), sunlight, grain, heights, ground)
	var sea := _material(preload("res://split/sea.gdshader"), sunlight, grain, heights, waves)
	sea.set_shader_parameter("sea_floor", SEA_FLOOR)
	sea.set_shader_parameter("clear_sky", not Scenery.enabled("clouds"))
	_build_water(sea)
	return true

func _material(shader: Shader, sunlight: Vector3, grain: ImageTexture, heights: ImageTexture, detail: bool) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("sunlight", sunlight)
	mat.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	mat.set_shader_parameter("simple", not detail)
	if detail:
		mat.set_shader_parameter("grain", grain)
		mat.set_shader_parameter("elevations", heights)
		mat.set_shader_parameter("extent", Terrain.SIZE)
	return mat

func _build_water(mat: ShaderMaterial) -> void:
	var wm := PlaneMesh.new()
	wm.size = Vector2(Terrain.SIZE * 2.4, Terrain.SIZE * 2.4)
	wm.material = mat
	var water := MeshInstance3D.new()
	water.mesh = wm
	water.position = Vector3(0, Terrain.WATER_LEVEL, 0)
	add_child(water)
