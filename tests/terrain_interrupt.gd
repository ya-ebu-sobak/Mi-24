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
	var edge := Terrain.SIZE * 0.49
	var origin := Vector2(-edge, -edge)
	var far := Vector2(edge, edge)
	world.stream(origin)
	_drain(world)
	_check_border(world)
	var expected := _digest(world, Vector2i.ZERO)
	# Истёкший бюджет останавливает построение после первой строки.
	world.stream(far)
	var last := World.CHUNKS - 1
	assert(not world._build_chunk(last, last, 0))
	assert(world._row == 1)
	world.stream(Vector2(-1, 0))
	world.stream(Vector2(1, 0))
	assert(world._chunk_queue.front() == Vector2i(World.CHUNKS / 2, World.CHUNKS / 2))
	world.stream(origin)
	_drain(world)
	assert(_digest(world, Vector2i.ZERO) == expected)
	assert(not world._chunks.has(Vector2i(last, last)))
	assert(world._surface == null)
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

# На общей границе не должно быть разрыва высоты, освещения или цвета.
func _check_border(world: World) -> void:
	var a = world._chunks[Vector2i.ZERO].mesh.surface_get_arrays(0)
	var b = world._chunks[Vector2i.RIGHT].mesh.surface_get_arrays(0)
	var cells := Terrain.GRID_N / World.CHUNKS
	var width := cells + 1
	assert(a[Mesh.ARRAY_VERTEX].size() == width * width)
	assert(a[Mesh.ARRAY_INDEX].size() == 6 * cells * cells)
	for j in width:
		var k := cells * width + j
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
