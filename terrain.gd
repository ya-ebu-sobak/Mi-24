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
static func surface(x: float, z: float) -> float:
	var step := SIZE / GRID_N
	var fx := clampf((x + SIZE / 2.0) / step, 0.0, GRID_N - 0.0001)
	var fz := clampf((z + SIZE / 2.0) / step, 0.0, GRID_N - 0.0001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := height(-SIZE / 2.0 + i * step, -SIZE / 2.0 + j * step)
	var h10 := height(-SIZE / 2.0 + (i + 1) * step, -SIZE / 2.0 + j * step)
	var h01 := height(-SIZE / 2.0 + i * step, -SIZE / 2.0 + (j + 1) * step)
	var h11 := height(-SIZE / 2.0 + (i + 1) * step, -SIZE / 2.0 + (j + 1) * step)
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

# Высота «для ходьбы»: рельеф, а в коридоре моста — настил моста
# (юниты переезжают реки по мостам, а не вброд).
static func ground_height(x: float, z: float) -> float:
	var h := height(x, z)
	return maxf(h, bridge_y(x, z))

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

static var _roads: Array = []          # [PackedVector2Array, ...] — по ребру на полилинию
static var _bridges: Array = []        # [{a, b, y, p}] — пролёты мостов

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
	_build_bridges_data()
	return _roads

static func _dist_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(0.001, ab.length_squared()), 0.0, 1.0)
	return p.distance_to(a + ab * t)

# Мосты: ребро дороги пересекает реку — смена знака «расстояния до оси реки».
# Настил выше самого высокого берега рядом с переправой.
static func _build_bridges_data() -> void:
	_bridges.clear()
	for pts in _roads:
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var f1 := a.x - _river1_x(a.y)
			var f2 := b.x - _river1_x(b.y)
			var g1 := a.y - _river2_z(a.x)
			var g2 := b.y - _river2_z(b.x)
			var cross := false
			var t := 0.5
			if f1 * f2 < 0.0:
				t = f1 / (f1 - f2)
				cross = true
			elif g1 * g2 < 0.0:
				t = g1 / (g1 - g2)
				cross = true
			if not cross:
				continue
			var nv := (b - a).normalized()
			var pm := a.lerp(b, t)
			# настил: максимальный берег в обе стороны вдоль дороги
			var bank := 2.0
			for s in [130.0, 220.0, 300.0]:
				bank = maxf(bank, height(pm.x - nv.x * s, pm.y - nv.y * s))
				bank = maxf(bank, height(pm.x + nv.x * s, pm.y + nv.y * s))
			var half := 260.0
			_bridges.append({"a": pm - nv * half, "b": pm + nv * half, "y": bank + 1.2, "p": pm})

# Высота настила моста в точке (или -1e9, если вне пролёта)
static func bridge_y(x: float, z: float) -> float:
	if _bridges.is_empty():
		roads()
	for br in _bridges:
		if _dist_seg(Vector2(x, z), br["a"], br["b"]) < 9.0:
			return float(br["y"])
	return -1e9

# Данные мостов для world.gd (меши настилов и перил)
static func bridges() -> Array:
	if _bridges.is_empty():
		roads()
	return _bridges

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

# Точка на маршруте по пройденной дистанции s (движение по дуге-длине)
static func path_point(route: Dictionary, s: float) -> Vector2:
	var pts: PackedVector2Array = route["pts"]
	var cum: PackedFloat32Array = route["cum"]
	if pts.is_empty():
		return Vector2.ZERO
	if s <= 0.0:
		return pts[0]
	if s >= float(route["len"]):
		return pts[pts.size() - 1]
	var i := 0
	while i < cum.size() - 1 and cum[i + 1] < s:
		i += 1
	var t := (s - cum[i]) / maxf(0.001, cum[i + 1] - cum[i])
	return pts[i].lerp(pts[i + 1], t)
