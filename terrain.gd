extends RefCounted
# Детерминированный рельеф: одинаковый у всех клиентов, состояния не хранит.
# Плоская зона у площадки, холмы, горы по краям, извилистые реки до моря,
# круглые озёра с извилистым берегом и море вокруг всей карты.
# Дороги — граф узлов с перекрёстками (ребро = полилиния); по графу строится
# nav_route (Дейкстра) для марша полков и конвоев, реки пересекаются мостами.

const SIZE := 12000.0          # сторона квадрата карты (центр в 0,0)
const GRID_N := 200            # плотность рендер-сетки рельефа
const SEA_START := 4300.0      # где начинается уход дна под воду
const SEA_END := 5300.0        # дальше — сплошное море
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
const BASE_X := -3300.0
const BASE_Z := 0.0
const BASE := Vector2(BASE_X, BASE_Z)

# Озёра: круглые с извилистым берегом (гармоники по углу), в пустых квадрантах —
# подальше от спавнов полков, дорог и реки.
const LAKES := [
	{"c": Vector2(1800.0, -1900.0), "r": 380.0, "p1": 0.8, "p2": 2.1, "d": -5.0},
	{"c": Vector2(-1800.0, 1900.0), "r": 330.0, "p1": 1.9, "p2": 0.4, "d": -4.5},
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
	var mf := pow(clampf((r - 2200.0) / 1900.0, 0.0, 1.0), 2.0) * (1.0 - _sstep(3300.0, 4100.0, r_sea))
	var ridge := 1.0 - absf(sin(x * 0.0013 + 0.4) + 0.7 * sin(z * 0.0011 - 0.9))
	h += mf * (150.0 * maxf(ridge, 0.0) + 30.0 * sin(x * 0.006 + z * 0.005))
	# реки: широкие извилистые каналы, тянутся от гор до самого моря
	var d1 := absf(x - _river1_x(z))
	var d2 := absf(z - _river2_z(x))
	var m1 := 1.0 - clampf(d1 / RIVER_HALF, 0.0, 1.0)
	var m2 := 1.0 - clampf(d2 / RIVER_HALF, 0.0, 1.0)
	var rf := 1.0 - _sstep(4600.0, 5200.0, r_sea)   # русло растворяется уже в море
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
	return -900.0 + 700.0 * sin(z * 0.0007 + 0.8) + 180.0 * sin(z * 0.0021 + 2.6)

static func _river2_z(x: float) -> float:
	return 1500.0 + 650.0 * sin(x * 0.0008 + 2.0) + 160.0 * sin(x * 0.0019 + 0.5)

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
	Vector2(-3300, 0),      # 0 — база
	Vector2(-1900, 0),      # 1 — запад
	Vector2(0, 0),          # 2 — центр
	Vector2(1900, 0),       # 3 — восток
	Vector2(0, -1900),      # 4 — север
	Vector2(0, 1900),       # 5 — юг
	Vector2(-1400, -1400),  # 6 — СЗ
	Vector2(1400, -1400),   # 7 — СВ
	Vector2(1400, 1400),    # 8 — ЮВ
	Vector2(-1400, 1400),   # 9 — ЮЗ
	Vector2(2650, 200),     # 10 — восток-2
	Vector2(0, 2600),       # 11 — юг-2 (за рекой 2)
	Vector2(-2650, -200),   # 12 — запад-2
]
const ROAD_EDGES := [
	[0, 1], [1, 2], [2, 3], [2, 4], [2, 5],
	[1, 6], [6, 4], [4, 7], [7, 3], [3, 8],
	[8, 5], [5, 9], [9, 1], [3, 10], [5, 11], [1, 12],
]

const ROAD_STEP := 250.0

# Профили дорог (по рёбрам) и мосты
const PROFILE_STEP := 10.0
const ROAD_LIFT := 0.15
const BRIDGE_MARGIN := 80.0
const BRIDGE_HALF := 7.0

static var _roads: Array = []          # [PackedVector2Array, ...] — по ребру на полилинию
static var _profiles: Array = []       # [{pts, y, deck}] на ребро
static var _bridges: Array = []        # [{pts, y, lo, hi}] — пролёты для высоты юнитов

# Полилинии дорог: лёгкая извилистость, к перекрёсткам сходит на нет
static func roads() -> Array:
	if not _roads.is_empty():
		return _roads
	for k in ROAD_EDGES.size():
		var e: Array = ROAD_EDGES[k]
		var pa: Vector2 = ROAD_NODES[e[0]]
		var pb: Vector2 = ROAD_NODES[e[1]]
		var total := pa.distance_to(pb)
		var n := maxi(1, int(ceil(total / ROAD_STEP)))
		var nv := (pb - pa) / total
		var perp := Vector2(-nv.y, nv.x)
		var pts := PackedVector2Array()
		for i in n + 1:
			var s := total * float(i) / float(n)
			var side := 140.0 * sin(s * 0.0013 + k * 2.1) * sin(PI * float(i) / float(n))
			pts.append(pa + nv * s + perp * side)
		_roads.append(pts)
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

# Ходовая высота под юнитом: земля или настил моста — что выше
static func ground_height(x: float, z: float) -> float:
	return maxf(surface(x, z), bridge_y(x, z))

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
