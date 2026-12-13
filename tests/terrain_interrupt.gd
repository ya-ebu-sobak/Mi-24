extends SceneTree

const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := World.new()
	root.add_child(world)
	world.set_process(false)
	world.build(12345)
	_check_tree_bases()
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
func _check_foundations(world: World) -> void:
	var placed := 0
	var houses := world.building_boxes.slice(-70)
	assert(houses.size() == 70)
	for house in houses:
		var center: Vector3 = house[0]
		var half: Vector3 = house[1]
		var floor_y := center.y - half.y
		var bottom := World._foundation_bottom(Vector2(center.x, center.z), Vector2(half.x, half.z))
		if bottom < floor_y:
			placed += 1
		for x in 17:
			for z in 17:
				var ground := Terrain.surface(center.x + (x / 8.0 - 1) * half.x, center.z + (z / 8.0 - 1) * half.z)
				assert(minf(bottom, floor_y) < ground and ground < center.y + half.y)
	var bases := world.get_node("Foundations") as MultiMeshInstance3D
	assert(bases.multimesh.instance_count == placed and placed > 0 and placed < 70)
	print("Проверено домов 70, цоколей %d" % placed)
