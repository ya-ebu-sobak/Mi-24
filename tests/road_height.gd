extends SceneTree

const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")

func _initialize() -> void:
	Terrain.set_grid(Heights.read())
	var decks := 0
	for profile in Terrain.profiles():
		var pts: PackedVector2Array = profile.pts
		var ys: PackedFloat32Array = profile.y
		var deck: PackedByteArray = profile.deck
		for i in pts.size() - 1:
			if deck[i] == 0 or deck[i + 1] == 0:
				continue
			decks += 1
			# Посередине пролёта до обоих узлов у края настила больше 7 м.
			var mid := pts[i].lerp(pts[i + 1], 0.5)
			var side := (pts[i + 1] - pts[i]).normalized().orthogonal() * 6.0
			var h := lerpf(ys[i], ys[i + 1], 0.5)
			for p: Vector2 in [mid, mid - side, mid + side]:
				assert(absf(Terrain.bridge_y(p.x, p.y) - h) < 0.005)
				assert(Terrain.road_y(p.x, p.y) >= h - 0.005)
				assert(Terrain.ground_height(p.x, p.y) >= h - 0.005)
				assert(not Terrain.is_water(p.x, p.y))
	assert(decks > 0)

	var original := Terrain._road_spans
	Terrain._road_spans = {}
	# Короткий участок и граница отрицательной ячейки.
	var line := PackedVector2Array([Vector2(-65, 0), Vector2(-64.5, 0), Vector2(-54.5, 0)])
	var heights := PackedFloat32Array([2, 3, 7])
	for i in 2:
		Terrain._index_span(line, heights, i, true)
	assert(is_equal_approx(Terrain.road_y(-64.75, 0), 2.5))
	assert(is_equal_approx(Terrain.bridge_y(-64, 6.4), 3.2))
	assert(is_equal_approx(Terrain.road_y(-59.5, 7), 5.0))
	assert(Terrain.bridge_y(-59.5, 7) == -1e9)
	assert(Terrain.road_y(-59.5, 7.01) == -1e9)
	# Пересечение с более высокой дорогой, высота самого моста прежняя.
	Terrain._index_span(PackedVector2Array([Vector2(-59.5, -5), Vector2(-59.5, 5)]),
			PackedFloat32Array([10, 12]), 0, false)
	assert(is_equal_approx(Terrain.road_y(-59.5, 0), 11.0))
	assert(is_equal_approx(Terrain.bridge_y(-59.5, 0), 5.0))
	# На внутренней стороне поворота оба отрезка близко, но срез у них общий.
	var corner := PackedVector2Array([Vector2(-10, 0), Vector2.ZERO, Vector2(0, 10)])
	for i in 2:
		Terrain._index_span(corner, heights, i, false)
	assert(is_equal_approx(Terrain.road_y(-5, 0), 2.5))
	for x in [-3.001, -3.0, -2.999]:
		assert(absf(Terrain.road_y(x, 3) - 3.0) < 0.001)
	assert(Terrain.bridge_y(-5, 0) == -1e9)
	Terrain._road_spans = original
	print("ROAD_HEIGHT_OK")
	quit()
