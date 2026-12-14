extends RefCounted

# Одна и та же геометрия для сборки и для запуска без готовых дорог.
# До вызова generate устанавливаем сетку высот в Terrain.
const Terrain = preload("res://terrain.gd")
const ROAD_HALF := 5.0
const DECK_HALF := 6.5

static func generate(detailed: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var joins := {}
	var edges := {}
	var shared := _shared_roads() if detailed else {}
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
		var a := _rv(pts[0] - nrm[0] * ROAD_HALF, ys[0])
		var b := _rv(pts[0] + nrm[0] * ROAD_HALF, ys[0])
		for i in n - 1:
			var p0 := pts[i]
			var p1 := pts[i + 1]
			var n0 := nrm[i]
			var n1 := nrm[i + 1]
			if deck[i] == 1 and deck[i + 1] == 1:
				_deck_seg(st, p0, p1, n0, n1, ys[i], ys[i + 1], deck_col, rail_col, detailed)
				if i % 5 == 0:
					_pier(st, p0, ys[i], pier_col)
				continue
			if deck[i] == 1:
				a = _rv(p0 - n0 * ROAD_HALF, ys[i])
				b = _rv(p0 + n0 * ROAD_HALF, ys[i])
			var c := _rv(p1 + n1 * ROAD_HALF, ys[i + 1])
			var d := _rv(p1 - n1 * ROAD_HALF, ys[i + 1])
			if detailed:
				if i == 0:
					joins.get_or_add(p0, []).append([n0.angle(), a, b])
				if i == n - 2:
					joins.get_or_add(p1, []).append([(-n1).angle(), c, d])
				# К перекрёстку разметка и обочины плавно сходят на нет.
				var u0: Vector3 = shared.get(p0, Vector3(1, 0, 1))
				var u1: Vector3 = shared.get(p1, Vector3(1, 0, 1))
				_asphalt(st, a, b, c, d, Vector4(0, u0.x, u0.y, u0.z), Vector4(1, u1.x, u1.y, u1.z), edges)
			else:
				_quad(st, a, b, c, d, road_col)
			a = d
			b = c
	if detailed:
		_road_joins(st, joins)
	st.generate_normals()
	if detailed:
		_round_roads(st, joins, edges)
	return st.commit()

# У почти параллельных лент одна разметка на всю ширину развилки.
# В словаре храним силу рисунка и поперечные координаты обеих кромок.
const PAINT_LIMIT := ROAD_HALF * 2.5

static func _shared_roads() -> Dictionary:
	var shared := {}
	var bounds: Array[Rect2] = []
	var roads := Terrain.roads()
	var profiles := Terrain.profiles()
	for id in roads.size():
		var box := Rect2(roads[id][0], Vector2.ZERO)
		for p: Vector2 in roads[id]:
			box = box.expand(p)
		box = box.grow(PAINT_LIMIT)
		var pts: PackedVector2Array = profiles[id].pts
		for j in bounds.size():
			if not box.intersects(bounds[j]):
				continue
			_align_paint(pts, roads[j], shared)
			_align_paint(profiles[j].pts, roads[id], shared)
		bounds.append(box)
		if pts.size() >= 2:
			for k in [0, 1, -1, -2]:
				shared[pts[k]] = Vector3(0, 0, 1)
	return shared

static func _align_paint(pts: PackedVector2Array, other: PackedVector2Array, shared: Dictionary) -> void:
	if other.size() < 2:
		return
	var i := 1
	while i < pts.size() - 3:
		i += 1
		var p := pts[i]
		var nearest := -1
		var best := INF
		var offset := Vector2.ZERO
		for k in range(1, other.size()):
			var diff := Geometry2D.get_closest_point_to_segment(p, other[k - 1], other[k]) - p
			if diff.length_squared() < best:
				nearest = k
				offset = diff
				best = diff.length_squared()
		if best > PAINT_LIMIT * PAINT_LIMIT:
			# Каждый следующий узел профиля приближает нас не более чем
			# на PROFILE_STEP. Далёкую часть ленты пропускаем сразу.
			i += int((sqrt(best) - PAINT_LIMIT) / Terrain.PROFILE_STEP)
			continue
		var along := (pts[i + 1] - pts[i - 1]).normalized()
		var across := (other[nearest] - other[nearest - 1]).normalized()
		if absf(along.dot(across)) < 0.97:
			shared[p] = Vector3(0, 0, 1)
			continue
		# При разделении дорог общая разметка гаснет, затем появляется своя.
		var extra := along.cross(offset) / (2.0 * ROAD_HALF)
		var fade := 1.0 - smoothstep(0.82, 0.93, absf(extra)) + smoothstep(1.0, 1.25, absf(extra))
		extra *= 1.0 - smoothstep(0.91, 1.07, absf(extra))
		var start := maxf(0.0, -extra)
		var uv := Vector2(start, start + 1.0) / (1.0 + absf(extra))
		shared[p] = Vector3(fade, uv.x, uv.y)

# Если соседние ветви расходятся более чем на 180°, между торцами
# остаётся открытая щель. Закрываем её одним треугольником.
static func _road_joins(st: SurfaceTool, joins: Dictionary) -> void:
	st.set_color(Color(0, 0, 0, 0))
	for branches in joins.values():
		branches.sort_custom(func(a, b): return a[0] < b[0])
		for i in branches.size():
			var prev: Array = branches[i - 1]
			var next: Array = branches[i]
			if fposmod(next[0] - prev[0], TAU) > PI:
				var a: Vector3 = (prev[1] + prev[2]) * 0.5
				var b: Vector3 = (next[1] + next[2]) * 0.5
				var tip := a
				# На крутом склоне торцы расходятся по высоте. Заводим
				# вершину под обе ленты, чтобы при взгляде сбоку не было щели.
				if absf(a.y - b.y) > 0.1:
					tip = a.lerp((prev[1] + next[2]) * 0.5, 0.5)
					tip.y = minf(tip.y, minf(a.y, b.y))
				st.add_vertex(tip)
				st.add_vertex(next[1])
				st.add_vertex(prev[2])

# Пересечения внутри профилей ищем только среди кромок у погасшей
# разметки. У общих узлов скругляем только соседние ветви.
static func _round_roads(st: SurfaceTool, joins: Dictionary, edges: Dictionary) -> void:
	var back := {}
	for a in edges:
		back[edges[a]] = a
	st.set_color(Color(0, 0, 0, 0))
	for branches: Array in joins.values():
		# Не меняем даже широкую сторону развилки с почти общим полотном.
		var open := branches.size() >= 3
		for i in branches.size():
			if fposmod(branches[i][0] - branches[i - 1][0], TAU) < PI / 6.0:
				open = false
		if open:
			for i in branches.size():
				_round_corner(st, edges, back, branches[i][1], branches[i - 1][2])
		for branch in branches:
			back.erase(edges.get(branch[1]))
			edges.erase(back.get(branch[2]))
			edges.erase(branch[1])
			back.erase(branch[2])
	# Далёкие отрезки не пересекаются. Пропускаем их по координате X.
	var starts := back.keys()
	starts.sort()
	var span := Terrain.PROFILE_STEP * 2.1
	for a: Vector3 in edges:
		var lo := starts.bsearch(Vector3(a.x - span, -INF, -INF))
		for i in range(lo, starts.size()):
			var b: Vector3 = starts[i]
			if b.x > a.x + span:
				break
			if absf(b.z - a.z) < span:
				_round_corner(st, edges, back, a, b)

static func _round_corner(st: SurfaceTool, edges: Dictionary, back: Dictionary, a: Vector3, b: Vector3) -> void:
	var end_a: Vector3 = edges.get(a, a)
	var end_b: Vector3 = back.get(b, b)
	var u := Vector2(end_a.x - a.x, end_a.z - a.z)
	var v := Vector2(end_b.x - b.x, end_b.z - b.z)
	if u.normalized().cross(v.normalized()) > -0.95:
		return
	# Кромки направлены в разные стороны. Находим их пересечение в плане.
	var diff := Vector2(b.x - a.x, b.z - a.z)
	var t := Vector2(diff.cross(v), diff.cross(u)) / u.cross(v)
	if t.x < 0.001 or t.x > 0.999 or t.y < 0.001 or t.y > 0.999:
		return
	var p := a.lerp(end_a, t.x)
	var q := b.lerp(end_b, t.y)
	if absf(p.y - q.y) > 0.065:
		return
	q.x = p.x
	q.z = p.z
	# Строим дугу по касательным к кромкам. Если она заходит на
	# следующую секцию, сохраняем и промежуточную вершину её края.
	const R := ROAD_HALF * 0.85
	var left := p.move_toward(end_a, R)
	var right := q.move_toward(end_b, R)
	var extend_a := edges.has(end_a) and p.distance_to(end_a) < R - 0.05
	var extend_b := back.has(end_b) and q.distance_to(end_b) < R - 0.05
	if extend_a:
		left = end_a.move_toward(edges[end_a], R - p.distance_to(end_a))
	if extend_b:
		right = end_b.move_toward(back[end_b], R - q.distance_to(end_b))
	var pivot := (p + q) * 0.5
	var path := PackedVector3Array([left])
	for i in range(1, 6):
		var w := i / 6.0
		path.append(left.lerp(pivot, w).lerp(pivot.lerp(right, w), w))
	path.append(right)
	for x in path:
		var lift := x.y - Terrain.surface(x.x, x.z)
		if lift < 0.06 or lift > 0.25:
			return
	# Освещение всего скругления по плоскости двух кромок. Так шов
	# перепада высот не отбрасывает резкую тёмную полосу.
	st.set_normal((right - pivot).cross(left - pivot).normalized())
	if extend_a:
		_triangle(st, end_a, left, path[1])
		path[0] = end_a
	if extend_b:
		_triangle(st, end_b, path[5], right)
		path[6] = end_b
	# Две ленты могут расходиться по высоте на несколько сантиметров.
	if absf(p.y - q.y) < 0.001:
		p = pivot
		q = pivot
	else:
		_triangle(st, p, path[3], q)
		_triangle(st, p, q, a if p.y > q.y else b)
	for i in 6:
		_triangle(st, p if i < 3 else q, path[i], path[i + 1])

static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

# В start и end записаны положение вдоль секции, сила разметки и две
# поперечные координаты. В меш передаём всё через цвет вершины.
# Канал альфа различает дорогу (0), настил (0,25) и бетон (1). Меш непрозрачный.
static func _asphalt(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		start: Vector4, end: Vector4, edges: Dictionary) -> void:
	# На перегибе склона делим только задетую секцию, до трёх раз.
	if end.x - start.x > 0.125:
		var left := (a + d) * 0.5
		var right := (b + c) * 0.5
		var yl := Terrain.surface(left.x, left.z) + 0.055
		var yr := Terrain.surface(right.x, right.z) + 0.055
		var center := (a + c) * 0.5
		if left.y < yl or right.y < yr or center.y < Terrain.surface(center.x, center.z) + 0.04:
			left.y = maxf(left.y, yl + 0.07)
			right.y = maxf(right.y, yr + 0.07)
			var middle := (start + end) * 0.5
			_asphalt(st, a, b, right, left, start, middle, edges)
			_asphalt(st, left, right, c, d, middle, end, edges)
			return
	# На перегибах исключаем дроблёные секции. Обе кромки
	# записываем в порядке обхода ленты.
	if end.x - start.x == 1.0 and minf(start.y, end.y) == 0:
		edges[a] = d
		edges[c] = b
	_strip(st, a, b, c, d, start, end, 0.0)

static func _strip(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		start: Vector4, end: Vector4, kind: float) -> void:
	var ca := Color(start.z, start.x, start.y, kind)
	var cc := Color(end.w, end.x, end.y, kind)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(Color(start.w, start.x, start.y, kind))
	st.add_vertex(b)
	st.set_color(cc)
	st.add_vertex(c)
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cc)
	st.add_vertex(c)
	st.set_color(Color(end.z, end.x, end.y, kind))
	st.add_vertex(d)

# вершина ленты: не ниже реальной поверхности меша (поперечный уклон)
static func _rv(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, maxf(y, Terrain.surface(p.x, p.y) + 0.1), p.y)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for v in [a, b, c, a, c, d]:
		st.set_color(col)
		st.add_vertex(v)

static func _deck_seg(st: SurfaceTool, p0: Vector2, p1: Vector2, n0: Vector2, n1: Vector2,
		y0: float, y1: float, col: Color, rail_col: Color, detailed: bool) -> void:
	var a := Vector3(p0.x - n0.x * DECK_HALF, y0, p0.y - n0.y * DECK_HALF)
	var b := Vector3(p0.x + n0.x * DECK_HALF, y0, p0.y + n0.y * DECK_HALF)
	var c := Vector3(p1.x + n1.x * DECK_HALF, y1, p1.y + n1.y * DECK_HALF)
	var d := Vector3(p1.x - n1.x * DECK_HALF, y1, p1.y - n1.y * DECK_HALF)
	var dn := Vector3(0, -1.0, 0)
	var up := Vector3(0, 1.0, 0)
	if detailed:
		_strip(st, a, b, c, d, Vector4(0, 1, 0, 1), Vector4(1, 1, 0, 1), 0.25)
	else:
		_quad(st, a, b, c, d, col)
	_quad(st, a + dn, d + dn, c + dn, b + dn, col.darkened(0.3)) # низ
	_quad(st, a, d, d + dn, a + dn, col.darkened(0.15))          # борта
	_quad(st, b, c, c + dn, b + dn, col.darkened(0.15))
	_quad(st, a, d, d + up, a + up, rail_col)                    # перила
	_quad(st, b, c, c + up, b + up, rail_col)

static func _pier(st: SurfaceTool, p: Vector2, y_deck: float, col: Color) -> void:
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
