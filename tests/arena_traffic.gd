extends SceneTree

const Village = preload("res://arena/village.gd")
const Shore = preload("res://arena/shore.gd")
const Basin = preload("res://arena/basin.gd")
const Vista = preload("res://arena/vista.gd")

# Все четыре линии обходят остров в одном направлении.
class Boundary:
	var points := PackedVector2Array()
	var angles := PackedFloat64Array()
	var start := 0.0

	func add(p: Vector3) -> void:
		var q := Vector2(p.x, p.z) - Vector2(Basin.ISLANDS[0][0])
		if points.is_empty():
			start = q.angle()
		points.append(q)
		angles.append(fposmod(q.angle() - start, TAU))

	func contains(p: Vector2) -> bool:
		var q := p - Vector2(Basin.ISLANDS[0][0])
		var i := angles.bsearch(fposmod(q.angle() - start, TAU)) % points.size()
		return (points[i] - points[i - 1]).cross(q - points[i - 1]) >= 0.0

func _initialize() -> void:
	for simple in [false, true]:
		if not _lap(simple):
			quit(1)
			return
	print("ARENA_TRAFFIC_OK")
	quit()

# Граница полосы идёт по треугольникам дороги, включая их диагонали.
# На редкой сетке она отличается от идеальной кривой в повороте.
func _line(town: Village, offset: float) -> Boundary:
	var line := Boundary.new()
	var f := 0.5 + offset / (2.0 * Village.WIDTH)
	for j in range(0, town._indices.size(), 3):
		var a := town._indices[j]
		if town._style[a].x != Village.ROAD:
			continue
		if town._indices[j + 1] == a + 1:
			# Начало участка и точка на диагонали до следующего участка.
			for corner in [a + 3, a + 2]:
				var p := town._points[a].lerp(town._points[corner], f)
				line.add(p)
	return line

func _separate(a: Transform3D, b: Transform3D, half: Vector2) -> bool:
	for axis: Vector3 in [a.basis.x, a.basis.z, b.basis.x, b.basis.z]:
		var x := absf(axis.dot(a.basis.x)) + absf(axis.dot(b.basis.x))
		var z := absf(axis.dot(a.basis.z)) + absf(axis.dot(b.basis.z))
		if absf(axis.dot(a.origin - b.origin)) > x * half.x + z * half.y:
			return true
	return false

func _lap(simple: bool) -> bool:
	var basin := Basin.new()
	basin.build(simple)
	var town := Village.new()
	town.build(basin, Vista.SUN, simple)
	var coast := Shore.new()
	var mesh := coast._van(simple)
	coast.free()
	var half := Vector2.ZERO
	var body := PackedVector2Array()
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	# Включаем и контактную тень под колёсами.
	for p in vertices:
		body.append(Vector2(p.x, p.z))
		half = half.max(Vector2(absf(p.x), absf(p.z)))
	var hull := Geometry2D.convex_hull(body)
	assert(half.x > 2.4 and half.y > 1.0)
	# Кромки краски заданы в village.gdshader.
	var side := 3.18 - 0.092
	var inner := [_line(town, -side), _line(town, 0.087)]
	var outer := [_line(town, -0.087), _line(town, side)]
	for line: Boundary in inner + outer:
		assert(not line.points.is_empty())
		for j in range(1, line.angles.size()):
			assert(line.angles[j] > line.angles[j - 1])
	for i in town._points.size():
		if town._style[i].x != Village.ROAD:
			var p := town._points[i]
			var pt := Vector2(p.x, p.z)
			assert(not outer[1].contains(pt) or inner[0].contains(pt))
	for tree in basin._trees:
		var radius := tree.basis.x.length() * 0.5
		var center := Vector2(tree.origin.x, tree.origin.z)
		if center.distance_to(Basin.ISLANDS[0][0]) < 320:
			for corner in [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]:
				var pt: Vector2 = center + corner * radius
				assert(not outer[1].contains(pt) or inner[0].contains(pt))
	for i in Shore.PAINT.size():
		assert(Shore.vehicle(i, 17.25) == Shore.vehicle(i, 17.25 + Shore.LAP * 10000))
	for frame in int(Shore.LAP * 4):
		var traffic: Array[Transform3D] = []
		for i in Shore.PAINT.size():
			var pose := Shore.vehicle(i, frame * 0.25)
			for other in traffic:
				assert(_separate(pose, other, half))
			traffic.append(pose)
			for point in hull:
				var p := pose * Vector3(point.x, 0, point.y)
				var pt := Vector2(p.x, p.z)
				assert(outer[i % 2].contains(pt))
				assert(not inner[i % 2].contains(pt))
	return true
