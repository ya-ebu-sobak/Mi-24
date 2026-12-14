extends RefCounted
# Детерминированный рельеф: одинаковый у всех клиентов, состояния не хранит.
# Горный рельеф: гребни 600–900 м с отдельными вершинами до ~1200 м, долины/низины
# 0–60 м. Дороги идут по долинам/перевалам (вокруг дорог горы гасятся), реки — в
# долинах до моря, озёра — в котловинах, море вокруг всей карты.
# Дороги — граф узлов с перекрёстками (ребро = полилиния); по графу строится
# nav_route (Дейкстра) для марша полков и конвоев, реки пересекаются мостами.

const SIZE := 24000.0          # сторона квадрата карты (центр в 0,0)
const GRID_N := 420            # плотность рендер-сетки рельефа (ячейка ~57 м)
const SEA_START := 8600.0      # где начинается уход дна под воду
const SEA_END := 10600.0       # дальше — сплошное море
const SEA_DEPTH := -16.0
const WATER_LEVEL := -0.4

const RIVER_HALF := 200.0      # половина ширины реки (русло ~400 м)
const RIVER_DEPTH := -9.0      # дно реки

# Плавный переход (smoothstep) между e0 и e1
static func _sstep(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

# База вертолёта: за позициями союзников, далеко от фронта. Вокруг неё и вокруг
# центра карты рельеф плоский.
const BASE_X := -6600.0
const BASE_Z := -1500.0
const BASE := Vector2(BASE_X, BASE_Z)

# Горный рельеф: масштаб гор и ширины долин/площадок (всё детерминировано, без RNG).
const MOUNT_H := 760.0             # масштаб гор (вершины до ~1200 м за ridge-акцентом)
const ROAD_VALLEY_HALF := 620.0    # половина ширины долины вдоль дорог (перевалы)
const RIVER_VALLEY_HALF := 850.0   # половина ширины долины вдоль рек
const LAKE_VALLEY_HALF := 700.0    # ширина долины вокруг озёр
const PAD_HALF := 480.0            # радиус плоской площадки структуры

# Плоские площадки: база, центр и зеркальные точки депо/заводов. Координаты дублируют
# campaign.gd DEPOT_CENTER/FACTORY_CENTER (локально, без зависимости от кампании).
const FLAT_PADS := [
	Vector2(BASE_X, BASE_Z),
	Vector2(0.0, 0.0),
	Vector2(5800.0, -800.0),   # депо (OPFOR)
	Vector2(-5800.0, 800.0),   # депо (ALLY)
	Vector2(7000.0, -4500.0),  # завод (OPFOR)
	Vector2(-7000.0, 4500.0),  # завод (ALLY)
	Vector2(-1800.0, 300.0),   # авиабаза подскока
	Vector2(-2500.0, 2500.0),  # авиабаза подскока
	Vector2(-1500.0, -2200.0), # авиабаза подскока
]

# Авиабазы подскока (сторона союзников, ближе к фронту, чем база): перезарядка
# и ремонт. Вне рек и озёр, рельеф вокруг выровнен (см. FLAT_PADS).
const AIRBASES := [
	Vector2(-1800.0, 300.0),
	Vector2(-2500.0, 2500.0),
	Vector2(-1500.0, -2200.0),
]

# Стоит ли машина/вертолёт на своей площадке (база или авиабаза подскока).
static func near_pad(x: float, z: float, r: float) -> bool:
	if Vector2(x, z).distance_to(BASE) <= r:
		return true
	for c: Vector2 in AIRBASES:
		if Vector2(x - c.x, z - c.y).length() <= r:
			return true
	return false

# Озёра: круглые с извилистым берегом (гармоники по углу), в пустых квадрантах —
# подальше от спавнов полков, дорог и реки.
const LAKES := [
	{"c": Vector2(3600.0, -3600.0), "r": 760.0, "p1": 0.8, "p2": 2.1, "d": -5.0},
	{"c": Vector2(-3400.0, 3900.0), "r": 640.0, "p1": 1.9, "p2": 0.4, "d": -4.5},
	{"c": Vector2(5800.0, 3600.0), "r": 500.0, "p1": 0.3, "p2": 1.7, "d": -4.0},
]

static var _noise_ready := false
static var _biome_noise: FastNoiseLite
static var _massif_noise: FastNoiseLite
static var _ridge_noise: FastNoiseLite
static var _hill_noise: FastNoiseLite
static var _detail_noise: FastNoiseLite

static func _static_init() -> void:
	_init_noise()
	_flat_build()

static func _init_noise() -> void:
	if _noise_ready:
		return
	# Крупные регионы: отделяют высокие горные массивы от пологих предгорий/плато
	_biome_noise = FastNoiseLite.new()
	_biome_noise.seed = 104729
	_biome_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_biome_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_biome_noise.fractal_octaves = 2
	_biome_noise.frequency = 0.00011
	_biome_noise.domain_warp_enabled = true
	_biome_noise.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	_biome_noise.domain_warp_amplitude = 950.0
	_biome_noise.domain_warp_frequency = 0.00016

	# Широкие горные массивы и возвышенности под хребтами
	_massif_noise = FastNoiseLite.new()
	_massif_noise.seed = 23981
	_massif_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_massif_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_massif_noise.fractal_octaves = 3
	_massif_noise.frequency = 0.00019
	_massif_noise.domain_warp_enabled = true
	_massif_noise.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	_massif_noise.domain_warp_amplitude = 550.0
	_massif_noise.domain_warp_frequency = 0.00022

	# Извилистые разнонаправленные хребты без привязки к осям X/Z
	_ridge_noise = FastNoiseLite.new()
	_ridge_noise.seed = 77351
	_ridge_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge_noise.fractal_octaves = 4
	_ridge_noise.fractal_lacunarity = 2.08
	_ridge_noise.fractal_gain = 0.5
	_ridge_noise.fractal_weighted_strength = 0.35
	_ridge_noise.frequency = 0.00024
	_ridge_noise.domain_warp_enabled = true
	_ridge_noise.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	_ridge_noise.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_PROGRESSIVE
	_ridge_noise.domain_warp_amplitude = 720.0
	_ridge_noise.domain_warp_frequency = 0.00026
	_ridge_noise.domain_warp_fractal_octaves = 2

	# Несимметричные низинные холмы (без регулярной волны)
	_hill_noise = FastNoiseLite.new()
	_hill_noise.seed = 51827
	_hill_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_hill_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_hill_noise.fractal_octaves = 3
	_hill_noise.frequency = 0.00085

	# Мелкие скалистые отроги на высоких склонах
	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = 91307
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_detail_noise.fractal_octaves = 2
	_detail_noise.frequency = 0.0032
	_noise_ready = true

# Радиус берега озера на угле a: круг + мягкая извилистость
static func _lake_shore(lk: Dictionary, a: float) -> float:
	return float(lk["r"]) * (
		1.0
		+ 0.16 * sin(3.0 * a + float(lk["p1"]))
		+ 0.09 * sin(5.0 * a + float(lk["p2"]))
		+ 0.05 * sin(7.0 * a + float(lk["p1"]) * 1.7)
	)

# Многослойный горный шум: регионы (массивы/предгорья) + искривлённые хребты + скалы.
# Чистая детерминированная функция (x, z) — одинаковый рельеф у всех клиентов.
static func _ridge_field(x: float, z: float) -> float:
	if not _noise_ready:
		_init_noise()
	var biome := _sstep(-0.35, 0.45, _biome_noise.get_noise_2d(x, z))
	var massif := clampf(_massif_noise.get_noise_2d(x, z) * 0.55 + 0.48, 0.0, 1.0)
	var ridge := clampf(_ridge_noise.get_noise_2d(x, z) * 0.55 + 0.5, 0.0, 1.0)
	var crags := 0.07 * _detail_noise.get_noise_2d(x, z) * ridge
	var base_mtn := 0.42 * pow(massif, 1.2) + 0.98 * pow(ridge, 1.35)
	var region_scale := lerpf(0.24, 1.12, biome)
	return maxf(0.0, base_mtn * region_scale + crags * region_scale)

# Для всей колонки сетки один раз отбираем площадки и озёра, которые
# могут повлиять на высоту. Включаем полосу долины за берегом.
static func fill_grid_column(hs: PackedFloat32Array, i: int) -> void:
	var step := SIZE / GRID_N
	var x := -SIZE / 2 + i * step
	var pads := []
	var lakes := []
	for c: Vector2 in FLAT_PADS:
		if absf(x - c.x) <= PAD_HALF:
			pads.append(c)
	for lk in LAKES:
		if absf(x - float(lk["c"].x)) <= float(lk["r"]) * 1.6 + LAKE_VALLEY_HALF:
			lakes.append(lk)
	for j in GRID_N + 1:
		hs[i * (GRID_N + 1) + j] = _height(x, -SIZE / 2 + j * step, pads, lakes)

static func height(x: float, z: float) -> float:
	return _height(x, z, FLAT_PADS, LAKES)

static func _height(x: float, z: float, pads: Array, lakes: Array) -> float:
	if not _noise_ready:
		_init_noise()
	var bx := x - BASE_X
	var bz := z - BASE_Z
	# r — дистанция до площадки/базы (плоская зона и подъём гор), r_sea — от центра карты
	# (море и затухание гор): иначе с запада за базой море не начиналось и карта обрывалась
	var r := sqrt(minf(x * x + z * z, bx * bx + bz * bz))
	var r_sea := sqrt(x * x + z * z)
	# За границей берега дно везде одинаковое.
	if r_sea >= SEA_END:
		return SEA_DEPTH
	# плоские зоны: площадка, база, центр, депо и заводы
	var f := clampf((r - 70.0) / 260.0, 0.0, 1.0)
	var flat := 1.0 - f * f * (3.0 - 2.0 * f)
	for c: Vector2 in pads:
		var dx := x - c.x
		var dz := z - c.y
		var pd := sqrt(dx * dx + dz * dz)
		var pf := clampf((pd - 90.0) / (PAD_HALF - 90.0), 0.0, 1.0)
		pf = pf * pf * (3.0 - 2.0 * pf)
		flat = maxf(flat, 1.0 - pf)
	# низкие разнонаправленные холмы (низины 0..~55 м), гаснут в плоских зонах
	var hn := _hill_noise.get_noise_2d(x, z)
	var hills := 55.0 * clampf(hn * 0.55 + 0.5, 0.0, 1.0)
	var h := hills * (1.0 - flat)
	# долинный фактор: гасит горы вдоль дорог, рек и озёр (после гор — перевалы/долины)
	if not _flat_ready:
		_flat_build()
	var rdist := _road_dist(x, z)
	var valley := 1.0
	if rdist < ROAD_VALLEY_HALF:
		valley = minf(valley, _sstep(0.0, ROAD_VALLEY_HALF, rdist))
	var d1 := absf(x - _river1_x(z))
	var d2 := absf(z - _river2_z(x))
	valley = minf(minf(valley, _sstep(0.0, RIVER_VALLEY_HALF, d1)), _sstep(0.0, RIVER_VALLEY_HALF, d2))
	for lk in lakes:
		var dx := x - float(lk["c"].x)
		var dz := z - float(lk["c"].y)
		var dl := sqrt(dx * dx + dz * dz)
		if dl < float(lk["r"]) * 1.6 + LAKE_VALLEY_HALF:
			var ang := atan2(dz, dx)
			var shore := _lake_shore(lk, ang)
			valley = minf(valley, _sstep(shore, shore + LAKE_VALLEY_HALF, dl))
	# горы: разнонаправленные хребты и массивы, огибающая — плоские зоны, долины и море
	var grow := pow(clampf((r - 2400.0) / 3000.0, 0.0, 1.0), 1.5)
	var sea := 1.0 - _sstep(SEA_START, SEA_END, r_sea)
	var mtn_mask := (1.0 - flat) * grow * sea * valley
	if mtn_mask > 0.0001:
		h += MOUNT_H * _ridge_field(x, z) * mtn_mask
	# дорожное полотно: узкое сглаживание под дорогой (поверх долины, мосты остаются)
	if rdist < ROAD_FLAT_FADE:
		var tf := 1.0 - _sstep(ROAD_FLAT_HALF, ROAD_FLAT_FADE, rdist)
		var smooth := 22.0 * clampf(_massif_noise.get_noise_2d(x, z) * 0.5 + 0.35, 0.0, 1.0)
		h = lerpf(h, smooth, tf)
	# реки: широкие извилистые каналы, тянутся от гор до самого моря
	var m1 := 1.0 - clampf(d1 / RIVER_HALF, 0.0, 1.0)
	var m2 := 1.0 - clampf(d2 / RIVER_HALF, 0.0, 1.0)
	var rf := 1.0 - _sstep(9200.0, 10300.0, r_sea)   # русло растворяется уже в море
	m1 = m1 * m1 * (3.0 - 2.0 * m1) * rf
	m2 = m2 * m2 * (3.0 - 2.0 * m2) * rf
	h = lerpf(h, RIVER_DEPTH, maxf(m1, m2))
	# озёра: круглое дно, берег — извилистая окружность
	for lk in lakes:
		var dx := x - float(lk["c"].x)
		var dz := z - float(lk["c"].y)
		var dl := sqrt(dx * dx + dz * dz)
		if dl < float(lk["r"]) * 1.6:
			var ang := atan2(dz, dx)
			var shore := _lake_shore(lk, ang)
			var m := 1.0 - clampf(dl / shore, 0.0, 1.0)
			m = m * m * (3.0 - 2.0 * m)
			h = lerpf(h, float(lk["d"]), m)
	# море по окружности от центра карты — со всех сторон, включая запад за базой
	h = lerpf(h, SEA_DEPTH, _sstep(SEA_START, SEA_END, r_sea))
	return h

static func _river1_x(z: float) -> float:
	return -2200.0 + 1600.0 * sin(z * 0.00035 + 0.8) + 350.0 * sin(z * 0.001 + 2.6)

static func _river2_z(x: float) -> float:
	return 4200.0 + 1800.0 * sin(x * 0.0004 + 2.0) + 400.0 * sin(x * 0.001 + 0.5)

# Точная высота поверхности рендер-меша (билинейная интерполяция по ячейке сетки):
# юниты и камера стоят на видимой земле, а не на аналитическом рельефе.
static var _hgrid := PackedFloat32Array()

static func set_grid(hs: PackedFloat32Array) -> void:
	_hgrid = hs

static func surface(x: float, z: float) -> float:
	var step := SIZE / GRID_N
	var fx := clampf((x + SIZE / 2.0) / step, 0.0, GRID_N - 0.0001)
	var fz := clampf((z + SIZE / 2.0) / step, 0.0, GRID_N - 0.0001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var ha: float
	var hb: float
	var hc: float
	var hd: float
	if _hgrid.size() == (GRID_N + 1) * (GRID_N + 1):
		var n1 := GRID_N + 1
		ha = _hgrid[i * n1 + j]
		hb = _hgrid[(i + 1) * n1 + j]
		hc = _hgrid[i * n1 + j + 1]
		hd = _hgrid[(i + 1) * n1 + j + 1]
	else:
		ha = height(-SIZE / 2.0 + i * step, -SIZE / 2.0 + j * step)
		hb = height(-SIZE / 2.0 + (i + 1) * step, -SIZE / 2.0 + j * step)
		hc = height(-SIZE / 2.0 + i * step, -SIZE / 2.0 + (j + 1) * step)
		hd = height(-SIZE / 2.0 + (i + 1) * step, -SIZE / 2.0 + (j + 1) * step)
	# меш: треугольники (a,b,c) и (b,d,c)
	if tx + tz <= 1.0:
		return ha + (hb - ha) * tx + (hc - ha) * tz
	return hd + (hc - hd) * (1.0 - tx) + (hb - hd) * (1.0 - tz)

# Берега озёр — для отрисовки на карте (кэш в static var)
static var _lake_shores: Array = []
static func lake_shores() -> Array:
	if _lake_shores.is_empty():
		for lk in LAKES:
			var pts := PackedVector2Array()
			for k in 49:
				var a := TAU * float(k) / 48.0
				var rr := _lake_shore(lk, a)
				pts.append(Vector2(lk["c"]) + Vector2(cos(a), sin(a)) * rr)
			_lake_shores.append(pts)
	return _lake_shores

# ---------------------------------------------------------------- дороги

# Граф дорог: узлы — перекрёстки и база; рёбра — полилинии. Перекрёстки — общие
# узлы графа, мосты ставятся там, где ребро пересекает реку.
const ROAD_NODES := [
	Vector2(-6600, -1500),  # 0 — база
	Vector2(-5000, -1000),  # 1
	Vector2(-3400, -600),   # 2
	Vector2(-1800, -200),   # 3
	Vector2(200, 100),      # 4 — центр
	Vector2(2000, -200),    # 5
	Vector2(3800, 300),     # 6
	Vector2(5400, 700),     # 7 — восток
	Vector2(-6200, 1400),   # 8
	Vector2(-4200, 1800),   # 9
	Vector2(-1800, 2600),   # 10
	Vector2(600, 2400),     # 11
	Vector2(3000, 2200),    # 12
	Vector2(4800, 3200),    # 13
	Vector2(-1400, -3200),  # 14 — север
	Vector2(1400, -2800),   # 15
	Vector2(4200, -1800),   # 16
	Vector2(7200, -1000),   # 17 — тупик на восток: дорога к заводу OPFOR
	Vector2(-7200, 700),    # 18 — тупик на запад: дорога к заводу ALLY
	# Этап 11 плана (§14): расширение дорожного графа — новые узлы ДОБАВЛЯЮТСЯ
	# в конец (индексы существующих не меняются: сейвы хранят владение узлами
	# и столицы по индексам). Северная и южная ветки, дальние тупики.
	Vector2(-3400, -2400),  # 19 — северо-запад
	Vector2(-400, -2000),   # 20 — север центра
	Vector2(2400, -1600),   # 21 — северо-восток
	Vector2(-2600, 3600),   # 22 — юго-запад
	Vector2(-200, 3800),    # 23 — юг центра
	Vector2(2400, 3400),    # 24 — юго-восток
	Vector2(7800, -600),    # 25 — дальневосточный тупик (до моря)
	Vector2(-8200, 1200),   # 26 — дальнезападный тупик (до моря)
]
const ROAD_EDGES := [
	[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6], [6, 7],
	[0, 8], [8, 9], [9, 2], [9, 10], [10, 11], [11, 12], [12, 13],
	[6, 12], [3, 14], [14, 15], [15, 5], [15, 16], [16, 6], [16, 7],
	[7, 17], [8, 18],
	# новые ребра этапа 11: северная и южная дуги, развязки, дальние тупики
	[2, 19], [19, 20], [20, 21], [19, 14], [20, 15], [21, 16],
	[10, 22], [22, 23], [23, 24], [23, 11], [24, 12], [24, 13],
	[7, 25], [25, 17], [9, 26], [26, 18],
]

const ROAD_STEP := 250.0

# Профили дорог (по рёбрам) и мосты
const PROFILE_STEP := 10.0
const ROAD_LIFT := 0.15
const BRIDGE_MARGIN := 80.0
const BRIDGE_HALF := 7.0
const ROAD_HALF := 7.0

# Равнина вдоль дорог: рельеф сглаживается к нулю возле дороги (реки прорезаются позже — там мосты)
const ROAD_FLAT_HALF := 26.0
const ROAD_FLAT_FADE := 170.0
const _FLAT_CELL := 256.0
const _FLAT_STEP := 60.0

static var _roads: Array = []          # [PackedVector2Array, ...] — по ребру на полилинию
static var _profiles: Array = []       # [{pts, y, deck}] на ребро
static var _bridges: Array = []        # [{pts, y, lo, hi}] — пролёты для высоты юнитов
static var _road_hash: Dictionary = {} # пространственный хэш точек профиля (ячейка 128 м)
static var _flat_hash: Dictionary = {} # хэш точек дорог для выравнивания рельефа (ячейка 256 м)
static var _flat_ready := false
const _SPAN_CELL := 64.0
static var _road_spans := {}
const _ROAD_CELL := 128.0

# Полилиния ребра дороги — чистая геометрия (одна и та же для отрисовки и выравнивания рельефа)
static func _edge_poly(k: int, pa: Vector2, pb: Vector2) -> PackedVector2Array:
	var total := pa.distance_to(pb)
	var n := maxi(1, int(ceil(total / ROAD_STEP)))
	var nv := (pb - pa) / total
	var perp := Vector2(-nv.y, nv.x)
	var pts := PackedVector2Array()
	for i in n + 1:
		var s := total * float(i) / float(n)
		var side := 140.0 * sin(s * 0.0013 + k * 2.1) * sin(PI * float(i) / float(n))
		pts.append(pa + nv * s + perp * side)
	return pts

# Полилинии дорог: лёгкая извилистость, к перекрёсткам сходит на нет
static func roads() -> Array:
	if not _roads.is_empty():
		return _roads
	for k in ROAD_EDGES.size():
		var e: Array = ROAD_EDGES[k]
		_roads.append(_edge_poly(k, ROAD_NODES[e[0]], ROAD_NODES[e[1]]))
	_build_profiles()
	return _roads

static func profiles() -> Array:
	if _roads.is_empty():
		roads()
	return _profiles

# Профили дорог и мостов:
# 1) пересэмплируем каждое ребро с шагом PROFILE_STEP;
# 2) высота дороги — реальный меш + ROAD_LIFT;
# 3) мокрые участки (h < WATER_LEVEL) становятся мостом: настил линейно между
#    берегами с въездом BRIDGE_MARGIN с каждой стороны;
# 4) лёгкое сглаживание профиля (концы фиксированы — стыки на перекрёстках совпадают);
# 5) страховка: настил не ниже земли (0.3 на мосту, 0.08 на обычной дороге).
static func _build_profiles() -> void:
	_profiles.clear()
	_bridges.clear()
	_road_hash.clear()
	_road_spans.clear()
	var mg := int(ceil(BRIDGE_MARGIN / PROFILE_STEP))
	for src in _roads:
		var pts := PackedVector2Array()
		for i in src.size() - 1:
			var a: Vector2 = src[i]
			var b: Vector2 = src[i + 1]
			var n := maxi(1, int(ceil(a.distance_to(b) / PROFILE_STEP)))
			for s in n:
				pts.append(a.lerp(b, float(s) / n))
		pts.append(src[src.size() - 1])
		var m := pts.size()
		var gy := PackedFloat32Array()
		var wet := PackedByteArray()
		var y := PackedFloat32Array()
		var deck := PackedByteArray()
		gy.resize(m)
		wet.resize(m)
		y.resize(m)
		deck.resize(m)
		for i in m:
			var h := surface(pts[i].x, pts[i].y)
			gy[i] = h
			wet[i] = 1 if h < WATER_LEVEL + 0.8 else 0
			y[i] = h + ROAD_LIFT
		var runs: Array = []
		var q := 0
		while q < m:
			if wet[q] == 0:
				q += 1
				continue
			var e := q
			while true:
				while e + 1 < m and wet[e + 1] == 1:
					e += 1
				var nxt := -1
				for k in range(e + 2, mini(m, e + 2 * mg + 2)):
					if wet[k] == 1:
						nxt = k
						break
				if nxt < 0:
					break
				e = nxt
			var s0 := maxi(0, q - mg)
			var s1 := mini(m - 1, e + mg)
			var y0 := gy[s0] + ROAD_LIFT
			var y1 := gy[s1] + ROAD_LIFT
			var span := maxf(1.0, float(s1 - s0))
			for k in range(s0, s1 + 1):
				y[k] = lerpf(y0, y1, float(k - s0) / span)
				deck[k] = 1
			runs.append([s0, s1])
			q = e + 1
		# сглаживание профиля (концы фиксированы — стыки рёбер в перекрёстках совпадают)
		for _p in 2:
			var ny := y.duplicate()
			for k in range(1, m - 1):
				ny[k] = y[k - 1] * 0.25 + y[k] * 0.5 + y[k + 1] * 0.25
			y = ny
		for k in m:
			y[k] = maxf(y[k], gy[k] + (0.3 if deck[k] == 1 else 0.08))
		for r in runs:
			var bp := PackedVector2Array()
			var by := PackedFloat32Array()
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for k in range(int(r[0]), int(r[1]) + 1):
				bp.append(pts[k])
				by.append(y[k])
				lo = Vector2(minf(lo.x, pts[k].x), minf(lo.y, pts[k].y))
				hi = Vector2(maxf(hi.x, pts[k].x), maxf(hi.y, pts[k].y))
			_bridges.append({"pts": bp, "y": by, "lo": lo - Vector2(BRIDGE_HALF + 3.0, BRIDGE_HALF + 3.0),
				"hi": hi + Vector2(BRIDGE_HALF + 3.0, BRIDGE_HALF + 3.0)})
		_profiles.append({"pts": pts, "y": y, "deck": deck})
	for pr in _profiles:
		var pp: PackedVector2Array = pr["pts"]
		var py: PackedFloat32Array = pr["y"]
		var flags: PackedByteArray = pr["deck"]
		for i in pp.size():
			var cx := int(floor(pp[i].x / _ROAD_CELL))
			var cz := int(floor(pp[i].y / _ROAD_CELL))
			var key := cx * 100000 + cz
			if not _road_hash.has(key):
				_road_hash[key] = []
			_road_hash[key].append([pp[i].x, pp[i].y, py[i]])
			if i + 1 < pp.size():
				_index_span(pp, py, i, flags[i] == 1 and flags[i + 1] == 1)

# Минимальная дистанция до дороги (для долины вдоль дорог и выравнивания полотна).
# Радиус поиска покрывает ROAD_VALLEY_HALF, иначе долина обрывалась бы на границе ячеек.
static func _road_dist(x: float, z: float) -> float:
	var cx := int(floor(x / _FLAT_CELL))
	var cz := int(floor(z / _FLAT_CELL))
	var key := cx * 100000 + cz
	if not _flat_hash.has(key):
		return INF
	var point := Vector2(x, z)
	var best := INF
	for group: Array in _flat_hash[key]:
		for p: Vector2 in group:
			best = minf(best, p.distance_to(point))
	return best

static func _flat_build() -> void:
	_flat_hash.clear()
	var groups := {}
	for k in ROAD_EDGES.size():
		var e: Array = ROAD_EDGES[k]
		var pts := _edge_poly(k, ROAD_NODES[e[0]], ROAD_NODES[e[1]])
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var n := maxi(1, int(ceil(a.distance_to(b) / _FLAT_STEP)))
			for j in n:
				var p := a.lerp(b, float(j) / n)
				var key := int(floor(p.x / _FLAT_CELL)) * 100000 + int(floor(p.y / _FLAT_CELL))
				if not groups.has(key):
					groups[key] = []
				groups[key].append(p)
	# Один раз собираем ссылки на непустые соседние ячейки. В каждой точке
	# сетки остаётся проверить только их. Между соседними ячейками
	# зазора нет, через одну — уже целая ячейка.
	var radius := maxf(ROAD_VALLEY_HALF, ROAD_FLAT_FADE)
	var rings := int(ceil(radius / _FLAT_CELL))
	for source: int in groups:
		for dx in range(-rings, rings + 1):
			for dz in range(-rings, rings + 1):
				var gap_x := maxi(0, absi(dx) - 1) * _FLAT_CELL
				var gap_z := maxi(0, absi(dz) - 1) * _FLAT_CELL
				if gap_x * gap_x + gap_z * gap_z > radius * radius:
					continue
				var key := source + dx * 100000 + dz
				if not _flat_hash.has(key):
					_flat_hash[key] = []
				_flat_hash[key].append(groups[source])
	_flat_ready = true

# Высоты интерполируем по отрезкам, а точки в _road_hash сохраняем
# для размещения объектов. Ширину отрезка учитываем при построении индекса.
static func _index_span(pts: PackedVector2Array, ys: PackedFloat32Array, i: int, deck: bool) -> void:
	var a := pts[i]
	var b := pts[i + 1]
	var step := b - a
	var scale := 1.0 / maxf(step.length_squared(), 0.000001)
	# В ячейку кладём три вектора на отрезок. Первый хранит начало и две высоты,
	# второй — шаг, обратный квадрат длины и признак настила, третий — оси срезов.
	var edge := Vector4(a.x, a.y, ys[i], ys[i + 1])
	var axis := Vector4(step.x, step.y, scale, float(deck))
	# На повороте соседние участки разделяет общий поперечный срез,
	# как при построении ленты. Проекции на оси срезов считаем в долях шага.
	var u := b - pts[maxi(i - 1, 0)]
	var v := pts[mini(i + 2, pts.size() - 1)] - a
	u = u / u.dot(step) if u.dot(step) > 0.000001 else step * scale
	v = v / v.dot(step) if v.dot(step) > 0.000001 else step * scale
	var cuts := Vector4(u.x, u.y, v.x, v.y)
	var radius := Vector2.ONE * maxf(ROAD_HALF, BRIDGE_HALF)
	var lo := Vector2i(((a.min(b) - radius) / _SPAN_CELL).floor())
	var hi := Vector2i(((a.max(b) + radius) / _SPAN_CELL).floor())
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var cell: Array = _road_spans.get_or_add(Vector2i(cx, cz), [])
			cell.append(edge)
			cell.append(axis)
			cell.append(cuts)

# У торца берём ближайшую точку только вне ленты, иначе на склоне
# высокая точка перекроет соседний участок. На пересечении видна верхняя дорога.
static func _span_y(x: float, z: float, bridge: bool) -> float:
	if _roads.is_empty():
		roads()
	var key := Vector2i(floori(x / _SPAN_CELL), floori(z / _SPAN_CELL))
	if not _road_spans.has(key):
		return -1e9
	var spans: Array = _road_spans[key]
	var r2 := BRIDGE_HALF * BRIDGE_HALF if bridge else ROAD_HALF * ROAD_HALF
	var best := -1e9
	var cap := -1e9
	var nearest := INF
	for i in range(0, spans.size(), 3):
		var axis: Vector4 = spans[i + 1]
		if bridge and axis.w == 0.0:
			continue
		var edge: Vector4 = spans[i]
		var delta := Vector2(x - edge.x, z - edge.y)
		var step := Vector2(axis.x, axis.y)
		var foot := clampf(delta.dot(step) * axis.z, 0.0, 1.0)
		var d2 := (delta - step * foot).length_squared()
		if d2 > r2 or (bridge and d2 == r2):
			continue
		var cuts: Vector4 = spans[i + 2]
		var u := delta.dot(Vector2(cuts.x, cuts.y))
		var v := (step - delta).dot(Vector2(cuts.z, cuts.w))
		if u >= 0.0 and v >= 0.0 and u + v > 0.000001:
			best = maxf(best, lerpf(edge.z, edge.w, u / (u + v)))
		else:
			var d := delta.length_squared() if u < v else (step - delta).length_squared()
			var y := edge.z if u < v else edge.w
			if d < nearest or (d == nearest and y > cap):
				nearest = d
				cap = y
	return cap if best == -1e9 else best

# Высота полотна, включая мосты. Вне дороги возвращаем -1e9.
static func road_y(x: float, z: float) -> float:
	return _span_y(x, z, false)

# Проверка: находится ли точка на дороге или её обочине (для спавна деревьев/объектов)
static func is_road(x: float, z: float, half_width := 22.0) -> bool:
	if _roads.is_empty():
		roads()
	if _road_hash.is_empty():
		return false
	var cx := int(floor(x / _ROAD_CELL))
	var cz := int(floor(z / _ROAD_CELL))
	var rings := maxi(1, int(ceil(half_width / _ROAD_CELL)))
	var r2 := half_width * half_width
	for dx in range(-rings, rings + 1):
		for dz in range(-rings, rings + 1):
			var arr: Array = _road_hash.get((cx + dx) * 100000 + (cz + dz), [])
			for p in arr:
				var ddx: float = p[0] - x
				var ddz: float = p[1] - z
				if ddx * ddx + ddz * ddz <= r2:
					return true
	return false

# Вода в точке (юнитам нельзя — только мосты и дороги)
static func is_water(x: float, z: float) -> bool:
	return surface(x, z) < WATER_LEVEL + 0.05 and road_y(x, z) == -1e9

# Ближайшая точка дороги (расширяющимся кольцом по хэшу). Vector2.ZERO — не нашли в max_r.
static func nearest_road_point(x: float, z: float, max_r := 900.0) -> Vector2:
	if _roads.is_empty():
		roads()
	if _road_hash.is_empty():
		return Vector2.ZERO
	var cx := int(floor(x / _ROAD_CELL))
	var cz := int(floor(z / _ROAD_CELL))
	var p := Vector2(x, z)
	var best := Vector2.ZERO
	var best_d := max_r * max_r
	var max_ring := int(ceil(max_r / _ROAD_CELL))
	for ring in max_ring + 1:
		for dx in range(-ring, ring + 1):
			for dz in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var arr: Array = _road_hash.get((cx + dx) * 100000 + (cz + dz), [])
				for q in arr:
					var d: float = p.distance_squared_to(Vector2(q[0], q[1]))
					if d < best_d:
						best_d = d
						best = Vector2(q[0], q[1])
		if best != Vector2.ZERO:
			break
	return best

# Направление дороги в ближайшей точке (для колонн, стоящих вдоль полотна).
# Перебор всех рёбер — точек в сумме ~1200, вызов редкий (спавн полка/постройки).
# Vector2.ZERO — дороги нет в радиусе.
static func road_dir(x: float, z: float, max_r := 4000.0) -> Vector2:
	if _roads.is_empty():
		roads()
	var p := Vector2(x, z)
	var best := max_r * max_r
	var dir := Vector2.ZERO
	for pl in _roads:
		for i in pl.size() - 1:
			var a: Vector2 = pl[i]
			var ab: Vector2 = pl[i + 1] - a
			var t := clampf((p - a).dot(ab) / maxf(0.001, ab.length_squared()), 0.0, 1.0)
			var dd := p.distance_squared_to(a + ab * t)
			if dd < best:
				best = dd
				dir = ab.normalized()
	return dir

# Высота настила в точке (или -1e9 вне моста)
static func bridge_y(x: float, z: float) -> float:
	return _span_y(x, z, true)

# Ходовая высота под юнитом: земля или дорожное полотно (включая мосты) — что выше
static func ground_height(x: float, z: float) -> float:
	return maxf(surface(x, z), road_y(x, z))

# Мосты как препятствия для снарядов: настил — цепочка AABB (чанки ~50 м)
# [центр Vector3, полуразмеры Vector3] в том же формате, что building_boxes world.gd.
# Высота: настил + перила (примерно 1 м над ним), низ уходит под воду к опорам.
static func bridge_boxes() -> Array:
	var out: Array = []
	for br in _bridges:
		var pts: PackedVector2Array = br["pts"]
		var ys: PackedFloat32Array = br["y"]
		var chunk := 5   # точек профиля на чанк (шаг 10 м → чанк ~50 м)
		var i := 0
		while i < pts.size():
			var j := mini(i + chunk, pts.size() - 1)
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			var ymax := -INF
			for k in range(i, j + 1):
				lo = Vector2(minf(lo.x, pts[k].x), minf(lo.y, pts[k].y))
				hi = Vector2(maxf(hi.x, pts[k].x), maxf(hi.y, pts[k].y))
				ymax = maxf(ymax, ys[k])
			var half := Vector3((hi.x - lo.x) * 0.5 + BRIDGE_HALF, 1.4, (hi.y - lo.y) * 0.5 + BRIDGE_HALF)
			var c := Vector3((lo.x + hi.x) * 0.5, ymax - 0.4, (lo.y + hi.y) * 0.5)
			out.append([c, half])
			i = maxi(j, i + 1)   # чанки внахлёст на одну точку; на хвосте шаг >= 1 — без зависания
	return out

# Полилиния одного ребра (для маршрутов)
static func _edge_pts(u: int, v: int) -> PackedVector2Array:
	for k in ROAD_EDGES.size():
		var e: Array = ROAD_EDGES[k]
		if (e[0] == u and e[1] == v) or (e[0] == v and e[1] == u):
			return roads()[k]
	return PackedVector2Array()

# Ближайший узел графа (детерминированно: минимум дистанции, при равенстве — меньший индекс)
static func _nearest_node(p: Vector2) -> int:
	var best := INF
	var bi := 0
	for i in ROAD_NODES.size():
		var d: float = p.distance_to(ROAD_NODES[i])
		if d < best:
			best = d
			bi = i
	return bi

# Маршрут по дорожному графу (Дейкстра). Чистая функция (from, to) — одинаковая
# у хоста и клиентов, поэтому марш полков остаётся детерминизмом clock.
# Возвращает {"pts": PackedVector2Array, "cum": PackedFloat32Array, "len": float}.
static func nav_route(from: Vector2, to: Vector2) -> Dictionary:
	var s := _nearest_node(from)
	var g := _nearest_node(to)
	var n := ROAD_NODES.size()
	var dist: Array = []
	var prev: Array = []
	var vis: Array = []
	for i in n:
		dist.append(INF)
		prev.append(-1)
		vis.append(false)
	dist[s] = 0.0
	for _k in n:
		var u := -1
		var bu := INF
		for i in n:
			if not vis[i] and dist[i] < bu:
				bu = dist[i]
				u = i
		if u < 0:
			break
		vis[u] = true
		if u == g:
			break
		for e in ROAD_EDGES:
			var v := -1
			if e[0] == u:
				v = e[1]
			elif e[1] == u:
				v = e[0]
			if v < 0 or vis[v]:
				continue
			var pl := _edge_pts(u, v)
			var w := 0.0
			for i in pl.size() - 1:
				w += pl[i].distance_to(pl[i + 1])
			if dist[u] + w < dist[v]:
				dist[v] = dist[u] + w
				prev[v] = u
	# цепочка узлов от s до g
	var chain: Array = []
	var cur := g
	while cur >= 0:
		chain.push_front(cur)
		cur = prev[cur]
	# маршрут: from → рёбра цепочки → to
	var pts := PackedVector2Array()
	pts.append(from)
	for i in chain.size() - 1:
		var pl := _edge_pts(chain[i], chain[i + 1])
		for j in pl.size():
			# в узлах-перекрёстках точки рёбер совпадают — дубль не пишем
			if pts[pts.size() - 1].distance_to(pl[j]) > 0.5:
				pts.append(pl[j])
	pts.append(to)
	var cum := PackedFloat32Array()
	cum.append(0.0)
	var ln := 0.0
	for i in pts.size() - 1:
		ln += pts[i].distance_to(pts[i + 1])
		cum.append(ln)
	return {"pts": pts, "cum": cum, "len": ln}

# Точка на маршруте по пройденной дистанции s (движение по дуге-длине).
# Бинарный поиск сегмента: дёшево вызывать каждый тик для всех юнитов.
static func path_point(route: Dictionary, s: float) -> Vector2:
	var pts: PackedVector2Array = route["pts"]
	var cum: PackedFloat32Array = route["cum"]
	if pts.is_empty():
		return Vector2.ZERO
	if s <= 0.0:
		return pts[0]
	if s >= float(route["len"]):
		return pts[pts.size() - 1]
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if cum[mid] < s:
			lo = mid
		else:
			hi = mid
	var t := (s - cum[lo]) / maxf(0.001, cum[lo + 1] - cum[lo])
	return pts[lo].lerp(pts[lo + 1], t)
