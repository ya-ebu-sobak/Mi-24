extends Node3D

# Высоты превью изолированы от сетки и сохранений кампании.
const Terrain = preload("res://split/terrain.gd")
const Scenery = preload("res://scenery.gd")
const CHUNKS := 12
const STREAM_RADIUS := 2
const SEA_FLOOR := -7.0
# SHA-256 распакованной плитки Mapzen N43E016.hgt.
const HGT_SHA256 := "ed6f89472bcd1a7ac84ccdab64d4d331030c44bedb5e1f60fbf16c1bb80ef207"
const HGT_SIDE := 3601
const HGT_BYTES := HGT_SIDE * HGT_SIDE * 2

var _chunks := {}                # Vector2i → MeshInstance3D или null для ровного дна
var _chunk_queue: Array = []     # недостающие чанки, ближайшие первыми
var _stream_cell := Vector2i(-1, -1)  # последняя ячейка стриминга
var _anchor := Vector2i(-1, -1)  # ближайший узел сетки
var _tm: StandardMaterial3D      # общий материал чанков рельефа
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

func build(path: String) -> bool:
	if not _hs.is_empty() or path.is_empty():
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() != HGT_BYTES:
		printerr("Нужен распакованный N43E016.hgt, ровно %d байт" % HGT_BYTES)
		return false
	var raw := file.get_buffer(HGT_BYTES)
	file.close()
	if raw.size() != HGT_BYTES:
		printerr("Не удалось прочитать весь файл высот")
		return false
	# Проверяем именно прочитанные байты, не открывая файл второй раз.
	var digest := HashingContext.new()
	if digest.start(HashingContext.HASH_SHA256) != OK or digest.update(raw) != OK:
		return false
	if digest.finish().hex_encode() != HGT_SHA256:
		printerr("Контрольная сумма не совпадает с N43E016.hgt")
		return false
	_hs = _sample_grid(raw)
	_tm = StandardMaterial3D.new()
	_tm.vertex_color_use_as_albedo = true
	_tm.roughness = 1.0
	_tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_environment()
	_build_water()
	return true

# Весь квадрат вычисляем до разбиения на участки. Соседи на границе получают
# одинаковые высоты, нормали и цвет независимо от направления движения.
func _sample_grid(raw: PackedByteArray) -> PackedFloat32Array:
	var n := Terrain.GRID_N
	var stride := n + 1
	var hs := PackedFloat32Array()
	hs.resize(stride * stride)
	var rows := PackedInt32Array()
	for j in stride:
		var z := roundi(3600 * (0.56 + (float(j) / n - 0.5) * Terrain.SIZE / 111120))
		rows.append(z * HGT_SIDE)
	for i in stride:
		var x := roundi(3600 * (0.50 + (float(i) / n - 0.5) * Terrain.SIZE / 80700))
		for j in stride:
			var index := 2 * (rows[j] + x)
			var h := raw[index] * 256 + raw[index + 1]
			if h >= 32768:
				h -= 65536
			hs[i * stride + j] = h if h > 1 else SEA_FLOOR
	_smooth_coast(hs, n)
	return hs

func _smooth_coast(hs: PackedFloat32Array, n: int) -> void:
	var stride := n + 1
	# Два прохода по общей сетке. Отдельный снимок сохраняет порядок выборки.
	for pass_id in 2:
		var src := hs.duplicate()
		for i in range(1, n):
			for k in range(i * stride + 1, (i + 1) * stride - 1):
				var center := src[k]
				if center > 16:
					continue
				var a := k - stride
				var b := k + stride
				# На ровном дне все девять отсчётов равны, фильтр ничего не меняет.
				if center == SEA_FLOOR and src[k - 1] == SEA_FLOOR and src[k + 1] == SEA_FLOOR \
						and src[a - 1] == SEA_FLOOR and src[a] == SEA_FLOOR and src[a + 1] == SEA_FLOOR \
						and src[b - 1] == SEA_FLOOR and src[b] == SEA_FLOOR and src[b + 1] == SEA_FLOOR:
					continue
				# Веса 1:2:1 по обеим осям, без внутреннего цикла по смещениям.
				var top := minf(src[a - 1], 12) + 2 * minf(src[a], 12) + minf(src[a + 1], 12)
				var mid := minf(src[k - 1], 12) + 2 * minf(center, 12) + minf(src[k + 1], 12)
				var low := minf(src[b - 1], 12) + 2 * minf(src[b], 12) + minf(src[b + 1], 12)
				var mean := (top + 2 * mid + low) / 16.0
				var height := lerpf(center, mean, 1.0 - smoothstep(5, 16, center))
				# Оставляем острова над водой, а узкие проливы под водой.
				hs[k] = maxf(height, Terrain.WATER_LEVEL + 0.6) if center > Terrain.WATER_LEVEL else minf(height, Terrain.WATER_LEVEL - 0.6)

func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var daylight := ProceduralSkyMaterial.new()
	daylight.sky_top_color = Color("074b99")
	daylight.sky_horizon_color = Color("c6d3d7")
	daylight.ground_horizon_color = daylight.sky_horizon_color
	daylight.ground_bottom_color = Color("807e68")
	daylight.sky_curve = 0.24
	# Облака на встроенной панораме неба, без дополнительных мешей.
	if Scenery.enabled("clouds"):
		var noise := FastNoiseLite.new()
		noise.frequency = 0.024
		var clouds := NoiseTexture2D.new()
		clouds.width = 512
		clouds.height = 1024
		clouds.seamless = true
		clouds.noise = noise
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.46, 0.87])
		ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 0.94, 0.80, 0.28)])
		clouds.color_ramp = ramp
		daylight.sky_cover = clouds
	sky.sky_material = daylight
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = true
	env.fog_light_color = Color("b6cfdf")
	env.fog_density = 0.000009
	env.fog_sky_affect = 0.08
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, -30, 0)
	sun.light_color = Color("ffefd4")
	sun.light_energy = 1.35
	add_child(sun)

func _build_water() -> void:
	var wm := PlaneMesh.new()
	wm.size = Vector2(Terrain.SIZE * 2.4, Terrain.SIZE * 2.4)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	mat.albedo_color = Color(0.1, 0.25, 0.35, 0.82)
	mat.roughness = 0.15
	# Мелкая рябь меняет только освещение. Уровень воды и берега прежние.
	if Scenery.enabled("water"):
		var noise := FastNoiseLite.new()
		noise.frequency = 0.09
		noise.fractal_octaves = 3
		var ripples := NoiseTexture2D.new()
		ripples.width = 256
		ripples.height = 256
		ripples.noise = noise
		ripples.seamless = true
		ripples.as_normal_map = true
		ripples.bump_strength = 2.0
		mat.normal_enabled = true
		mat.normal_texture = ripples
		mat.normal_scale = 0.45
		mat.uv1_scale = Vector3(wm.size.x / 270.0, wm.size.y / 95.0, 1.0)
		mat.albedo_color = Color(0.10, 0.33, 0.38, 0.82)
	wm.material = mat
	var water := MeshInstance3D.new()
	water.mesh = wm
	water.position = Vector3(0, Terrain.WATER_LEVEL, 0)
	add_child(water)
