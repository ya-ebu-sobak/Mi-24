extends Node3D

const Scenery = preload("res://scenery.gd")
const Daylight = preload("res://assets/scenery/daylight.gd")
const Houses = preload("res://assets/scenery/houses.gd")
# Декорации: небо, солнце, рельеф, вода, дороги, площадка, деревья, здания.
# Только построение сцены, никакой логики; детерминировано по seed,
# чтобы в мультиплеере у всех клиентов мир был одинаковый.

const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")
const TerrainMesh = preload("res://terrain_mesh.gd")
const TerrainBatch = preload("res://terrain_batch.gd")
const TerrainCache = preload("res://terrain_cache.gd")
const RoadMesh = preload("res://road_mesh.gd")
const RoadCache = preload("res://road_cache.gd")

# Чанковый рельеф (этап 11 плана §14): карта делится на CHUNKS×CHUNKS чанков,
# вокруг игрока держатся готовые чанки (STREAM_RADIUS по/manhattan), дальние
# выгружаются. Построение одного чанка может занять несколько кадров.
const CHUNKS := TerrainMesh.CHUNKS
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
	if _batch and (want.is_empty() or not _batch.keys.has(want.front())):
		_batch.cancel()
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
var _pending := Vector2i(-1, -1)
var _row := 0
var _builder := TerrainMesh.new()
var _tiles := {}
var _batch: TerrainBatch

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _batch:
		_batch.cancel()

func _process(_d: float) -> void:
	var deadline := Time.get_ticks_usec() + CHUNK_BUDGET_US
	while not _chunk_queue.is_empty() and Time.get_ticks_usec() < deadline:
		var key: Vector2i = _chunk_queue.front()
		if not _chunks.has(key):
			var mesh: ArrayMesh
			if _tiles.has(key):
				if _batch and _batch.ready():
					if _batch.meshes.has(key):
						mesh = _batch.meshes[key]
						_batch.meshes.erase(key)
						if not mesh:
							_tiles.erase(key)
					else:
						_batch = null
				if not _batch and not TerrainBatch.busy:
					_batch = TerrainBatch.new(_chunk_queue, _tiles)
					return
			# Если к следующему кадру чтение ещё не закончено, строим
			# участок по строкам. Готовый меш может заменить неполный.
			if not _build_chunk(key.x, key.y, deadline, mesh):
				return
		_chunk_queue.pop_front()
		if _chunk_queue.is_empty():
			if _batch:
				_batch.cancel()
			streaming_changed.emit()

func _build_chunk(cx: int, cz: int, deadline: int, mesh: ArrayMesh = null) -> bool:
	var key := Vector2i(cx, cz)
	if _pending != key:
		_pending = key
		_row = 0
	if not mesh:
		_row = _builder.fill(_hs, key, _row, deadline)
		if _row <= TerrainMesh.CELLS or Time.get_ticks_usec() + CHUNK_COMMIT_US > deadline:
			return false
		mesh = _builder.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _tm
	add_child(mi)
	_chunks[key] = mi
	_pending = Vector2i(-1, -1)
	return true

# Достаточно ли пологое место (чтобы деревья и здания не висели на крутых склонах)
func _flat_spot(x: float, z: float, h0: float, d := 40.0, maxd := 16.0) -> bool:
	return absf(Terrain.height(x + d, z) - h0) < maxd \
		and absf(Terrain.height(x - d, z) - h0) < maxd \
		and absf(Terrain.height(x, z + d) - h0) < maxd \
		and absf(Terrain.height(x, z - d) - h0) < maxd

# У профиля между отсчётами не больше PROFILE_STEP. Проверяем с запасом
# на половину этого шага, чтобы кромка не прошла под домом между отсчётами.
# Смещаем только мешающий объект, не меняя случайную последовательность мира.
func _beside_road(point: Vector2, radius: float, inner: float) -> Vector2:
	var margin := Vector2(Terrain.ROAD_HALF + radius + 0.45, Terrain.PROFILE_STEP * 0.5).length()
	if not Terrain.is_road(point.x, point.y, margin):
		return point
	var start := point.angle()
	for ring in range(1, 17):
		var step := ring * margin * 0.5
		for i in 12:
			var q := point + Vector2.from_angle(start + i * TAU / 12.0) * step
			if q.length_squared() < inner * inner or Terrain.is_road(q.x, q.y, margin):
				continue
			var h := Terrain.height(q.x, q.y)
			if h >= 1.0 and h <= 80.0 and _flat_spot(q.x, q.y, h):
				return q
	return point

# Основание ставим на треугольник видимой сетки.
static func _tree_transform(p: Vector2, s: float, height: float) -> Transform3D:
	var y := Terrain.surface(p.x, p.y) + height * s * 0.5
	return Transform3D(Basis().scaled(Vector3.ONE * s), Vector3(p.x, y, p.y))

# На каждом треугольнике высота линейна. Экстремум под прямоугольником
# лежит в углу, в узле сетки или там, где ребро сетки пересекает стену.
static func _foundation_range(p: Vector2, half: Vector2) -> Array[float]:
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
	var high := -INF
	for x: float in xs:
		for z: float in zs:
			var h := Terrain.surface(x, z)
			low = minf(low, h)
			high = maxf(high, h)
	# Диагонали сетки идут по прямым x + z = k * step.
	for k in range(ceili((a.x + a.y) / step), ceili((b.x + b.y) / step)):
		var total := k * step
		for x: float in [maxf(a.x, total - b.y), minf(b.x, total - a.y)]:
			var h := Terrain.surface(x, total - x)
			low = minf(low, h)
			high = maxf(high, h)
	return [low - 0.08, high]

# Сетка включает только те постройки, которые видны в текущем состоянии.
func _update_shade(points: PackedVector4Array) -> void:
	var mask := ImageTexture.create_from_image(Scenery.contact_map(points))
	(_tm as ShaderMaterial).set_shader_parameter("contacts", mask)

func _foundations(parent: Node3D, placements: Array[Transform3D], detail: Houses, grain: Texture2D = null) -> void:
	if placements.is_empty():
		return
	var bases := MultiMesh.new()
	bases.transform_format = MultiMesh.TRANSFORM_3D
	bases.mesh = BoxMesh.new()
	var stand := MultiMeshInstance3D.new()
	stand.name = "Foundations"
	if detail:
		detail.prepare_bases(bases)
		stand.material_override = detail.material
	else:
		bases.instance_count = placements.size()
		if grain:
			var panel := ShaderMaterial.new()
			panel.shader = preload("res://assets/scenery/terrace.gdshader")
			panel.set_shader_parameter("grain", grain)
			stand.material_override = panel
		else:
			var concrete := StandardMaterial3D.new()
			concrete.albedo_color = Color("655f56")
			concrete.roughness = 1.0
			stand.material_override = concrete
	for i in placements.size():
		bases.set_instance_transform(i, placements[i])
	stand.multimesh = bases
	parent.add_child(stand)

func build(world_seed: int) -> void:
	_pending = Vector2i(-1, -1)
	rng.seed = world_seed
	var grain := Daylight.grain()
	var sunlight := Daylight.install(self, grain)
	var hs := Heights.read()
	# Сетка высот — источник истины для Terrain.surface() (юниты, дороги, мосты)
	Terrain.set_grid(hs)
	# кэш для чанков: Terrain.height дорог, чанки читают готовые высоты отсюда
	_hs = hs
	_tiles = TerrainCache.read(hs)
	# рельеф больше не единый меш: чанки строятся вокруг игрока (_build_chunk)
	_tm = Scenery.land_material()
	_stream_cell = Vector2i(-1, -1)
	stream(Vector2(Terrain.BASE_X, Terrain.BASE_Z))
	_build_water(sunlight, grain)
	_build_roads()
	if _tm is ShaderMaterial:
		add_child(preload("res://assets/scenery/bridges.gd").new().build(_tm.get_shader_parameter("grain")))
	# мосты — физические препятствия: снаряд попадает в настил, а не в воду под ним
	building_boxes.append_array(Terrain.bridge_boxes())
	add_child(preload("res://assets/scenery/pads.gd").build(grain))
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
	var ground := _tm as ShaderMaterial
	_contacts.clear()
	tmm.instance_count = 1100
	for i in 1100:
		var p := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(90.0, 4800.0)
		var h := Terrain.height(p.x, p.y)
		while p.length() < 90.0 or h < 1.0 or h > 80.0 or not _flat_spot(p.x, p.y, h):
			p = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(90.0, 4800.0)
			h = Terrain.height(p.x, p.y)
		var s := rng.randf_range(0.7, 1.7)
		p = _beside_road(p, cone.bottom_radius * s, 90.0)
		tmm.set_instance_transform(i, _tree_transform(p, s, cone.height))
		if ground:
			_contacts.append(Vector4(p.x, p.y, s, 0.0))
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = tmm
	if simple:
		var trm := StandardMaterial3D.new()
		trm.albedo_color = Color("2f4a2a")
		tmi.material_override = trm
	add_child(tmi)
	# здания
	var bmm := MultiMesh.new()
	bmm.transform_format = MultiMesh.TRANSFORM_3D
	bmm.use_colors = true
	var plain := OS.get_cmdline_user_args().has("--simple-buildings")
	var detail := ground != null and not plain
	bmm.mesh = Houses.model() if detail else BoxMesh.new()
	bmm.use_custom_data = detail
	bmm.instance_count = 70
	var houses := Houses.new(bmm.instance_count) if detail else null
	var foundations: Array[Transform3D] = []
	for i in 70:
		var p := Vector2(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000))
		var h := Terrain.height(p.x, p.y)
		while p.length() < 120.0 or h < 1.0 or h > 80.0 or not _flat_spot(p.x, p.y, h):
			p = Vector2(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000))
			h = Terrain.height(p.x, p.y)
		var sc := Vector3(rng.randf_range(8, 26), rng.randf_range(5, 16), rng.randf_range(8, 26))
		var nearby := _beside_road(p, Vector2(sc.x, sc.z).length() * 0.5, 120.0)
		if nearby != p:
			p = nearby
			h = Terrain.height(p.x, p.y)
		var bpos := Vector3(p.x, h + sc.y * 0.5 - 1.0, p.y)
		bmm.set_instance_transform(i, Transform3D(Basis().scaled(sc), bpos))
		if ground:
			_contacts.append(Vector4(p.x, p.y, sc.x * 0.5, sc.z * 0.5))
		var bounds := _foundation_range(p, Vector2(sc.x, sc.z) * 0.5)
		var bottom := bounds[0]
		var floor_y := bpos.y - sc.y * 0.5
		if floor_y > bottom:
			var base_scale := Vector3(sc.x, floor_y - bottom, sc.z)
			var center := Vector3(p.x, (bottom + floor_y) * 0.5, p.y)
			foundations.append(Transform3D(Basis().scaled(base_scale), center))
		var paint := Color.from_hsv(rng.randf_range(0.08, 0.14), 0.12, rng.randf_range(0.5, 0.75))
		bmm.set_instance_color(i, paint)
		if houses:
			houses.place(bmm, i, bpos, sc, paint, floor_y > bottom, bounds[1])
		# AABB для попаданий: пуля/ракета бьёт в стену здания, а не в землю под ним
		building_boxes.append([bpos, sc * 0.5])
	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = bmm
	if houses:
		bmi.material_override = houses.coat()
	else:
		var bm := StandardMaterial3D.new()
		bm.vertex_color_use_as_albedo = true
		if not plain:
			bm.albedo_texture = ImageTexture.create_from_image(Scenery.building_atlas())
			bm.texture_repeat = false
		bmi.material_override = bm
	add_child(bmi)
	preload("res://assets/scenery/groves.gd").new().plant(self, _hs, building_boxes, ground, simple)
	if ground:
		_update_shade(_contacts)
	_foundations(self, foundations, houses)
	_struct_box_from = building_boxes.size()

func _build_water(sunlight: Vector3, grain: ImageTexture) -> void:
	var wm := PlaneMesh.new()
	wm.size = Vector2(Terrain.SIZE * 2.4, Terrain.SIZE * 2.4)
	wm.material = preload("res://water.gd").material(_hs, sunlight, grain if Scenery.enabled("water") else null)
	var water := MeshInstance3D.new()
	water.mesh = wm
	water.position = Vector3(0, Terrain.WATER_LEVEL, 0)
	add_child(water)

# Дороги и мосты: единый меш из профилей Terrain.profiles() (шаг 10 м,
# высота = реальный меш + 15 см, мокрые участки — настил моста).
var road_surface: Mesh

func _build_roads() -> void:
	# Профили нужны миру и при чтении готового меша.
	Terrain.profiles()
	var detailed := _tm is ShaderMaterial
	var roads := MeshInstance3D.new()
	var ready := RoadCache.read(detailed)
	roads.mesh = ready if ready else RoadMesh.generate(detailed)
	road_surface = roads.mesh
	if detailed:
		var asphalt := ShaderMaterial.new()
		asphalt.shader = load("res://road.gdshader")
		asphalt.set_shader_parameter("grain", _tm.get_shader_parameter("grain"))
		roads.material_override = asphalt
	else:
		var rm := StandardMaterial3D.new()
		rm.vertex_color_use_as_albedo = true
		rm.cull_mode = BaseMaterial3D.CULL_DISABLED
		rm.roughness = 0.95
		roads.material_override = rm
	add_child(roads)

# Постройки структур войны (депо/заводы/аэродромы, у обеих сторон): раньше на карте
# они были отмечены, а в мире стояли только случайные здания у центра. Вызывает
# main.gd после _apply_world; при смене владельца/разрушении — перестраивает.
var _contacts := PackedVector4Array()
var _struct_box_from := 0        # building_boxes с этого индекса — постройки структур

func spawn_structures(structs: Array) -> void:
	if _structs_root != null:
		_structs_root.queue_free()
	_structs_root = Node3D.new()
	add_child(_structs_root)
	while building_boxes.size() > _struct_box_from:
		building_boxes.pop_back()   # старые AABB структур убираем, мосты/город не трогаем
	_struct_box_from = building_boxes.size()
	var ground := _tm as ShaderMaterial
	var detailed := ground != null and not OS.get_cmdline_user_args().has("--simple-buildings")
	var grain: Texture2D = ground.get_shader_parameter("grain") if detailed else null
	var forecourts: Array[Vector2] = []
	var facades := {}
	var foundations: Array[Transform3D] = []
	var contacts := _contacts.duplicate()
	for st in structs:
		if not st is Dictionary or not bool(st.get("alive", true)):
			continue
		var c: Vector2 = Vector2(float(st["center"][0]), float(st["center"][1]))
		var foe := int(st.get("side", 0)) == 1
		var col := Color("7a6a52") if foe else Color("5a6a58")   # у противника — серее/рыже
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
				if detailed:
					forecourts.append(c)
				# Центр остаётся свободным для посадки. Ангар и вышка в стороне от дороги.
				boxes = [[Vector3(-28, 0, 26), Vector3(12, 6, 16)], [Vector3(-12, 0, 16), Vector3(2, 7, 2)]]
			_:
				continue
		for b in boxes:
			var off: Vector3 = b[0]
			var half: Vector3 = b[1] * 0.5
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = half * 2.0
			mi.mesh = bm
			if detailed:
				if not facades.has(col):
					var facade := ShaderMaterial.new()
					facade.shader = preload("res://assets/scenery/workshop.gdshader")
					facade.set_shader_parameter("grain", grain)
					facade.set_shader_parameter("paint", Vector3(col.r, col.g, col.b))
					facades[col] = facade
				mi.material_override = facades[col]
			else:
				var m := StandardMaterial3D.new()
				m.albedo_color = col
				mi.material_override = m
			var site := c + Vector2(off.x, off.z)
			var span := _foundation_range(site, Vector2(half.x, half.z))
			var floor_y := span[1] - 0.18
			if floor_y > span[0]:
				var size := Vector3(half.x * 2.0, floor_y - span[0], half.z * 2.0)
				var center := Vector3(site.x, (span[0] + floor_y) * 0.5, site.y)
				foundations.append(Transform3D(Basis().scaled(size), center))
			if ground:
				contacts.append(Vector4(site.x, site.y, half.x, half.z))
			mi.position = Vector3(site.x, floor_y + half.y, site.y)
			_structs_root.add_child(mi)
			# попадания: снаряд бьёт в стену постройки, а не в землю под ней
			building_boxes.append([mi.position, half])
	_foundations(_structs_root, foundations, null, grain)
	if not forecourts.is_empty():
		_structs_root.add_child(preload("res://assets/scenery/forecourt.gd").build(forecourts, grain))
	if ground:
		_update_shade(contacts)
