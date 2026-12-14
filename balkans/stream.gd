extends Node3D

# Локальное окно над географической сеткой. Координаты Vector2 всегда
# означают долготу и широту в градусах. X направлен на восток, −Z на север.
const Ring = preload("res://balkans/ring.gd")
const METRES := 111195.0 / Ring.TICKS
const OUTER_STEP := 64
var include_water := true
var use_palette := true
var terrain_material: Material
var water_material: Material
var _source: Object
var _block := 12
var _first_step := 1
var _origin := Vector2i.ZERO
var _east := 0.0
var _levels: Array[MeshInstance3D] = []
var _terrain: Node3D
var _layouts := {}
var _shown: Array[Ring] = []
var _next: Array[Ring] = []
var _version := 0
var _shown_version := -1
var _job := 0

func setup(source: Object, low_quality := false) -> bool:
	if _terrain != null or source == null or not source.has_method("sample"):
		return false
	_source = source
	if low_quality:
		_block = 8
		_first_step = 2
	# У исходной сетки может быть всего 120 отсчётов на градус. Вблизи
	# оставляем 4 интервала на отсчёт (2 на слабом ПК) для плавного берега.
	if source.has_method("intervals_per_degree"):
		var density: float = source.intervals_per_degree() * (2 if low_quality else 4)
		var limit := 8 if low_quality else 4
		while _first_step < limit and 2.0 * _first_step * density <= Ring.TICKS:
			_first_step *= 2
	_terrain = Node3D.new()
	add_child(_terrain)
	if not terrain_material:
		var land := StandardMaterial3D.new()
		land.vertex_color_use_as_albedo = true
		land.vertex_color_is_srgb = true
		land.cull_mode = BaseMaterial3D.CULL_DISABLED
		land.roughness = 1.0
		terrain_material = land
	var spacing := _first_step
	while spacing <= OUTER_STEP:
		var surface := MeshInstance3D.new()
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		surface.material_override = terrain_material
		_terrain.add_child(surface)
		_levels.append(surface)
		spacing *= 2
	if not include_water:
		return true
	if not water_material:
		var sea := StandardMaterial3D.new()
		sea.albedo_color = Color("266477")
		sea.roughness = 0.25
		water_material = sea
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 2.5 * radius_m()
	water.mesh = plane
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = water_material
	add_child(water)
	return true

# Гарантированная дистанция до края в широтах 34–49° с запасом под
# движение во время сборки. Дальнюю плоскость камеры ставим не дальше.
func radius_m() -> float:
	return 42000.0 if _block == 12 else 27500.0

func local_position(lonlat: Vector2, altitude_m: float) -> Vector3:
	return Vector3((lonlat.x * Ring.TICKS - _origin.x) * _east, altitude_m,
		(-lonlat.y * Ring.TICKS - _origin.y) * METRES)

func height_at(lonlat: Vector2) -> float:
	return maxf(0.0, _source.sample(lonlat.x, lonlat.y)) if _source else 0.0

# Каждый центр лежит на нечётной границе своего блока. Поэтому окно
# всегда кратно сетке следующего уровня, с отступом в один или два блока.
func _snap(point: Vector2, width: int) -> Vector2i:
	return Vector2i((point / (2 * width)).floor()) * (2 * width) + Vector2i.ONE * width

func _covers(levels: Array[Ring], point: Vector2) -> bool:
	if levels.is_empty():
		return false
	var d := (point - Vector2(levels[-1].center)).abs()
	return maxf(d.x, d.y) <= _block * OUTER_STEP * 1.5

func move_to(lonlat: Vector2) -> void:
	if not _source or not lonlat.is_finite() or absf(lonlat.y) >= 90.0 or absf(lonlat.x) > 180.0:
		return
	var point := Vector2(lonlat.x, -lonlat.y) * Ring.TICKS
	var east := METRES * cos(deg_to_rad(lonlat.y))
	if _east != east:
		_east = east
		_terrain.scale = Vector3(_east / Ring.UNIT, 1.0, METRES / Ring.UNIT)
	var width := _block * _first_step
	var d := (point - Vector2(_origin)).abs()
	# Небольшой запас у края предотвращает пересборку на каждом развороте.
	if maxf(d.x, d.y) < 1.125 * width and _covers(_shown, point):
		if _next.is_empty() or _covers(_next, point):
			return
	_origin = _snap(point, width)
	if not _covers(_next, point) or ready_for_view():
		_next.clear()
	if _covers(_shown, point):
		_place()
		return
	# После дальнего скачка сразу показываем редкую сетку 12×12.
	# При обычном пролёте предыдущая поверхность видна до готовности новой.
	var outer := _snap(point, _block * OUTER_STEP)
	var coarse := Ring.new(outer, _block * OUTER_STEP / 2, 2, 0, null, use_palette)
	if coarse.advance(_source, _layouts, 0x7fffffffffffffff):
		_install([coarse], -1)

func _place() -> void:
	for i in _shown.size():
		var shift := _shown[i].center - _origin
		_levels[i].position = Vector3(shift.x * Ring.UNIT, 0, shift.y * Ring.UNIT)

func _install(rings: Array[Ring], version: int) -> void:
	_shown = rings
	_shown_version = version
	for i in _levels.size():
		_levels[i].mesh = _shown[i].mesh if i < _shown.size() else null
	_place()

# После замены источником части высот собираем согласованную версию
# всех уровней. Уже показанные участки остаются видимыми.
func refresh() -> void:
	_version += 1
	_next.clear()

func ready_for_view() -> bool:
	return _shown_version == _version and not _shown.is_empty() and _shown[0].center == _origin

func _plan() -> void:
	_job = 0
	var spacing := _first_step
	for i in _levels.size():
		var at := _snap(_origin, _block * spacing)
		var hole := 0
		if i > 0:
			var offset := _next[i - 1].center - at
			hole = 1 + int(offset.x > 0) + 2 * int(offset.y > 0)
		var old: Ring
		if _shown_version == _version:
			old = _shown[i]
		if old and old.center == at and old.hole == hole:
			_next.append(old)
		else:
			_next.append(Ring.new(at, spacing, _block, hole, old, use_palette))
		spacing *= 2

func progress() -> float:
	if ready_for_view():
		return 1.0
	return 0.0 if _next.is_empty() else float(_job) / _next.size()

func step(budget_us := 1500) -> bool:
	if _shown.is_empty() or budget_us <= 0 or ready_for_view():
		return ready_for_view()
	# Оставляем время для последнего ряда или передачи одного меша.
	var deadline := Time.get_ticks_usec() + budget_us - mini(180, budget_us / 4)
	if _next.is_empty():
		_plan()
	while _job < _next.size():
		var ring := _next[_job]
		if not ring.mesh and not ring.advance(_source, _layouts, deadline):
			return false
		_job += 1
		if _job < _next.size() and Time.get_ticks_usec() >= deadline:
			return false
	_install(_next, _version)
	_next = []
	return ready_for_view()

# Высота видимой грани. Шейдер прижимает морские вершины к нулю,
# а сетка упрощается, пока новое окно ещё собирается.
func surface_height(lonlat: Vector2) -> float:
	var east := lonlat.x * Ring.TICKS
	var south := -lonlat.y * Ring.TICKS
	for ring in _shown:
		var h := ring.surface_height(east - ring.center.x, south - ring.center.y)
		if h >= 0.0:
			return h
	return height_at(lonlat)
