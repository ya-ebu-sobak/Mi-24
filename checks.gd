extends SceneTree

const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var w := World.new()
	root.add_child(w)
	w.set_process(false)
	var tmp := FileAccess.create_temp(FileAccess.READ_WRITE, "split", "hgt")
	assert(tmp and tmp.store_8(1))
	tmp.flush()
	assert(not w.build(tmp.get_path()))
	assert(w._hs.is_empty() and w.get_child_count() == 0)
	assert(w.build())
	assert(w._hs.size() == (Terrain.GRID_N + 1) * (Terrain.GRID_N + 1))
	# Сравниваем со сглаживанием исходного примера на указанном файле N43E016.
	if FileAccess.get_sha256("res://N43E016.hgt") == "ed6f89472bcd1a7ac84ccdab64d4d331030c44bedb5e1f60fbf16c1bb80ef207":
		assert(hash(w._hs) == 4010805012)
	var eye := Vector2(-4800, -3200)
	w.stream(eye)
	_drain(w)
	await process_frame
	var center := w._stream_cell
	var expected := hash(w._chunks[center].mesh.surface_get_arrays(0))
	for key in w._chunks:
		for step in [Vector2i.RIGHT, Vector2i.DOWN]:
			if w._chunks.has(key + step):
				_seam(w, key, step)
	var far := Vector2(23900, 23900)
	w.stream(far)
	var corner := World.CHUNKS - 1
	assert(not w._build_chunk(corner, corner, 0))
	assert(w._row == 1)
	w.stream(eye)
	_drain(w)
	await process_frame
	assert(hash(w._chunks[center].mesh.surface_get_arrays(0)) == expected)
	assert(not w._chunks.has(Vector2i(corner, corner)))
	assert(w._pending == Vector2i(-1, -1))
	print("SPLIT_CHECKS_OK")
	quit()

func _drain(w: World) -> void:
	for i in 500:
		if w._chunk_queue.is_empty():
			return
		w._process(0.016)
	assert(false, "Очередь не опустела")

func _seam(w: World, key: Vector2i, step: Vector2i) -> void:
	var a = w._chunks[key].mesh.surface_get_arrays(0)
	var b = w._chunks[key + step].mesh.surface_get_arrays(0)
	var cells := Terrain.GRID_N / World.CHUNKS
	var width := cells + 1
	assert(a[Mesh.ARRAY_VERTEX].size() == width * width)
	assert(a[Mesh.ARRAY_INDEX].size() == 6 * cells * cells)
	assert(a[Mesh.ARRAY_INDEX] == b[Mesh.ARRAY_INDEX])
	for j in width:
		var start := j if step.x else j * width
		var end := start + (cells * width if step.x else cells)
		assert(a[Mesh.ARRAY_VERTEX][end].is_equal_approx(b[Mesh.ARRAY_VERTEX][start]))
		assert(a[Mesh.ARRAY_NORMAL][end] == b[Mesh.ARRAY_NORMAL][start])
		assert(a[Mesh.ARRAY_COLOR][end] == b[Mesh.ARRAY_COLOR][start])
