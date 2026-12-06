extends RefCounted
# Детерминированный рельеф: одинаковый у всех клиентов, состояния не хранит.
# Плоская зона у площадки, холмы, горы по краям, извилистые реки до моря,
# круглые озёра с извилистым берегом и море вокруг всей карты.
# Дороги — граф узлов с перекрёстками (ребро = полилиния); по графу строится
# nav_route (Дейкстра) для марша полков и конвоев, реки пересекаются мостами.

const SIZE := 24000.0          # сторона квадрата карты (центр в 0,0)
const GRID_N := 280            # плотность рендер-сетки рельефа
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

# Озёра: круглые с извилистым берегом (гармоники по углу), в пустых квадрантах —
# подальше от спавнов полков, дорог и реки.
const LAKES := [
	{"c": Vector2(3600.0, -3600.0), "r": 760.0, "p1": 0.8, "p2": 2.1, "d": -5.0},
	{"c": Vector2(-3400.0, 3900.0), "r": 640.0, "p1": 1.9, "p2": 0.4, "d": -4.5},
	{"c": Vector2(5800.0, 3600.0), "r": 500.0, "p1": 0.3, "p2": 1.7, "d": -4.0},
]

# Радиус берега озера на угле a: круг + мягкая извилистость
static func _lake_shore(lk: Dictionary, a: float) -> float:
	return float(lk["r"]) * (1.0 + 0.16 * sin(3.0 * a + float(lk["p1"])) + 0.09 * sin(5.0 * a + float(lk["p2"])))

static func height(x: float, z: float) -> float:
	var bx := x - BASE_X
	var bz := z - BASE_Z
	# r — дистанция до площадки/базы (плоская зона и горы), r_sea — от центра карты
	# (море и затухание гор): иначе с запада за базой море не начиналось и карта обрывалась
	var r := sqrt(minf(x * x + z * z, bx * bx + bz * bz))
	var r_sea := sqrt(x * x + z * z)
	# плоская зона у площадки и у базы союзников
	var f := clampf((r - 70.0) / 260.0, 0.0, 1.0)
	var flat := 1.0 - f * f * (3.0 - 2.0 * f)
	# холмы
	var hills := 14.0 * sin(x * 0.0055 + 1.0) * cos(z * 0.0048) \
		+ 9.0 * sin(x * 0.015 + z * 0.012) \
		+ 6.0 * sin(x * 0.031 - z * 0.027 + 0.6)
	var h := maxf(0.0, hills) * (1.0 - flat)
	# горы по краям карты: гаснут перед морем, чтобы не торчали «овалами» из воды
	var mf := pow(clampf((r - 4400.0) / 3800.0, 0.0, 1.0), 2.0) * (1.0 - _sstep(8200.0, 9800.0, r_sea))
	var ridge := 1.0 - absf(sin(x * 0.0013 + 0.4) + 0.7 * sin(z * 0.0011 - 0.9))
	h += mf * (150.0 * maxf(ridge, 0.0) + 30.0 * sin(x * 0.006 + z * 0.005))
	# дороги идут по равнине: возле дороги рельеф сглажен (строится до рек — мосты остаются)
	if not _flat_ready:
		_flat_build()
	if not _flat_hash.is_empty():
		var rdist := _road_dist(x, z)
		if rdist < ROAD_FLAT_FADE:
			var tf := 1.0 - _sstep(ROAD_FLAT_HALF, ROAD_FLAT_FADE, rdist)
			var smooth := 12.0 * sin(x * 0.0004 + 1.7) * cos(z * 0.00035 - 0.5)
			h = lerpf(h, maxf(smooth, 0.0), tf)
	# реки: широкие извилистые каналы, тянутся от гор до самого моря
	var d1 := absf(x - _river1_x(z))
	var d2 := absf(z - _river2_z(x))
	var m1 := 1.0 - clampf(d1 / RIVER_HALF, 0.0, 1.0)
	var m2 := 1.0 - clampf(d2 / RIVER_HALF, 0.0, 1.0)
	var rf := 1.0 - _sstep(9200.0, 10300.0, r_sea)   # русло растворяется уже в море
	m1 = m1 * m1 * (3.0 - 2.0 * m1) * rf
	m2 = m2 * m2 * (3.0 - 2.0 * m2) * rf
	h = lerpf(h, RIVER_DEPTH, maxf(m1, m2))
	# озёра: круглое дно, берег — извилистая окружность
	for lk in LAKES:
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
]
const ROAD_EDGES := [
	[0, 1], [1, 2], [2, 3], [3, 4], [4, 5], [5, 6], [6, 7],
	[0, 8], [8, 9], [9, 2], [9, 10], [10, 11], [11, 12], [12, 13],
	[6, 12], [3, 14], [14, 15], [15, 5], [15, 16], [16, 6], [16, 7],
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
		for i in pp.size():
			var cx := int(floor(pp[i].x / _ROAD_CELL))
			var cz := int(floor(pp[i].y / _ROAD_CELL))
			var key := cx * 100000 + cz
			if not _road_hash.has(key):
				_road_hash[key] = []
			_road_hash[key].append([pp[i].x, pp[i].y, py[i]])

# Минимальная дистанция до дороги (для выравнивания рельефа). Хэш 3x3 ячейки вокруг точки.
static func _road_dist(x: float, z: float) -> float:
	var cx := int(floor(x / _FLAT_CELL))
	var cz := int(floor(z / _FLAT_CELL))
	var best := INF
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var arr: Array = _flat_hash.get((cx + dx) * 100000 + (cz + dz), [])
			for p in arr:
				var d: float = p.distance_to(Vector2(x, z))
				if d < best:
					best = d
	return best

static func _flat_build() -> void:
	_flat_hash.clear()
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
				if not _flat_hash.has(key):
					_flat_hash[key] = []
				_flat_hash[key].append(p)
	_flat_ready = true

# Высота дорожного полотна в точке (или -1e9 если дороги нет). Надмножество bridge_y:
# включает и настил мостов, и обычные дороги. Хэш 3x3 ячейки вокруг точки.
static func road_y(x: float, z: float) -> float:
	if _roads.is_empty():
		roads()
	if _road_hash.is_empty():
		return -1e9
	var cx := int(floor(x / _ROAD_CELL))
	var cz := int(floor(z / _ROAD_CELL))
	var best := -1e9
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var arr: Array = _road_hash.get((cx + dx) * 100000 + (cz + dz), [])
			for p in arr:
				var ddx: float = p[0] - x
				var ddz: float = p[1] - z
				if ddx * ddx + ddz * ddz <= ROAD_HALF * ROAD_HALF and p[2] > best:
					best = p[2]
	return best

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

# Высота настила в точке (или -1e9 вне моста)
static func bridge_y(x: float, z: float) -> float:
	if _roads.is_empty():
		roads()
	var p := Vector2(x, z)
	for br in _bridges:
		var lo: Vector2 = br["lo"]
		var hi: Vector2 = br["hi"]
		if x < lo.x or x > hi.x or z < lo.y or z > hi.y:
			continue
		var bp: PackedVector2Array = br["pts"]
		var by: PackedFloat32Array = br["y"]
		for i in bp.size() - 1:
			var a := bp[i]
			var ab := bp[i + 1] - a
			var t := clampf((p - a).dot(ab) / maxf(0.001, ab.length_squared()), 0.0, 1.0)
			if p.distance_to(a + ab * t) < BRIDGE_HALF:
				return lerpf(by[i], by[i + 1], t)
	return -1e9

# Ходовая высота под юнитом: земля или дорожное полотно (включая мосты) — что выше
static func ground_height(x: float, z: float) -> float:
	return maxf(surface(x, z), road_y(x, z))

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
