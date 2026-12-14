extends "res://arena/village_mesh.gd"

const Basin = preload("res://arena/basin.gd")
const PORT := 80.0
const WIDTH := 3.92
const PAVEMENT := Basin.TERRACE + 0.11
const SOUTH := Vector3(-420, 3.75, 1062)
const PORT_PIER := 61.0
const SOUTH_PIER := 42.0
const FACADES := [Color("ffe6bc"), Color("f6cb86"), Color("e9e8d4"), Color("dba478"), Color("e6c492")]
const TILES := [Color("b4452b"), Color("784337"), Color("bc623a"), Color("456371"), Color("d07a4f")]
# Угол, отступ от дороги, ширина, этажность, глубина, цвет.
const LOTS := [
	[33, 17, 14, 2, 10, 0], [42, 13, 13, 1, 9, 3], [48, -13, 16, 2, 10, 1],
	[54, 15, 21, 2, 10, 4], [61, 13, 13, 1, 9, 0], [66, -13, 13, 2, 8, 2],
	[68, 14, 14, 2, 9, 2], [73, 13, 11, 2, 8, 0], [79, -14, 23, 3, 11, 0],
	[87, 14, 15, 2, 9, 1], [90, -15, 14, 1, 10, 3], [96, 12, 15, 2, 9, 2],
	[102, -14, 19, 2, 11, 4], [106, 12, 12, 1, 9, 2], [113, -13, 12, 1, 8, 0],
	[119, 12, 11, 2, 7, 3], [128, 15, 17, 1, 8, 4], [148, 18, 13, 1, 10, 3],
	[213, 15, 12, 2, 8, 1], [228, 14, 17, 1, 9, 3], [259, 14, 20, 1, 11, 2],
	[268, 12, 12, 2, 9, 0], [313, 15, 16, 1, 8, 4],
]

# Линия движения и края асфальта строятся по одной кривой.
static func road(a: float, offset: float) -> Transform3D:
	var p := Vector2(170 * cos(a) + 9 * cos(2 * a + 0.55) + 6 * sin(3 * a - 0.2),
			77 * sin(a) + 5 * cos(3 * a) - 4 * cos(2 * a))
	var t := Vector2(-170 * sin(a) - 18 * sin(2 * a + 0.55) + 18 * cos(3 * a - 0.2),
			77 * cos(a) - 15 * sin(3 * a) + 8 * sin(2 * a)).normalized()
	var island: Array = Basin.ISLANDS[0]
	p = island[0] + p.rotated(island[3])
	t = t.rotated(island[3])
	var right := Vector3(-t.y, 0, t.x)
	var frame := Basis(Vector3(t.x, 0, t.y), Vector3.UP, right)
	return Transform3D(frame, Vector3(p.x, PAVEMENT, p.y) - right * offset)

func build(basin: Basin, sun: Vector3, simple: bool) -> void:
	var steps := 96 if simple else 160
	var prev := road(0, 0)
	var distance := 0.0
	for i in steps:
		var next := road(TAU * (i + 1) / steps, 0)
		var a := prev.origin + prev.basis.z * WIDTH
		var b := next.origin + next.basis.z * WIDTH
		face(a, b, next.origin - next.basis.z * WIDTH, prev.origin - prev.basis.z * WIDTH,
				Color("666465"), ROAD, distance)
		if i >= steps * 0.125 and i < steps * 0.375:
			for side: float in [-1.0, 1.0]:
				var d := Vector3.DOWN * 0.052
				var l := prev.origin + d + prev.basis.z * (3.82 * side)
				var r := next.origin + d + next.basis.z * (3.82 * side)
				var l2 := l + prev.basis.z * (1.61 * side)
				var r2 := r + next.basis.z * (1.61 * side)
				if side < 0:
					face(l, r, r2, l2, Color("cfb893"), PAVING)
				else:
					face(l2, r2, r, l, Color("cfb893"), PAVING)
		distance += a.distance_to(b)
		prev = next
	var occupied := PackedVector3Array()
	var plaza := road(deg_to_rad(PORT), 13.25).translated(Vector3.DOWN * 0.035)
	ground(plaza, 20, 19.6, Color("d5bd95"))
	occupied.append(Vector3(plaza.origin.x, 14.5, plaza.origin.z))
	for lot in LOTS:
		var side: float = lot[1]
		var size := Vector3(lot[2], lot[3] * 3.14, lot[4])
		var pose := road(deg_to_rad(lot[0]), side).translated(Vector3.DOWN * 0.064)
		var path := absf(side) - 3.5
		var entry := pose.translated_local(Vector3(0, 0.025, signf(side) * path * 0.5))
		ground(entry, 2.6, path, Color("d2b491"))
		ground(pose, size.x + 2.0, size.z + 1.8, Color("bca786"))
		cottage(pose, size, FACADES[lot[5]], TILES[lot[5]], simple)
		if not simple:
			var front := pose.translated_local(Vector3(0, 0, signf(side) * (0.5 * size.z + 0.2)))
			block(front, Vector3(1.62, 2.46, 0.59), Color("57362b"))
			block(front.translated(Vector3.UP * 2.46), Vector3(3.9, 0.33, 1.7), TILES[lot[5]])
			if lot[3] > 1 and lot[0] % 2 == 0:
				var porch := front.translated_local(Vector3(0, 3.26, signf(side) * 0.63))
				block(porch, Vector3(size.x * 0.83, 0.75, 0.95), Color("8d5435"))
		basin.shadow(pose.origin, -sun * (size.y + 1.5) / sun.y, size.z * 0.65)
		occupied.append(Vector3(pose.origin.x, size.x * 0.56 + 2.0, pose.origin.z))
	# Башенка старой гостиницы узнаваема с обоих берегов.
	var tower := road(deg_to_rad(79), -14).translated_local(Vector3(5.9, -0.11, -3.7))
	cottage(tower, Vector3(6.7, 15.7, 6.7), FACADES[2], TILES[3], simple)
	basin.shadow(tower.origin, -sun * 16.0 / sun.y, 4.6)
	_orchard(basin, sun, occupied, simple)
	for side in [-1.0, 1.0]:
		var shed := plaza.translated_local(Vector3(7.46 * side, 0, 1.0))
		cottage(shed, Vector3(3.74, 3.14, 6.1), FACADES[1], TILES[3], simple)
		basin.shadow(shed.origin, -sun * 4.4 / sun.y, 3.3)
		var tree_at := plaza.translated_local(Vector3(6.7 * side, 0, -6.4))
		tree(tree_at.origin, 2.33, 9.5, Color("5b7932"), simple)
		basin.shadow(tree_at.origin, -sun * 7.7 / sun.y, 2.7)
	var quay := harbor()
	var end := quay + direction() * PORT_PIER
	landing(quay, end)
	if not simple:
		_skiffs(end)

func _skiffs(end: Vector3) -> void:
	var z := direction()
	var jetty := Transform3D(Basis(Vector3.UP.cross(z), Vector3.UP, z), Vector3(end.x, 0, end.z))
	block(jetty.translated_local(Vector3(-14, 0.63, -14)), Vector3(22, 0.8, 2.4), Color("b19776"))
	block(jetty.translated_local(Vector3(-5.6, 1.39, -14)), Vector3(5.42, 0.5, 2.4), Color("b19776"))
	block(jetty.translated_local(Vector3(-4.55, 1.89, -14)), Vector3(3.3, 0.34, 2.4), Color("b19776"))
	for i in 3:
		var skiff := jetty.translated_local(Vector3(-8.4 - 6.4 * i, 0, -8.75))
		var paint: Color = FACADES[i]
		block(skiff, Vector3(2.58, 0.85, 6.8), paint)
		block(skiff.translated(Vector3.UP * 0.85), Vector3(1.95, 0.18, 5.4), Color("463023"))
		block(skiff.translated_local(Vector3(0, 1.03, 0.84)), Vector3(2.17, 0.72, 2.25), TILES[i + 1])
		for side in [-1, 1]:
			block(skiff.translated_local(Vector3(2.01 * side, 0, -5.25)), Vector3(0.37, 1.72, 0.37), Color("594131"))

func _orchard(basin: Basin, sun: Vector3, occupied: PackedVector3Array, simple: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 51494
	for i in (133 if simple else 221):
		var angle := rng.randf_range(0, TAU)
		var offset := rng.randf_range(10.0, 17.0) * (-1 if i % 2 else 1)
		var p := road(angle, offset).origin - Vector3.UP * 0.23
		var clear := true
		for lot in occupied:
			var d := lot.y + 1.7
			if absf(p.x - lot.x) < d and Vector2(p.x - lot.x, p.z - lot.z).length_squared() < d * d:
				clear = false
				break
		if not clear:
			continue
		var w := rng.randf_range(1.51, 2.76)
		var h := rng.randf_range(6.3, 11.6)
		var color := Color("1e5339").lerp(Color("82923a"), rng.randf())
		tree(p, w, h, color, simple)
		basin.shadow(p, -sun * h * 0.77 / sun.y, w)
		occupied.append(Vector3(p.x, w, p.z))

static func harbor() -> Vector3:
	return road(deg_to_rad(PORT), 19.0).origin

static func direction() -> Vector3:
	var delta := SOUTH - harbor()
	return Vector3(delta.x, 0, delta.z).normalized()

func landing(from: Vector3, end: Vector3) -> void:
	end.y = 1.66
	if from.y > Basin.TERRACE:
		var axis := direction()
		var level := Transform3D(Basis(Vector3.UP.cross(axis), Vector3.UP, axis), from + axis * 7.0)
		block(level.translated(Vector3.DOWN * 0.75), Vector3(6.7, 0.74, 14.1), Color("97724f"))
		for side in [-1, 1]:
			block(level.translated_local(Vector3(3.14 * side, 0, 0)), Vector3(0.34, 0.48, 14), Color("eadaba"))
		from += axis * 14
	var z := (end - from).normalized()
	var x := Vector3.UP.cross(z).normalized()
	var slope := Transform3D(Basis(x, z.cross(x), z), (end + from) * 0.5)
	var length := end.distance_to(from)
	block(slope.translated_local(Vector3.DOWN * 0.74), Vector3(6.7, 0.74, length), Color("97724f"))
	for side in [-1, 1]:
		block(slope.translated_local(Vector3(3.14 * side, 0, 0)), Vector3(0.34, 0.48, length), Color("eadaba"))
		for i in 6:
			var p := slope * Vector3(2.81 * side, 0, (0.5 - i / 6.0) * length)
			block(Transform3D(Basis.IDENTITY, Vector3(p.x, 0, p.z)), Vector3(0.81, p.y + 0.73, 0.81), Color("594131"))
	var terminal := Transform3D(Basis(x, Vector3.UP, x.cross(Vector3.UP)), end - Vector3.UP * 1.27)
	block(terminal, Vector3(15.5, 1.27, 8.0), Color("c4b29c"))
	for side in [-1, 1]:
		block(terminal.translated_local(Vector3(6.7 * side, 1.27, 0)), Vector3(0.8, 1.12, 7.6), Color("ffd18b"))
