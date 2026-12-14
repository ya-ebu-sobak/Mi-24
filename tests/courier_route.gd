extends SceneTree

const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")
const Route = preload("res://courier/route.gd")

func _initialize() -> void:
	Terrain.set_grid(Heights.read())
	var route := Route.new()
	_paths(route)
	_drive(route)
	_bridge(route)
	_fork(route)
	print("COURIER_ROUTE_OK")
	quit()

func _paths(r: Route) -> void:
	assert(r.sample(0).is_empty())
	assert(r.plan(3, 4))
	assert(r.nodes == PackedInt32Array([3, 4]))
	var closed := r.edges
	assert(r.plan(3, 4, closed))
	assert(r.nodes == PackedInt32Array([3, 14, 15, 5, 4]))
	assert(r.plan(4, 3, closed))
	assert(r.nodes == PackedInt32Array([4, 5, 15, 14, 3]))
	assert(r.plan(12, 13, PackedInt32Array(), {"max_grade": 0.05}))
	assert(r.nodes == PackedInt32Array([12, 24, 13]))
	assert(not r.plan(3, 4, PackedInt32Array(), {"allow_bridges": false}))
	assert(r.status == ERR_CANT_RESOLVE)
	assert(r.nodes.is_empty() and r.edges.is_empty() and r.duration == 0.0 and r.length == 0.0)
	assert(r.sample(8).is_empty())
	assert(not r.plan(0, 1, PackedInt32Array([0, 7])))
	assert(not r.plan(1, 1))
	assert(not r.plan(-1, 0))
	assert(not r.plan(0, Terrain.ROAD_NODES.size()))
	assert(not r.plan(0, 1, PackedInt32Array([-1])))
	for opts in [{"width": 2.31}, {"wheelbase": 0}, {"length": 7}, {"max_grade": NAN}, {"cruise": 0}]:
		assert(not r.plan(0, 1, PackedInt32Array(), opts))
		assert(r.status == ERR_INVALID_PARAMETER)

func _drive(r: Route) -> void:
	assert(r.plan(0, 18))
	assert(r.length > 4100 and r.length < 4200 and r.duration > 0)
	var first := r.sample(0)
	var last := r.sample(r.duration)
	assert(first == r.sample(-INF) and last == r.sample(INF))
	assert(first.speed == 0 and first.distance == 0 and not first.arrived)
	assert(last.speed == 0 and last.distance == r.length and last.arrived)
	assert(r.sample(NAN).is_empty())
	var reference := r.sample(125.125)
	var count := ceili(r.duration * 30.0)
	var dt := r.duration / count
	var prev := first
	var slow := false
	for i in range(1, count + 1):
		var now := r.sample(i * dt)
		var pose: Transform3D = now.pose
		assert(pose.is_finite() and is_equal_approx(pose.basis.determinant(), 1.0))
		assert(now.distance >= prev.distance and now.speed >= 0 and now.speed <= 16)
		var accel: float = (now.speed - prev.speed) / dt
		assert(accel <= Route.ACCEL + 0.001 and accel >= -Route.BRAKE - 0.001)
		var travel: Vector3 = pose.origin - prev.pose.origin
		assert(absf(travel.length() - (now.distance - prev.distance)) < 0.008)
		assert(travel.dot(-pose.basis.z) >= -0.001)
		if now.distance > 1000 and now.distance < r.length - 500 and now.speed < 4:
			slow = true
		prev = now
	assert(slow)
	for rate in [1, 2, 8, 60]:
		for i in range(0, 125 * 8, rate):
			r.sample(float(i) / 8.0)
		assert(r.sample(125.125) == reference)

func _bridge(r: Route) -> void:
	var profile: Dictionary = Terrain.profiles()[3]
	var p: PackedVector2Array = profile.pts.duplicate()
	var flags: PackedByteArray = profile.deck
	var reverse_pose := Vector3.ZERO
	for wheelbase in [4.0, 3.30, 3.72]:
		assert(r.plan(4, 3, PackedInt32Array(), {"wheelbase": wheelbase}))
		var origin: Vector3 = r.sample(0.45 * r.duration).pose.origin
		if not reverse_pose.is_zero_approx():
			assert(reverse_pose.distance_to(origin) < 0.02)
		reverse_pose = origin
		assert(profile.pts == p)
	for u in [3, 4]:
		assert(r.plan(u, 7 - u))
		var crosses := 0
		for i in ceili(r.duration * 4.0):
			var pose: Transform3D = r.sample(i / 4.0).pose
			var q := Vector2(pose.origin.x, pose.origin.z)
			for j in range(flags.find(1), flags.rfind(1)):
				var axis := (p[j + 1] - p[j]).normalized()
				var d := q - p[j]
				if d.dot(axis) < 0 or (q - p[j + 1]).dot(axis) >= 0:
					continue
				if absf(axis.cross(d)) > 5:
					continue
				var right := axis.cross(d) * (1.0 if u == 3 else -1.0)
				assert(absf(right - Route.LANE) < 0.14)
				assert(absf(Terrain.road_y(q.x, q.y) - pose.origin.y) < 0.06)
				crosses += 1
		assert(crosses > 80)

# Почти параллельные дороги. Проверяем дугу, а не срез через узел.
func _fork(r: Route) -> void:
	var blocked := PackedInt32Array([36])
	assert(r.plan(25, 17, blocked))
	assert(r.nodes == PackedInt32Array([25, 7, 17]))
	var prev: Transform3D = r.sample(0).pose
	var inside := false
	for i in ceili(r.duration * 15):
		var frame := r.sample(i / 15.0)
		var pose: Transform3D = frame.pose
		assert(prev.basis.z.angle_to(pose.basis.z) < 0.07)
		if frame.distance > 1500 and frame.distance < r.length - 1000 and frame.speed < 4.0:
			inside = true
			for x in [-1.15, 1.15]:
				for z in [-3.55, 0.0, 3.55]:
					var p := pose * Vector3(x, 0, z)
					assert(Terrain.road_y(p.x, p.z) > -100)
		prev = pose
	assert(inside)
