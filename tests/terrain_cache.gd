extends SceneTree

const World = preload("res://world.gd")
const Grid = preload("res://height_grid.gd")
const TerrainMesh = preload("res://terrain_mesh.gd")
const Cache = preload("res://terrain_cache.gd")
const LIMIT := 0x7fffffffffffffff

func _initialize() -> void:
	var hs := Grid.read()
	var files := Cache.read(hs)
	if files.is_empty() and not OS.get_cmdline_user_args().has("--expect-grid"):
		await _check_world(12345, false)
		print("TERRAIN_CACHE_OK")
		quit()
		return
	assert(files.size() == World.CHUNKS * World.CHUNKS)
	_check_index(hs, files)
	# Сверяем все массивы, включая индексы, цвета, нормали и общие границы.
	var builder := TerrainMesh.new()
	for x in World.CHUNKS:
		for z in World.CHUNKS:
			var key := Vector2i(x, z)
			var baked := Cache.load_mesh(key, files[key])
			assert(baked and not ResourceLoader.has_cached(Cache.path(key)))
			assert(builder.fill(hs, key, 0, LIMIT) == TerrainMesh.CELLS + 1)
			assert(baked.surface_get_arrays(0) == builder.commit().surface_get_arrays(0))
	for seed_value in [12345, 910]:
		await _check_world(seed_value)
	await _cancel(hs, files)
	print("TERRAIN_CACHE_OK")
	quit()

func _check_index(hs: PackedFloat32Array, files: Dictionary) -> void:
	var index := ResourceLoader.load(Cache.INDEX, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
	assert(Cache.unpack(null, hs).is_empty())
	var grid: String = index.get_meta("grid")
	for bad in [42, Color.WHITE, Vector2i.ZERO, [], {}, ""]:
		index.set_meta("grid", bad)
		assert(Cache.unpack(index, hs).is_empty())
	index.set_meta("grid", grid)
	var wrong_keys: Dictionary[String, String] = {"0_0": files[Vector2i.ZERO]}
	for bad in [wrong_keys, 42, [], {}]:
		index.set_meta("files", bad)
		assert(Cache.unpack(index, hs).is_empty())
	index.set_meta("files", files)
	var mesh := Cache.load_mesh(Vector2i.ZERO, files[Vector2i.ZERO])
	assert(mesh and Cache.valid_mesh(mesh, Vector2i.ZERO))
	for bad in [42, "bad", Color.WHITE, Vector2.ZERO, Vector2i.RIGHT]:
		mesh.set_meta("cell", bad)
		assert(not Cache.valid_mesh(mesh, Vector2i.ZERO))
	mesh.remove_meta("cell")
	assert(not Cache.valid_mesh(mesh, Vector2i.ZERO))
	for source in Cache.SOURCES:
		var original = index.get_meta(source)
		index.remove_meta(source)
		assert(Cache.unpack(index, hs).is_empty())
		if FileAccess.file_exists("res://%s.gd" % source):
			index.set_meta(source, "0".repeat(64))
			assert(Cache.unpack(index, hs).is_empty())
		index.set_meta(source, original)
	assert(Cache.unpack(index, hs) == files)
	var changed := hs.duplicate()
	changed[0] += 0.25
	assert(Cache.unpack(index, changed).is_empty())
	assert(not Cache.load_mesh(Vector2i(-1, -1), files[Vector2i.ZERO]))
	assert(not Cache.load_mesh(Vector2i.ZERO, files[Vector2i.RIGHT]))
	assert(not Cache.load_mesh(Vector2i.ZERO, 0))

# Неисправный участок и пропуск в списке не отключают остальную сетку.
func _check_world(seed_value: int, baked := true) -> void:
	var world := World.new()
	world.build(seed_value)
	var state := world.rng.state
	assert(world._tiles.is_empty() == not baked)
	world._tiles.erase(Vector2i.ZERO)
	world._tiles[Vector2i.RIGHT] = "0".repeat(64)
	world._chunk_queue = [Vector2i.ZERO, Vector2i.RIGHT, Vector2i(2, 0)]
	# Для сравнения ждём именно готовые файлы. В игре, пока рабочий
	# поток занят, камера может сменить участок.
	while world.is_streaming():
		world._process(0.016)
		while world._batch and not world._batch.ready():
			await process_frame
	var builder := TerrainMesh.new()
	for i in 3:
		var key := Vector2i(i, 0)
		var node: MeshInstance3D = world._chunks[key]
		assert(node.material_override == world._tm)
		assert(node.mesh.has_meta("cell") == (baked and i == 2))
		builder.fill(world._hs, key, 0, LIMIT)
		assert(node.mesh.surface_get_arrays(0) == builder.commit().surface_get_arrays(0))
	assert(world.rng.state == state)
	var ref: WeakRef = weakref(world._chunks[Vector2i(2, 0)].mesh)
	world.free()
	assert(not ref.get_ref())

# Смена района и закрытие мира во время чтения не удерживают задание.
func _cancel(hs: PackedFloat32Array, files: Dictionary) -> void:
	var world := World.new()
	world._hs = hs
	world._tiles = files
	world.stream(Vector2(-11000, -11000))
	world._process(0.016)
	assert(world._batch and world._chunks.is_empty())
	var ref: WeakRef = weakref(world._batch)
	world.stream(Vector2(11000, 11000))
	world.free()
	# До завершения отменённого чтения не запускаем второй поток.
	var next := World.new()
	next._hs = hs
	next._tiles = files
	next.stream(Vector2(11000, 11000))
	next._process(0.016)
	if DisplayServer.get_name() == "headless":
		assert(not ref.get_ref() and not World.TerrainBatch.busy)
		assert(next._batch and next._batch.ready())
		assert(next._batch.meshes.size() == World.TerrainBatch.COUNT)
	else:
		assert(not next._batch)
	next.free()
	while ref.get_ref():
		await process_frame
	assert(not World.TerrainBatch.busy)
