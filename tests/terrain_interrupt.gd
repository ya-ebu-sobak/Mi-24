extends SceneTree

const World = preload("res://world.gd")
const Houses = preload("res://assets/scenery/houses.gd")
const Terrain = preload("res://terrain.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := World.new()
	root.add_child(world)
	world.set_process(false)
	world.build(12345)
	if world._tm is ShaderMaterial:
		var map: Texture2D = world._tm.get_shader_parameter("contacts")
		assert(map and map.get_width() == World.Scenery.CONTACT_SIDE)
		assert(map.get_height() >= World.Scenery.CONTACT_SIDE)
	else:
		assert(not ResourceLoader.has_cached("res://assets/scenery/needle.png"))
	_check_tree_bases()
	_check_roadside(world)
	_check_foundations(world)
	var edge := Terrain.SIZE * 0.49
	var origin := Vector2(-edge, -edge)
	var far := Vector2(edge, edge)
	world.stream(origin)
	_drain(world)
	_check_border(world, Vector2i.RIGHT)
	_check_border(world, Vector2i.DOWN)
	var expected := _digest(world, Vector2i.ONE)
	# Истёкший бюджет останавливает построение после первой строки.
	world.stream(far)
	assert(not world._chunks.has(Vector2i.ONE))
	var last := World.CHUNKS - 1
	assert(not world._build_chunk(last, last, 0))
	assert(world._row == 1)
	world.stream(Vector2(-1, 0))
	world.stream(Vector2(1, 0))
	assert(world._chunk_queue.front() == Vector2i(World.CHUNKS / 2, World.CHUNKS / 2))
	world.stream(origin)
	_drain(world)
	assert(_digest(world, Vector2i.ONE) == expected)
	_check_border(world, Vector2i.RIGHT)
	_check_border(world, Vector2i.DOWN)
	assert(not world._chunks.has(Vector2i(last, last)))
	assert(world._pending == Vector2i(-1, -1))
	world.queue_free()
	await process_frame
	print("INTERRUPT_OK")
	quit()

func _drain(world: World) -> void:
	for i in 1000:
		if world._chunk_queue.is_empty():
			return
		world._process(0.016)
	assert(false, "Очередь рельефа не опустела")

func _digest(world: World, key: Vector2i) -> int:
	return hash(world._chunks[key].mesh.surface_get_arrays(0))

# Соседи участка (1, 1) по осям X и Z. Обе границы пересекают берег.
func _check_border(world: World, direction: Vector2i) -> void:
	var a = world._chunks[Vector2i.ONE - direction].mesh.surface_get_arrays(0)
	var b = world._chunks[Vector2i.ONE].mesh.surface_get_arrays(0)
	var cells := Terrain.GRID_N / World.CHUNKS
	var width := cells + 1
	assert(a[Mesh.ARRAY_VERTEX].size() == width * width)
	assert(a[Mesh.ARRAY_INDEX].size() == 6 * cells * cells)
	assert(a[Mesh.ARRAY_INDEX] == b[Mesh.ARRAY_INDEX])
	for row in cells:
		var start := row * cells * 6
		var k := row * width
		assert(a[Mesh.ARRAY_INDEX].slice(start, start + 6) == PackedInt32Array([
			k, k + width, k + 1, k + width, k + width + 1, k + 1]))
	var along := 1 if direction.x else width
	var across := width if direction.x else 1
	assert(b[Mesh.ARRAY_VERTEX][0].y < Terrain.WATER_LEVEL)
	assert(b[Mesh.ARRAY_VERTEX][cells * along].y > Terrain.WATER_LEVEL)
	for j in range(0, width * along, along):
		var k := cells * across + j
		assert(a[Mesh.ARRAY_VERTEX][k].is_equal_approx(b[Mesh.ARRAY_VERTEX][j]))
		assert(a[Mesh.ARRAY_NORMAL][k] == b[Mesh.ARRAY_NORMAL][j])
		assert(a[Mesh.ARRAY_COLOR][k] == b[Mesh.ARRAY_COLOR][j])

# При seed 12345 первое дерево висело на 4 м выше сетки, второе уходило в землю на 3,6 м.
func _check_tree_bases() -> void:
	for p: Vector2 in [Vector2(-3330.055, -510.5012), Vector2(-1458.983, -4037.835)]:
		for scale_factor in [0.7, 1.7]:
			var placement := World._tree_transform(p, scale_factor, 9.0)
			var base := placement * Vector3(0, -4.5, 0)
			assert(base.distance_to(Vector3(p.x, Terrain.surface(p.x, p.y), p.y)) < 0.001)

# В безоконном режиме MultiMesh возвращает единичное преобразование.
# Проверяем реальные координаты, сохранённые при расстановке всех домов.
# В headless нельзя читать итоговые позиции деревьев из MultiMesh.
# Проверяем размещение по тем же входным данным, что в обычной сцене.
func _check_roadside(world: World) -> void:
	var before := world.rng.state
	var home := Vector2(2275.296, -2364.746)
	var pine := Vector2(2989.739, -2128.378)
	for sample: Vector4 in [Vector4(home.x, home.y, 14.8, 120.0), Vector4(pine.x, pine.y, 3.2, 90.0)]:
		var p := Vector2(sample.x, sample.y)
		assert(Terrain.is_road(p.x, p.y, Terrain.ROAD_HALF))
		var q := world._beside_road(p, sample.z, sample.w)
		assert(q != p and not Terrain.is_road(q.x, q.y, sample.z + Terrain.ROAD_HALF))
		assert(q == world._beside_road(q, sample.z, sample.w))
		assert(q == world._beside_road(p, sample.z, sample.w))
		assert(q.distance_to(p) < 50.0 and q.length() >= sample.w)
	assert(before == world.rng.state)

func _check_foundations(world: World) -> void:
	var placed := 0
	var houses := world.building_boxes.slice(-70)
	var heights: Array[float] = []
	assert(houses.size() == 70)
	for house in houses:
		var center: Vector3 = house[0]
		var half: Vector3 = house[1]
		assert(not Terrain.is_road(center.x, center.z, Terrain.ROAD_HALF + Vector2(half.x, half.z).length()))
		var floor_y := center.y - half.y
		var bounds := World._foundation_range(Vector2(center.x, center.z), Vector2(half.x, half.z))
		var bottom := bounds[0]
		heights.append(bounds[1])
		if bottom < floor_y:
			placed += 1
		for x in 17:
			for z in 17:
				var ground := Terrain.surface(center.x + (x / 8.0 - 1) * half.x, center.z + (z / 8.0 - 1) * half.z)
				assert(minf(bottom, floor_y) < ground and ground < center.y + half.y)
				assert(ground <= bounds[1] + 0.001)
	var bases := world.get_node("Foundations") as MultiMeshInstance3D
	assert(bases.multimesh.instance_count == placed and placed > 0 and placed < 70)
	_check_facades(world, houses, bases, heights)
	print("Проверено домов 70, цоколей %d" % placed)

func _check_facades(world: World, houses: Array, bases: MultiMeshInstance3D, heights: Array[float]) -> void:
	var homes: MultiMeshInstance3D
	for node in world.get_children():
		if node is MultiMeshInstance3D and node != bases and node.multimesh.instance_count == houses.size():
			homes = node
	assert(homes and bases.multimesh.mesh is BoxMesh)
	var simple := not world._tm is ShaderMaterial or OS.get_cmdline_user_args().has("--simple-buildings")
	assert(homes.multimesh.use_custom_data == not simple)
	assert(bases.multimesh.use_custom_data == not simple and bases.multimesh.use_colors == not simple)
	if simple:
		assert(homes.multimesh.mesh is BoxMesh)
		assert(homes.material_override is StandardMaterial3D and bases.material_override is StandardMaterial3D)
		assert(not ResourceLoader.has_cached(Houses.ATLAS) and not ResourceLoader.has_cached(Houses.SHADER))
		return
	var mesh := homes.multimesh.mesh
	assert(mesh is ArrayMesh and mesh.get_surface_count() == 1)
	assert(mesh.get_aabb() == AABB(Vector3.ONE * -0.5, Vector3.ONE))
	var faces := mesh.get_faces()
	assert(faces.size() == 16 * 3)
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		assert(a.dot((faces[i + 1] - a).cross(faces[i + 2] - a)) < 0.0)
	var finish := homes.material_override as ShaderMaterial
	assert(finish and finish == bases.material_override)
	assert(finish.get_shader_parameter("profile").get_size() == Vector2(8, 280))
	assert(finish.get_shader_parameter("facade").resource_path == Houses.ATLAS)
	# Ещё три дома на крутых склонах (429 и 246) и у воды (175).
	houses = houses + [
		[Vector3(2250.21, 81.60351, 2736.004), Vector3(6.772679, 4.508668, 6.202979)],
		[Vector3(-840.6487, 6.491359, 1189.027), Vector3(10.85571, 6.302967, 6.404026)],
		[Vector3(-2335.475, 16.33538, -2662.962), Vector3(10.34166, 4.082951, 4.373544)],
	]
	var detail := Houses.new(houses.size())
	var flat := Houses.new(houses.size())
	var below := 0
	var pitched := 0
	var turned := 0
	for i in houses.size():
		var center: Vector3 = houses[i][0]
		var half: Vector3 = houses[i][1]
		var highest := heights[i] if i < heights.size() else World._foundation_range(
			Vector2(center.x, center.z), Vector2(half.x, half.z))[1]
		var data := detail.layout(i, center, half * 2, highest)
		var eaves := center.y + half.y + data.a
		var sill := eaves - data.r * data.g
		assert(data.r >= 2.2 and data.b == i * 4 and data.a <= 0.0)
		if data.a < 0.0:
			assert(eaves - highest >= 2.84)
			# При нулевом запасе под скат меняются этажи, но не вход.
			var plain := flat.layout(i, center, half * 2, center.y + half.y)
			assert(plain.a == 0.0 and absf(sill - (center.y + half.y - plain.r * plain.g)) < 0.001)
			pitched += 1
			if half.z > half.x:
				turned += 1
		if sill < center.y - half.y:
			below += 1
		var doors := 0
		for side in 4:
			var normal: Vector2 = Houses.NORMALS[side]
			var tangent := Vector2(normal.y, -normal.x)
			var span := Vector2(half.x, half.z)
			var middle := Vector2(center.x, center.z) + normal * span
			var width := absf(tangent.dot(span)) * 2
			var count := clampi(floori(width / 3.25 + 0.5), 3, 8)
			for col in count:
				var code := detail.profile.get_pixel(col, i * 4 + side).r8
				var at := middle + tangent * width * ((col + 0.5) / count - 0.5)
				var ground := Terrain.surface(at.x, at.y)
				if code == Houses.ENTRY:
					doors += 1
					if data.a < 0.0:
						assert(flat.profile.get_pixel(col, i * 4 + side).r8 == Houses.ENTRY)
					assert(ground >= Terrain.WATER_LEVEL and sill >= ground and sill - ground < 0.4)
				else:
					assert(code * 0.125 <= eaves - maxf(ground, Terrain.WATER_LEVEL) + 0.07)
		assert(doors == 1)
	# У части домов вход находится на фундаменте ниже основной коробки.
	assert(below > 0 and below < houses.size())
	assert(turned > 0 and turned < pitched and pitched < houses.size())
