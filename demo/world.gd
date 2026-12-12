extends Node3D
# Декорации: небо, солнце, рельеф, вода, дороги, площадка, деревья, здания.
# Только построение сцены, никакой логики; детерминировано по seed,
# чтобы в мультиплеере у всех клиентов мир был одинаковый.

const Terrain = preload("res://terrain.gd")

const ROAD_HALF := 5.0
const DECK_HALF := 6.5
# Чанковый рельеф (этап 11 плана §14): карта делится на CHUNKS×CHUNKS чанков,
# вокруг игрока держатся готовые чанки (STREAM_RADIUS по/manhattan), дальние
# выгружаются. Построение одного чанка может занять несколько кадров.
const CHUNKS := 12
const STREAM_RADIUS := 2

var rng := RandomNumberGenerator.new()
var terrain := Terrain.new()
# AABB построек (центр + половинные размеры) — отдаётся weapons.gd для попаданий
var building_boxes: Array = []
var _world_seed := 0
var _chunks := {}                # Vector2i → MeshInstance3D (чанки рельефа)
var _chunk_queue: Array = []     # недостающие чанки, ближайшие первыми
var _stream_cell := Vector2i(-1, -1)  # последняя ячейка стриминга
var _tm: StandardMaterial3D      # общий материал чанков рельефа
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
	_chunk_queue = want

# Проверяем бюджет между рядами, а не только между целыми чанками.
const CHUNK_BUDGET_US := 5500
const CHUNK_COMMIT_US := 4000
var _pending := Vector2i(-1, -1)
var _row := 0
var _surface: SurfaceTool
var _paint := RandomNumberGenerator.new()

func _process(_d: float) -> void:
	var deadline := Time.get_ticks_usec() + CHUNK_BUDGET_US
	while not _chunk_queue.is_empty() and Time.get_ticks_usec() < deadline:
		var key: Vector2i = _chunk_queue.front()
		if not _chunks.has(key) and not _build_chunk(key.x, key.y, deadline):
			return
		_chunk_queue.pop_front()

func _build_chunk(cx: int, cz: int, deadline: int) -> bool:
	var cells := Terrain.GRID_N / CHUNKS      # ячеек чанка (GRID_N кратен CHUNKS)
	var step := Terrain.SIZE / float(Terrain.GRID_N)
	var x0 := -Terrain.SIZE / 2.0 + cx * cells * step
	var z0 := -Terrain.SIZE / 2.0 + cz * cells * step
	# детерминированная покраска: seed от координат чанка, не от порядка стриминга
	if _surface == null or _pending != Vector2i(cx, cz):
		_pending = Vector2i(cx, cz)
		_row = 0
		_paint.seed = _world_seed * 7919 + cx * 131 + cz * 613
		_surface = SurfaceTool.new()
		_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st := _surface
	# высоты берём из кэша сетки (build() уже посчитал Terrain.height для всех
	# узлов): 4 дорогих вызова высоты на ячейку заменяются чтением массива
	var n1 := Terrain.GRID_N + 1
	var hs := _hs
	for i in range(_row, cells+1):
		var x=cx*cells+i
		for j in cells+1:
			var z=cz*cells+j
			var h=hs[x*n1+z]
			var dx=hs[mini(x+1,n1-1)*n1+z]-hs[maxi(x-1,0)*n1+z]
			var dz=hs[x*n1+mini(z+1,n1-1)]-hs[x*n1+maxi(0,z-1)]
			var normal=Vector3(-dx,2*step,-dz).normalized()
			var rock=maxf(smoothstep(.04,.21,1-normal.y),smoothstep(780,1280,h))
			var green=Color("315637").lerp(Color("172e20"),smoothstep(20,350,h))
			var col=Color("978667").lerp(green,smoothstep(-1,6,h)).lerp(Color("807d70"),rock)
			st.set_color(col)
			st.set_normal(normal)
			st.add_vertex(Vector3(x0+i*step,h,z0+j*step))
			if i>0 and j>0:
				var k=i*(cells+1)+j
				for v in [k-cells-2,k-1,k-cells-1,k-1,k,k-cells-1]:st.add_index(v)
		_row=i+1
		if Time.get_ticks_usec()>=deadline:return false
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _tm
	add_child(mi)
	_chunks[Vector2i(cx, cz)] = mi
	_surface = null
	return true

func tcol(h: float) -> Color:
	var c: Color
	if h < Terrain.WATER_LEVEL + 0.3:
		c = Color("61753f").darkened(0.55)   # дно под водой
	elif h < 1.8:
		c = Color("8a7a58")                  # песок у воды
	elif h < 30.0:
		c = Color("61753f")                  # зелень (низины)
	elif h < 150.0:
		c = Color("5f6b3a")                  # кустарник (предгорья)
	elif h < 320.0:
		c = Color("6e6a5e")                  # скалы
	elif h < 1250.0:
		c = Color("7b7466")                  # камень
	else:
		c = Color("a39b8b")                  # снег
	var k := _paint.randf_range(0.93, 1.07)
	return Color(c.r * k, c.g * k, c.b * k)

func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var h := (a.y + b.y + c.y) / 3.0
	var col := tcol(h)
	if h > 1.8:
		var slope := 1.0 - absf((b-a).cross(c-a).normalized().y)
		var green := Color("315637").lerp(Color("172e20"),smoothstep(20,350,h))
		var rock := maxf(smoothstep(0.055,0.20,slope),smoothstep(750,1280,h))
		col = green.lerp(Color("807d70"),rock) * _paint.randf_range(0.9,1.06)
	# SurfaceTool сохраняет цвет для следующих вершин до новой установки.
	st.set_color(col)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

# Достаточно ли пологое место (чтобы деревья и здания не висели на крутых склонах)
func _flat_spot(x: float, z: float, d := 40.0, maxd := 16.0) -> bool:
	var h0 := Terrain.height(x, z)
	return absf(Terrain.height(x + d, z) - h0) < maxd \
		and absf(Terrain.height(x - d, z) - h0) < maxd \
		and absf(Terrain.height(x, z + d) - h0) < maxd \
		and absf(Terrain.height(x, z - d) - h0) < maxd

func build(world_seed: int) -> void:
	_surface = null
	_world_seed = world_seed
	rng.seed = world_seed
	var env := Environment.new()
	var sky := Sky.new()
	var daylight := ProceduralSkyMaterial.new()
	daylight.sky_top_color = Color("074b99")
	daylight.sky_horizon_color = Color("c6d3d7")
	daylight.ground_horizon_color = daylight.sky_horizon_color
	daylight.ground_bottom_color = Color("807e68")
	daylight.sky_curve = 0.24
	# Облака на встроенной панораме неба, без дополнительных мешей.
	if not OS.get_cmdline_user_args().has("--no-clouds"):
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
	# рельеф
	var n := Terrain.GRID_N
	var size := Terrain.SIZE
	var hs := PackedFloat32Array()
	hs.resize((n + 1) * (n + 1))
	var raw=FileAccess.get_file_as_bytes("res://N43E016.hgt")
	assert(raw.size()==3601*3601*2)
	var land=0
	var peak=0
	for i in n+1:
		var x=roundi(3600*(.50+float(i*1.0/n-.5)*48000/80700))
		for j in n+1:
			var z=roundi(3600*(.56+float(j*1.0/n-.5)*48000/111120))
			var index=2*(z*3601+x)
			var h=int(raw[index])*256+int(raw[index+1])
			if h>=32768:h-=65536
			if h>0:land+=1
			peak=maxi(peak,h)
			hs[i*(n+1)+j]=h if h>1 else -7
	var stride=n+1
	for pass_id in 2:
		var src=hs.duplicate()
		for i in range(1,n):
			for j in range(1,n):
				var k=i*stride+j
				if src[k]>16:continue
				var h=0.0
				for r in [-stride,0,stride]:
					h+=(minf(src[k+r-1],12)+2*minf(src[k+r],12)+minf(src[k+r+1],12))*(2 if r==0 else 1)
				hs[k]=lerpf(src[k],h/16,1.0-smoothstep(5,16,src[k]))
	print("LAND ",land," PEAK ", peak)
	# Сетка высот — источник истины для Terrain.surface() (юниты, дороги, мосты)
	Terrain.set_grid(hs)
	# кэш для чанков: Terrain.height дорог, чанки читают готовые высоты отсюда
	_hs = hs
	# рельеф больше не единый меш: чанки строятся вокруг игрока (_build_chunk)
	_tm = StandardMaterial3D.new()
	_tm.vertex_color_use_as_albedo = true
	_tm.roughness = 1.0
	_tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_stream_cell = Vector2i(-1, -1)
	stream(Vector2(Terrain.BASE_X, Terrain.BASE_Z))
	_build_water()

func _build_water() -> void:
	var wm := PlaneMesh.new()
	wm.size = Vector2(Terrain.SIZE * 2.4, Terrain.SIZE * 2.4)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.1, 0.25, 0.35, 0.82)
	mat.roughness = 0.15
	# Мелкая рябь меняет только освещение. Уровень воды и берега прежние.
	if not OS.get_cmdline_user_args().has("--simple-water"):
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
