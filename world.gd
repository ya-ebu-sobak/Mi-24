extends Node3D

const Scenery = preload("res://scenery.gd")
# Декорации: небо, солнце, рельеф, вода, дороги, площадка, деревья, здания.
# Только построение сцены, никакой логики; детерминировано по seed,
# чтобы в мультиплеере у всех клиентов мир был одинаковый.

const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")

const ROAD_HALF := 5.0
const DECK_HALF := 6.5
# Чанковый рельеф (этап 11 плана §14): карта делится на CHUNKS×CHUNKS чанков,
# вокруг игрока держатся готовые чанки (STREAM_RADIUS по/manhattan), дальние
# выгружаются. Построение одного чанка может занять несколько кадров.
const CHUNKS := 6
const STREAM_RADIUS := 2

var rng := RandomNumberGenerator.new()
var terrain := Terrain.new()
# AABB построек (центр + половинные размеры) — отдаётся weapons.gd для попаданий
var building_boxes: Array = []
var _return_cell := Vector2i(-1, -1)
var _chunks := {}                # Vector2i → MeshInstance3D (чанки рельефа)
var _chunk_queue: Array = []     # недостающие чанки, ближайшие первыми
var _stream_cell := Vector2i(-1, -1)  # последняя ячейка стриминга
var _tm: Material      # общий материал чанков рельефа
var _hs := PackedFloat32Array()  # кэш сетки высот (Тем.high дорог — берём отсюда)
var _structs_root: Node3D        # контейнер построек структур (депо/заводы/аэродромы)

# Стриминг рельефа (этап 11): вызывается из main каждый кадр с XZ игрока.
# Держит готовые чанки в радиусе STREAM_RADIUS, дальние выгружает.
func stream(p: Vector2) -> void:
	var cell := Terrain.SIZE / float(CHUNKS)
	var ci := Vector2i(
		clampi(int((p.x + Terrain.SIZE / 2.0) / cell), 0, CHUNKS - 1),
		clampi(int((p.y + Terrain.SIZE / 2.0) / cell), 0, CHUNKS - 1))
	# В пределах ячейки состав и порядок очереди не меняются.
	if ci == _stream_cell:
		return
	_stream_cell = ci
	for key: Vector2i in _chunks.keys():
		var delta := (key - ci).abs()
		if _return_cell.x >= 0 and _return_cell.distance_squared_to(key) <= 2:
			continue
		if maxi(delta.x, delta.y) > STREAM_RADIUS + 1:
			_chunks[key].queue_free()
			_chunks.erase(key)
	var want: Array = []
	for dx in range(-STREAM_RADIUS, STREAM_RADIUS + 1):
		for dz in range(-STREAM_RADIUS, STREAM_RADIUS + 1):
			var key := ci + Vector2i(dx, dz)
			if key.x < 0 or key.y < 0 or key.x >= CHUNKS or key.y >= CHUNKS:
				continue
			if _chunks.has(key):
				continue
			want.append(key)
	want.sort_custom(func(a, b):
		return Vector2(a).distance_to(Vector2(ci)) < Vector2(b).distance_to(Vector2(ci)))
	var changed := _chunk_queue.is_empty() != want.is_empty()
	_chunk_queue = want
	if changed:
		streaming_changed.emit()

# Пока камера летает с учебным рейсом, оставляем у игрока загруженными
# его участок и ближайших соседей. Вылет сразу после Esc остаётся возможным.
func begin_preview() -> void:
	_return_cell = _stream_cell

func end_preview() -> void:
	if _return_cell.x < 0:
		return
	var cell := Terrain.SIZE / float(CHUNKS)
	var point := (Vector2(_return_cell) + Vector2.ONE * 0.5) * cell - Vector2.ONE * Terrain.SIZE * 0.5
	_return_cell = Vector2i(-1, -1)
	stream(point)

signal streaming_changed()

func is_streaming() -> bool:
	return not _chunk_queue.is_empty()

func has_view_ground() -> bool:
	# Очередь отсортирована по расстоянию. Ждём только центральные 3×3.
	return _chunks.has(_stream_cell) and (_chunk_queue.is_empty() or _stream_cell.distance_squared_to(_chunk_queue[0]) > 2)

# Проверяем бюджет между рядами, а не только между целыми чанками.
const CHUNK_BUDGET_US := 4900
const CHUNK_COMMIT_US := 4000
const SEA_FLOOR := Color("2c351c")
const SAND := Color("8a7a58")
const GRASS := Color("61753f")
const FIELD := Color("5f6b3a")
const HILL := Color("6e6a5e")
const RIDGE := Color("7b7466")
const SNOW := Color("cfd4d8")
var _pending := Vector2i(-1, -1)
var _row := 0
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
# У всех участков одинаковая сетка. Индексы сохраняются и при смене очереди.
var _indices := PackedInt32Array()

func _process(_d: float) -> void:
	var deadline := Time.get_ticks_usec() + CHUNK_BUDGET_US
	while not _chunk_queue.is_empty() and Time.get_ticks_usec() < deadline:
		var key: Vector2i = _chunk_queue.front()
		if not _chunks.has(key) and not _build_chunk(key.x, key.y, deadline):
			return
		_chunk_queue.pop_front()
		if _chunk_queue.is_empty():
			streaming_changed.emit()

func _build_chunk(cx: int, cz: int, deadline: int) -> bool:
	var cells := Terrain.GRID_N / CHUNKS      # ячеек чанка (GRID_N кратен CHUNKS)
	var step := Terrain.SIZE / float(Terrain.GRID_N)
	var x0 := -Terrain.SIZE / 2.0 + cx * cells * step
	var z0 := -Terrain.SIZE / 2.0 + cz * cells * step
	if _pending != Vector2i(cx, cz):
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
	var seabed := Color(SEA_FLOOR, 0.0)
	for i in range(_row, cells + 1):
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

# Достаточно ли пологое место (чтобы деревья и здания не висели на крутых склонах)
func _flat_spot(x: float, z: float, h0: float, d := 40.0, maxd := 16.0) -> bool:
	return absf(Terrain.height(x + d, z) - h0) < maxd \
		and absf(Terrain.height(x - d, z) - h0) < maxd \
		and absf(Terrain.height(x, z + d) - h0) < maxd \
		and absf(Terrain.height(x, z - d) - h0) < maxd

# Выбор точки остаётся прежним, но основание ставим на треугольник видимой сетки.
static func _tree_transform(p: Vector2, s: float, height: float) -> Transform3D:
	var y := Terrain.surface(p.x, p.y) + height * s * 0.5
	return Transform3D(Basis().scaled(Vector3.ONE * s), Vector3(p.x, y, p.y))

# На каждом треугольнике высота линейна. Минимум под прямоугольником
# лежит в углу, в узле сетки или там, где ребро сетки пересекает стену.
static func _foundation_bottom(p: Vector2, half: Vector2) -> float:
	var a := p - half
	var b := p + half
	var step := Terrain.SIZE / float(Terrain.GRID_N)
	var xs := [a.x, b.x]
	var zs := [a.y, b.y]
	for k in range(ceili(a.x / step), ceili(b.x / step)):
		xs.append(k * step)
	for k in range(ceili(a.y / step), ceili(b.y / step)):
		zs.append(k * step)
	var low := INF
	for x: float in xs:
		for z: float in zs:
			low = minf(low, Terrain.surface(x, z))
	# Диагонали сетки идут по прямым x + z = k * step.
	for k in range(ceili((a.x + a.y) / step), ceili((b.x + b.y) / step)):
		var total := k * step
		for x: float in [maxf(a.x, total - b.y), minf(b.x, total - a.y)]:
			low = minf(low, Terrain.surface(x, total - x))
	return low - 0.08

# Один дополнительный набор для всего посёлка. Крыши, окна и двери не сдвигаем.
func _foundations(placements: Array[Transform3D]) -> void:
	if placements.is_empty():
		return
	var bases := MultiMesh.new()
	bases.transform_format = MultiMesh.TRANSFORM_3D
	bases.mesh = BoxMesh.new()
	bases.instance_count = placements.size()
	for i in placements.size():
		bases.set_instance_transform(i, placements[i])
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color = Color("655f56")
	concrete.roughness = 1.0
	var stand := MultiMeshInstance3D.new()
	stand.name = "Foundations"
	stand.material_override = concrete
	stand.multimesh = bases
	add_child(stand)

func build(world_seed: int) -> void:
	_pending = Vector2i(-1, -1)
	rng.seed = world_seed
	var env := Environment.new()
	var sky := Sky.new()
	var daylight := ProceduralSkyMaterial.new()
	daylight.sky_top_color = Color("074b99")
	daylight.sky_horizon_color = Color("b5cddd")
	daylight.ground_horizon_color = daylight.sky_horizon_color
	# Нижняя часть панорамы продолжает дымку над водой за границей обзора.
	daylight.ground_bottom_color = Color("67889d")
	daylight.ground_curve = 0.125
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
	env.fog_density = 0.00012
	env.fog_sky_affect = 0.08
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, -30, 0)
	sun.light_color = Color("ffefd4")
	sun.light_energy = 1.35
	add_child(sun)
	var hs := Heights.read()
	# Сетка высот — источник истины для Terrain.surface() (юниты, дороги, мосты)
	Terrain.set_grid(hs)
	# кэш для чанков: Terrain.height дорог, чанки читают готовые высоты отсюда
	_hs = hs
	# рельеф больше не единый меш: чанки строятся вокруг игрока (_build_chunk)
	_tm = Scenery.land_material()
	_stream_cell = Vector2i(-1, -1)
	stream(Vector2(Terrain.BASE_X, Terrain.BASE_Z))
	_build_water()
	_build_roads()
	# мосты — физические препятствия: снаряд попадает в настил, а не в воду под ним
	building_boxes.append_array(Terrain.bridge_boxes())
	# площадки: база + авиабазы подскока у фронта (перезарядка и ремонт) + зеркальный
	# аэродром противника (был только на карте — в мире у врага не было ничего)
	for pad_xy: Vector2 in [Vector2(Terrain.BASE_X, Terrain.BASE_Z), Vector2(-Terrain.AIRBASES[0].x, Terrain.AIRBASES[0].y)] + Terrain.AIRBASES:
		var pad := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 14.0
		pm.bottom_radius = 14.0
		pm.height = 0.3
		pad.mesh = pm
		pad.position = Vector3(pad_xy.x, 0.15, pad_xy.y)
		var padm := StandardMaterial3D.new()
		padm.albedo_color = Color("4a4a48")
		pad.material_override = padm
		add_child(pad)
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 10.0
		rm.bottom_radius = 10.0
		rm.height = 0.02
		ring.mesh = rm
		ring.position = Vector3(pad_xy.x, 0.32, pad_xy.y)
		var ringm := StandardMaterial3D.new()
		ringm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ringm.albedo_color = Color("c8b24a") if pad_xy != Vector2(Terrain.BASE_X, Terrain.BASE_Z) else Color.WHITE
		ring.material_override = ringm
		add_child(ring)
	# деревья
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 2.2
	cone.height = 9.0
	cone.radial_segments = 5
	cone.rings = 1
	var tmm := MultiMesh.new()
	tmm.transform_format = MultiMesh.TRANSFORM_3D
	var simple := OS.get_cmdline_user_args().has("--simple-trees")
	tmm.mesh = cone if simple else Scenery.conifer(cone.height, cone.bottom_radius)
	tmm.instance_count = 1100
	for i in 1100:
		var p := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(90.0, 4800.0)
		var h := Terrain.height(p.x, p.y)
		while p.length() < 90.0 or h < 1.0 or h > 80.0 or not _flat_spot(p.x, p.y, h):
			p = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(90.0, 4800.0)
			h = Terrain.height(p.x, p.y)
		var s := rng.randf_range(0.7, 1.7)
		tmm.set_instance_transform(i, _tree_transform(p, s, cone.height))
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = tmm
	var trm := StandardMaterial3D.new()
	if simple:
		trm.albedo_color = Color("2f4a2a")
	else:
		trm.vertex_color_use_as_albedo = true
	tmi.material_override = trm
	add_child(tmi)
	# здания
	var bmm := MultiMesh.new()
	bmm.transform_format = MultiMesh.TRANSFORM_3D
	bmm.use_colors = true
	bmm.mesh = BoxMesh.new()
	bmm.instance_count = 70
	var foundations: Array[Transform3D] = []
	for i in 70:
		var p := Vector2(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000))
		var h := Terrain.height(p.x, p.y)
		while p.length() < 120.0 or h < 1.0 or h > 80.0 or not _flat_spot(p.x, p.y, h):
			p = Vector2(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000))
			h = Terrain.height(p.x, p.y)
		var sc := Vector3(rng.randf_range(8, 26), rng.randf_range(5, 16), rng.randf_range(8, 26))
		var bpos := Vector3(p.x, h + sc.y * 0.5 - 1.0, p.y)
		bmm.set_instance_transform(i, Transform3D(Basis().scaled(sc), bpos))
		var bottom := _foundation_bottom(p, Vector2(sc.x, sc.z) * 0.5)
		var floor_y := bpos.y - sc.y * 0.5
		if floor_y > bottom:
			var base_scale := Vector3(sc.x, floor_y - bottom, sc.z)
			var center := Vector3(p.x, (bottom + floor_y) * 0.5, p.y)
			foundations.append(Transform3D(Basis().scaled(base_scale), center))
		bmm.set_instance_color(i, Color.from_hsv(rng.randf_range(0.08, 0.14), 0.12, rng.randf_range(0.5, 0.75)))
		# AABB для попаданий: пуля/ракета бьёт в стену здания, а не в землю под ним
		building_boxes.append([bpos, sc * 0.5])
	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = bmm
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	if not OS.get_cmdline_user_args().has("--simple-buildings"):
		bm.albedo_texture = ImageTexture.create_from_image(Scenery.building_atlas())
		bm.texture_repeat = false
	bmi.material_override = bm
	add_child(bmi)
	_foundations(foundations)
	_struct_box_from = building_boxes.size()

func _build_water() -> void:
	var wm := PlaneMesh.new()
	wm.size = Vector2(Terrain.SIZE * 2.4, Terrain.SIZE * 2.4)
	var mat := StandardMaterial3D.new()
	# Непрозрачная вода скрывает границы загруженного дна.
	mat.albedo_color = Color(0.1, 0.25, 0.35)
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
		mat.albedo_color = Color(0.10, 0.33, 0.38)
	wm.material = mat
	var water := MeshInstance3D.new()
	water.mesh = wm
	water.position = Vector3(0, Terrain.WATER_LEVEL, 0)
	add_child(water)

# Дороги и мосты: единый меш из профилей Terrain.profiles() (шаг 10 м,
# высота = реальный меш + 15 см, мокрые участки — настил моста).
func _build_roads() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var road_col := Color("3d3830")
	var deck_col := Color("55524c")
	var rail_col := Color("7a7264")
	var pier_col := Color("6b675e")
	for prof in Terrain.profiles():
		var pts: PackedVector2Array = prof["pts"]
		var ys: PackedFloat32Array = prof["y"]
		var deck: PackedByteArray = prof["deck"]
		var n := pts.size()
		if n < 2:
			continue
		var nrm := PackedVector2Array()
		nrm.resize(n)
		for i in n:
			var t := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
			nrm[i] = Vector2(-t.y, t.x)   # усреднённая нормаль — стыки без щелей
		for i in n - 1:
			var p0 := pts[i]
			var p1 := pts[i + 1]
			var n0 := nrm[i]
			var n1 := nrm[i + 1]
			if deck[i] == 1 and deck[i + 1] == 1:
				_deck_seg(st, p0, p1, n0, n1, ys[i], ys[i + 1], deck_col, rail_col)
				if i % 5 == 0:
					_pier(st, p0, ys[i], pier_col)
				continue
			var a := _rv(p0 - n0 * ROAD_HALF, ys[i])
			var b := _rv(p0 + n0 * ROAD_HALF, ys[i])
			var c := _rv(p1 + n1 * ROAD_HALF, ys[i + 1])
			var d := _rv(p1 - n1 * ROAD_HALF, ys[i + 1])
			_quad(st, a, b, c, d, road_col)
	st.generate_normals()
	var rm := StandardMaterial3D.new()
	rm.vertex_color_use_as_albedo = true
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	rm.roughness = 0.95
	var roads := MeshInstance3D.new()
	roads.mesh = st.commit()
	roads.material_override = rm
	add_child(roads)

# вершина ленты: не ниже реальной поверхности меша (поперечный уклон)
func _rv(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, maxf(y, Terrain.surface(p.x, p.y) + 0.1), p.y)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)

func _deck_seg(st: SurfaceTool, p0: Vector2, p1: Vector2, n0: Vector2, n1: Vector2,
		y0: float, y1: float, col: Color, rail_col: Color) -> void:
	var a := Vector3(p0.x - n0.x * DECK_HALF, y0, p0.y - n0.y * DECK_HALF)
	var b := Vector3(p0.x + n0.x * DECK_HALF, y0, p0.y + n0.y * DECK_HALF)
	var c := Vector3(p1.x + n1.x * DECK_HALF, y1, p1.y + n1.y * DECK_HALF)
	var d := Vector3(p1.x - n1.x * DECK_HALF, y1, p1.y - n1.y * DECK_HALF)
	var dn := Vector3(0, -1.0, 0)
	var up := Vector3(0, 1.0, 0)
	_quad(st, a, b, c, d, col)                                   # проезжая часть
	_quad(st, a + dn, d + dn, c + dn, b + dn, col.darkened(0.3)) # низ
	_quad(st, a, d, d + dn, a + dn, col.darkened(0.15))          # борта
	_quad(st, b, c, c + dn, b + dn, col.darkened(0.15))
	_quad(st, a, d, d + up, a + up, rail_col)                    # перила
	_quad(st, b, c, c + up, b + up, rail_col)

func _pier(st: SurfaceTool, p: Vector2, y_deck: float, col: Color) -> void:
	var bottom := Terrain.surface(p.x, p.y) - 0.5
	var top := y_deck - 1.0
	if top - bottom < 1.0:
		return
	var c := Vector3(p.x, (top + bottom) * 0.5, p.y)
	var h := Vector3(1.4, (top - bottom) * 0.5, 1.4)
	var v := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(-h.x, -h.y, h.z),
		c + Vector3(-h.x, h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	_quad(st, v[0], v[1], v[2], v[3], col)
	_quad(st, v[4], v[5], v[6], v[7], col)
	_quad(st, v[0], v[1], v[5], v[4], col)
	_quad(st, v[3], v[2], v[6], v[7], col)
	_quad(st, v[0], v[3], v[7], v[4], col)
	_quad(st, v[1], v[2], v[6], v[5], col)

# Постройки структур войны (депо/заводы/аэродромы, у обеих сторон): раньше на карте
# они были отмечены, а в мире стояли только случайные здания у центра. Вызывает
# main.gd после _apply_world; при смене владельца/разрушении — перестраивает.
var _struct_box_from := 0        # building_boxes с этого индекса — постройки структур

func spawn_structures(structs: Array) -> void:
	if _structs_root != null:
		_structs_root.queue_free()
	_structs_root = Node3D.new()
	add_child(_structs_root)
	while building_boxes.size() > _struct_box_from:
		building_boxes.pop_back()   # старые AABB структур убираем, мосты/город не трогаем
	_struct_box_from = building_boxes.size()
	for st in structs:
		if not st is Dictionary or not bool(st.get("alive", true)):
			continue
		var c: Vector2 = Vector2(float(st["center"][0]), float(st["center"][1]))
		var foe := int(st.get("side", 0)) == 1
		var col := Color("7a6a52") if foe else Color("5a6a58")   # у противника — серее/рыже
		var h := Terrain.surface(c.x, c.y)
		var boxes: Array = []
		match str(st.get("kind", "")):
			"depot":
				# склад: два ангара-склада и ряд топливных бочек
				boxes = [[Vector3(0, 0, 0), Vector3(9, 5, 14)], [Vector3(14, 0, 4), Vector3(7, 4, 9)],
					[Vector3(-11, 0, -6), Vector3(2.2, 3.0, 2.2)], [Vector3(-11, 0, -1), Vector3(2.2, 3.0, 2.2)]]
			"factory":
				# завод: большой цех, пристройка и высокая труба
				boxes = [[Vector3(0, 0, 0), Vector3(16, 9, 24)], [Vector3(22, 0, 6), Vector3(9, 6, 12)],
					[Vector3(-14, 0, 14), Vector3(3, 18, 3)]]
			"airbase":
				# аэродром подскока: ангар и вышка
				boxes = [[Vector3(0, 0, 0), Vector3(12, 6, 16)], [Vector3(16, 0, -10), Vector3(2, 7, 2)]]
			_:
				continue
		for b in boxes:
			var off: Vector3 = b[0]
			var half: Vector3 = b[1] * 0.5
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = half * 2.0
			mi.mesh = bm
			var m := StandardMaterial3D.new()
			m.albedo_color = col
			mi.material_override = m
			mi.position = Vector3(c.x + off.x, h + half.y - 0.5, c.y + off.z)
			_structs_root.add_child(mi)
			# попадания: снаряд бьёт в стену постройки, а не в землю под ней
			building_boxes.append([mi.position, half])
