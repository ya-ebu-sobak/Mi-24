extends RefCounted
# Поездка по вымышленной дорожной сети. План строится один раз после
# установки сетки высот. Для воспроизведения нужно только время поездки.
const Terrain = preload("res://terrain.gd")
const LANE := 1.65  # середина между осевой и белой кромкой
const STOP := 4.0   # останавливаться всем кузовом до конца полотна
const APPROACH := 60.0
const ACCEL := 1.6
const BRAKE := 2.6
const LATERAL := 1.85

var nodes := PackedInt32Array()
var edges := PackedInt32Array()
var length := 0.0
var duration := 0.0
var status := ERR_UNCONFIGURED

var _roads := PackedVector3Array()  # длина по оси, предельный уклон, наличие моста
var _point := PackedVector3Array()
var _heading := PackedVector3Array()
var _distance := PackedFloat64Array()
var _time := PackedFloat64Array()
var _speed := PackedFloat64Array()
var _cruise := 16.0

# Номера закрытых рёбер общие для обоих направлений. Размеры в метрах,
# скорость в м/с, уклон в долях (0.06 означает 6%).
func plan(from_node: int, to_node: int, blocked_edges := PackedInt32Array(), options: Dictionary = {}) -> bool:
	nodes = PackedInt32Array()
	edges = PackedInt32Array()
	length = 0.0
	duration = 0.0
	_point.clear()
	_heading.clear()
	_distance.clear()
	_time.clear()
	_speed.clear()
	status = ERR_INVALID_PARAMETER
	var n := Terrain.ROAD_NODES.size()
	if from_node < 0 or from_node >= n or to_node < 0 or to_node >= n or from_node == to_node:
		return false
	for k in blocked_edges:
		if k < 0 or k >= Terrain.ROAD_EDGES.size():
			return false
	for key: Variant in options:
		if key == "allow_bridges":
			if not options[key] is bool:
				return false
		elif not (options[key] is float or options[key] is int):
			return false
	var width := float(options.get("width", 2.30))
	var body := float(options.get("length", 6.90))
	var wheelbase := float(options.get("wheelbase", 4.0))
	var grade := float(options.get("max_grade", 0.10))
	_cruise = float(options.get("cruise", 16.0))
	if not (width > 0.0 and width <= 2.30 and wheelbase >= 2.6 and wheelbase <= 4.2 \
			and body >= wheelbase and body <= 6.90 and grade >= 0.0 and grade <= 1.0 \
			and _cruise > 0.0 and _cruise <= 30.0):
		return false
	if _roads.is_empty():
		_measure()
	if not _shortest(from_node, to_node, blocked_edges, grade, options.get("allow_bridges", true)):
		status = ERR_CANT_RESOLVE
		return false
	_trace(wheelbase)
	_schedule(wheelbase)
	status = OK
	return true

func road_grade(edge: int) -> float:
	return _roads[edge].y if edge >= 0 and edge < _roads.size() else 0.0

func _measure() -> void:
	for profile: Dictionary in Terrain.profiles():
		var p: PackedVector2Array = profile.pts
		var y: PackedFloat32Array = profile.y
		var d := 0.0
		var slope := 0.0
		for i in range(1, p.size()):
			var ds := p[i - 1].distance_to(p[i])
			d += ds
			slope = maxf(slope, absf(y[i] - y[i - 1]) / ds)
		_roads.append(Vector3(d, slope, float(profile.deck.has(1))))

# Дейкстра по длинам профилей. При равенстве расстояний первым
# обрабатывается узел с меньшим номером.
func _shortest(a: int, b: int, blocked: PackedInt32Array, grade: float, bridges: bool) -> bool:
	var n := Terrain.ROAD_NODES.size()
	var cost := PackedFloat64Array()
	var prev := PackedInt32Array()
	var done := PackedByteArray()
	cost.resize(n)
	cost.fill(INF)
	cost[a] = 0.0
	prev.resize(n)
	done.resize(n)
	while true:
		var best := INF
		var u := -1
		for i in n:
			if done[i] == 0 and cost[i] < best:
				best = cost[i]
				u = i
		if u == -1:
			return false
		if u == b:
			break
		done[u] = 1
		for k in _roads.size():
			var e: Array = Terrain.ROAD_EDGES[k]
			if u != e[0] and u != e[1]:
				continue
			var v: int = e[0] if u == e[1] else e[1]
			var r := _roads[k]
			if r.y > grade or (not bridges and r.z > 0.0) or k in blocked:
				continue
			if best + r.x < cost[v]:
				cost[v] = best + r.x
				prev[v] = k
	nodes.append(b)
	while b != a:
		edges.append(prev[b])
		var e: Array = Terrain.ROAD_EDGES[prev[b]]
		b = e[0] if b == e[1] else e[1]
		nodes.append(b)
	nodes.reverse()
	edges.reverse()
	return true

func _profile(i: int) -> PackedVector2Array:
	var k := edges[i]
	var p: PackedVector2Array = Terrain.profiles()[k].pts
	if Terrain.ROAD_EDGES[k][0] != nodes[i]:
		p = p.duplicate()
		p.reverse()
	return p

static func _right(v: Vector2) -> Vector2:
	return Vector2(-v.y, v.x)

# Радиус, отступ от узла до касания, смещение от осевой.
# На острой развилке заходим шире, плавно возвращаясь на полосу.
static func _turn(angle: float, wheelbase: float) -> Vector3:
	var half := absf(angle) * 0.5
	var radius := clampf(1.3 / maxf(0.001, 1.0 - cos(half)), wheelbase * 1.15, 150.0)
	var reach := minf(radius + signf(angle) * LANE, 4.25 + (radius - 1.15) * cos(half))
	# Даже на двух почти параллельных дорогах весь манёвр до первого изгиба.
	reach = minf(reach, 170.0 / maxf(tan(half), 0.001))
	return Vector3(radius, reach * tan(half), (reach - radius) * signf(angle))

func _trace(wheelbase: float) -> void:
	var p := _profile(0)
	var start := Vector3(0, STOP, LANE)
	for i in edges.size():
		var next := PackedVector2Array()
		var finish := Vector3(0, STOP, LANE)
		var incoming := (p[-1] - p[-2]).normalized()
		var angle := 0.0
		if i + 1 < edges.size():
			next = _profile(i + 1)
			angle = incoming.angle_to(next[1] - next[0])
			finish = _turn(angle, wheelbase)
		if i == 0:
			var u := (p[1] - p[0]).normalized()
			_add(p[0] + u * STOP + _right(u) * LANE, u, _cruise)
		for j in range(1, p.size() - 1):
			var sa := p[j].distance_to(p[0]) - start.y
			var sb := p[j].distance_to(p[-1]) - finish.y
			if minf(sa, sb) < 1.0:
				continue
			var u := (p[j] - p[j - 1]).normalized()
			var v := (p[j + 1] - p[j]).normalized()
			var bend := u.angle_to(v)
			if absf(bend) > 0.003:
				var radius := 4.0 / tan(absf(bend) * 0.5) - signf(bend) * LANE
				_arc(p[j], u, bend, Vector3(radius, 4.0, LANE))
			else:
				var t := minf(1.0, minf(sa, sb) / APPROACH)
				var shift := (start.z if sa < sb else finish.z) - LANE
				var offset := LANE + shift * (1.0 - smoothstep(0.0, 1.0, t))
				var slope := 6.0 * t * (1.0 - t) * shift * signf(sa - sb) / APPROACH
				var n := _right(u)
				_add(p[j] + n * offset, (u + n * slope).normalized(), _cruise)
		if next.is_empty():
			_add(p[-1] - incoming * STOP + _right(incoming) * LANE, incoming, _cruise)
		else:
			_arc(p[-1], incoming, angle, finish)
		start = finish
		p = next

func _arc(p: Vector2, u: Vector2, angle: float, turn: Vector3) -> void:
	if absf(angle) < 0.001:
		_add(p + _right(u) * LANE, u, _cruise)
		return
	var begin := p - u * turn.y + _right(u) * turn.z
	var signed_radius := turn.x * signf(angle)
	var steps := maxi(1, ceili(absf(angle) * maxf(10.0, turn.x / 8.0)))
	var limit := minf(_cruise, sqrt(LATERAL * turn.x))
	for j in steps + 1:
		var v := u.rotated(angle * float(j) / steps)
		_add(begin + _right(u - v) * signed_radius, v, limit)

func _add(p: Vector2, u: Vector2, limit: float) -> void:
	_point.append(Vector3(p.x, Terrain.road_y(p.x, p.y), p.y))
	_heading.append(Vector3(u.x, 0.0, u.y))
	_speed.append(limit)

# Два прохода учитывают разгон и заблаговременное торможение перед дугами.
func _schedule(wheelbase: float) -> void:
	var raw := _point.duplicate()
	_distance.append(0.0)
	_speed[0] = 0.0
	for i in _point.size():
		if i == 0 or i == _point.size() - 1:
			var a := maxi(i - 1, 0)
			var b := mini(i + 1, _point.size() - 1)
			_heading[i].y = (raw[b].y - raw[a].y) / raw[a].distance_to(raw[b])
		else:
			_ground(raw, i, wheelbase * 0.5)
		_heading[i] = _heading[i].normalized()
		if i == 0:
			continue
		var ds := _point[i - 1].distance_to(_point[i])
		length += ds
		_distance.append(length)
		_speed[i] = minf(_speed[i], sqrt(_speed[i - 1] ** 2 + 2.0 * ACCEL * ds))
	_speed[-1] = 0.0
	for i in range(_point.size() - 2, -1, -1):
		var ds := _distance[i + 1] - _distance[i]
		_speed[i] = minf(_speed[i], sqrt(_speed[i + 1] ** 2 + 2.0 * BRAKE * ds))
	_time.append(0.0)
	for i in range(1, _point.size()):
		duration += 2.0 * (_distance[i] - _distance[i - 1]) / (_speed[i] + _speed[i - 1])
		_time.append(duration)

# Две полосы на развилке могут пересекаться на разной высоте.
# Высота кузова — средняя между осями, наклон — по колёсам.
func _ground(raw: PackedVector3Array, i: int, half: float) -> void:
	var left := raw[i - 1].distance_to(raw[i])
	var right := raw[i].distance_to(raw[i + 1])
	if minf(left, right) >= half:
		var a := (raw[i].y - raw[i - 1].y) / left
		var b := (raw[i + 1].y - raw[i].y) / right
		_point[i].y += (b - a) * half * 0.25
		_heading[i].y = (a + b) * 0.5
		return
	var area := 0.0
	var rise := 0.0
	for side: int in [-1, 1]:
		var j := i
		var remaining := half
		while remaining > 0.0:
			var ds := raw[j + side].distance_to(raw[j])
			var h := minf(ds, remaining)
			var y := lerpf(raw[j].y, raw[j + side].y, h / ds)
			area += h * (raw[j].y + y) * 0.5
			if h == remaining:
				rise += side * y
			remaining -= h
			j += side
	_point[i].y = area / (2.0 * half)
	_heading[i].y = rise / (2.0 * half)

# Начало локальных координат между осями на полотне, вперёд по −Z.
# Положение определяется только секундами от старта, без накопления шага.
func sample(seconds: float) -> Dictionary:
	if status != OK or is_nan(seconds):
		return {}
	var t := clampf(seconds, 0.0, duration)
	var j := clampi(_time.bsearch(t), 1, _time.size() - 1)
	var i := j - 1
	var dt := t - _time[i]
	var v := lerpf(_speed[i], _speed[j], dt / (_time[j] - _time[i]))
	var ds := 0.5 * (_speed[i] + v) * dt
	var span := _distance[j] - _distance[i]
	var f := clampf(ds / span, 0.0, 1.0)
	var dir := _heading[i].lerp(_heading[j], f).normalized()
	var p := _point[i].lerp(_point[j], f * f * (3.0 - 2.0 * f))
	p += (_heading[i] * (1.0 - f) - _heading[j] * f) * (span * f * (1.0 - f))
	return {"pose": Transform3D(Basis.looking_at(dir, Vector3.UP), p),
		"speed": v, "distance": length if t == duration else _distance[i] + ds, "arrived": t == duration}
