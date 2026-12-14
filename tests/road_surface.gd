extends SceneTree

const RoadMesh = preload("res://road_mesh.gd")
const Cache = preload("res://road_cache.gd")
const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")
const Heights = preload("res://height_grid.gd")

func _initialize() -> void:
	Terrain.set_grid(Heights.read())
	var scene := World.new()
	scene.rng.seed = 12345
	var state := scene.rng.state
	_check_forks()
	scene._tm = StandardMaterial3D.new()
	var plain := _mesh(scene)
	var ground := ShaderMaterial.new()
	ground.shader = preload("res://landscape.gdshader")
	ground.set_shader_parameter("grain", GradientTexture2D.new())
	scene._tm = ground
	var detailed := _mesh(scene)
	assert(scene.rng.state == state)
	scene.free()

	var base: PackedVector3Array = plain[Mesh.ARRAY_VERTEX]
	var verts: PackedVector3Array = detailed[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = detailed[Mesh.ARRAY_COLOR]
	var j := 0
	var decks := 0
	for i in range(0, base.size(), 6):
		if colors[j].a > 0.1:
			# Геометрия моста совпадает. Меняется только разметка настила.
			var deck := colors[j].a < 0.5
			if deck:
				decks += 1
				assert(plain[Mesh.ARRAY_COLOR][i].is_equal_approx(Color("55524c")))
				assert(absf(verts[j].distance_to(verts[j + 1]) - RoadMesh.DECK_HALF * 2.0) < 0.002)
			for k in 6:
				assert(base[i + k] == verts[j + k])
				if deck:
					var uv: Color = colors[j + k]
					assert(uv.r == (1.0 if k in [1, 2, 4] else 0.0))
					assert(uv.g == (1.0 if k in [2, 4, 5] else 0.0))
					assert(uv.b == 1.0 and absf(uv.a - 0.25) < 0.005)
				else:
					assert(plain[Mesh.ARRAY_COLOR][i + k] == colors[j + k])
				assert(plain[Mesh.ARRAY_NORMAL][i + k] == detailed[Mesh.ARRAY_NORMAL][j + k])
			j += 6
			continue
		assert(base[i] == verts[j] and base[i + 1] == verts[j + 1])
		while true:
			_check_strip(verts[j], verts[j + 1], verts[j + 2], verts[j + 5])
			j += 6
			if colors[j - 1].g > 0.99:
				break
			assert(verts[j - 1] == verts[j] and verts[j - 4] == verts[j + 1])
		assert(base[i + 2] == verts[j - 4] and base[i + 5] == verts[j - 1])
	assert(decks > 0)
	# В конце меша остаются только треугольники стыков.
	assert(verts.size() > j and (verts.size() - j) % 3 == 0)
	for k in range(j, verts.size(), 3):
		assert(colors[k].a == 0.0 and colors[k].b == 0.0)
		assert((verts[k + 1] - verts[k]).cross(verts[k + 2] - verts[k]).length_squared() > 0.000001)
	_check_corners(verts, colors, j)
	print("ROAD_OK")
	quit()

# Внутреннее пересечение дорог 15 и 24. Все четыре вставки лежат
# снаружи обеих лент. Тонкие вертикальные грани только закрывают стык.
func _check_corners(verts: PackedVector3Array, colors: PackedColorArray, start: int) -> void:
	var a: PackedVector2Array = Terrain.profiles()[15].pts
	var b: PackedVector2Array = Terrain.profiles()[24].pts
	var u := (a[198] - a[197]).normalized()
	var v := (b[201] - b[200]).normalized()
	var corners := {}
	for i in range(start, verts.size(), 3):
		var normal := (verts[i + 1] - verts[i]).cross(verts[i + 2] - verts[i])
		if absf(normal.y) < 0.0001:
			continue
		for j in range(i, i + 3):
			var p := Vector2(verts[j].x, verts[j].z)
			var edge := Vector2(u.cross(p - a[197]), v.cross(p - b[200]))
			if edge.length_squared() > 225.0:
				continue
			assert(colors[j] == Color(0, 0, 0, 0))
			assert(minf(absf(edge.x), absf(edge.y)) >= RoadMesh.ROAD_HALF - 0.001)
			var lift := verts[j].y - Terrain.surface(p.x, p.y)
			assert(lift > 0.05 and lift < 0.25)
			corners[edge.sign()] = true
	assert(corners.size() == 4)

# Между двумя близкими лентами нет второй обочины. Даже при встречном
# порядке вершин обе полосы дают одну осевую линию.
func _check_forks() -> void:
	var strip := PackedVector2Array()
	var near := PackedVector2Array()
	for i in 9:
		strip.append(Vector2(10 * i, 0))
		near.append(Vector2(80 - 10 * i, 4))
	var paint := {}
	RoadMesh._align_paint(strip, near, paint)
	RoadMesh._align_paint(near, strip, paint)
	assert(not paint.has(strip[0]) and not paint.has(near[0]))
	for p: Vector2 in [strip[4], near[4]]:
		var uv: Vector3 = paint[p]
		assert(uv.x == 1.0 and uv.y == 0.0)
		assert(is_equal_approx(lerpf(uv.y, uv.z, 0.7), 0.5))
	var cross := PackedVector2Array([Vector2(40, -30), Vector2(40, 30)])
	RoadMesh._align_paint(strip, cross, paint)
	assert(paint[strip[4]].x == 0.0)

	# Узкий угол и перепад высот не должны порождать новых граней.
	var p: Vector2 = Terrain.profiles()[15].pts[197]
	var mid := Vector3(p.x, Terrain.surface(p.x, p.y) + 0.15, p.y)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var left := mid - Vector3.RIGHT * 5
	var sides := {left: mid + Vector3.RIGHT * 5}
	var right := mid + Vector3.BACK * 5
	var other := mid + Vector3.FORWARD * 5
	RoadMesh._round_corner(st, sides, {right: other}, left, right)
	RoadMesh._round_corner(st, sides, {right + Vector3.UP: other + Vector3.UP}, left, right + Vector3.UP)
	var offset := Vector3(5, 0, -0.5)
	RoadMesh._round_corner(st, sides, {mid - offset: mid + offset}, left, mid - offset)
	assert(st.commit_to_arrays()[Mesh.ARRAY_VERTEX].size() == 18)

func _mesh(scene: Node3D) -> Array:
	scene._build_roads()
	var roads: MeshInstance3D = scene.get_child(-1)
	assert(roads.mesh.get_surface_count() == 1)
	if scene._tm is ShaderMaterial:
		assert(roads.material_override.get_shader_parameter("grain") == scene._tm.get_shader_parameter("grain"))
	else:
		assert(roads.material_override is StandardMaterial3D)
	var actual := roads.mesh.surface_get_arrays(0)
	var detailed := scene._tm is ShaderMaterial
	assert(actual == RoadMesh.generate(detailed).surface_get_arrays(0))
	var ready := Cache.read(detailed)
	if ready:
		assert(ready.surface_get_arrays(0) == actual)
		assert(not Cache.valid(ready, not detailed))
		# Меш зависит только от генератора дорог и рельефа.
		assert(not ready.has_meta("world"))
		for key in ["road_mesh", "terrain"]:
			var signature: String = ready.get_meta(key)
			var file := "res://%s.gd" % key
			if FileAccess.file_exists(file):
				assert(signature == FileAccess.get_sha256(file))
				ready.set_meta(key, "0".repeat(64))
				assert(not Cache.valid(ready, detailed))
			ready.remove_meta(key)
			assert(not Cache.valid(ready, detailed))
			ready.set_meta(key, signature)
			assert(Cache.valid(ready, detailed))
		ready.set_meta("vertices", 1)
		assert(not Cache.valid(ready, detailed))
	else:
		assert(not OS.get_cmdline_user_args().has("--expect-grid"))
	return actual

# Проверяем середину и обе кромки асфальта вдоль каждой секции.
func _check_strip(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v in [0.25, 0.5, 0.75]:
		for u in [0.15, 0.5, 0.85]:
			var p: Vector3 = a + (b - a) * u + (c - b) * v if v < u else a + (d - a) * v + (c - d) * u
			assert(p.y >= Terrain.surface(p.x, p.z))
