extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)

func _run() -> void:
	_check_seabed()
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var preview = game.get_child(0)
	assert(game.sim == null and game.campaign == null)
	# Верхний угол кадра не должен выходить за запас загруженного рельефа.
	var original := root.size
	for width in [3840, 5120, 1920]:
		root.size = Vector2i(width, 1080)
		await process_frame
		var frame := root.get_visible_rect().size
		assert(absf(frame.x - frame.y * width / 1080.0) < 1.0)
		var ray: Vector3 = preview.camera.project_local_ray_normal(Vector2(frame.x, 0))
		ray = ray.rotated(Vector3.RIGHT, -atan2(2900.0, 3400.0))
		assert(absf(ray.x * 2901.0 / ray.y) < 8000.0)
		if width == 1920:
			assert(is_equal_approx(preview.camera.fov, 39.0))
	root.size = original
	# Одна точка острова и одна точка воды в окружении суши.
	for island in [true, false]:
		var grid := PackedFloat32Array()
		grid.resize(25)
		grid.fill(-7.0 if island else 9.0)
		grid[12] = 2.0 if island else -7.0
		preview.world._smooth_coast(grid, 4)
		assert((grid[12] > preview.Terrain.WATER_LEVEL) == island)
	if OS.get_cmdline_user_args().has("--expect-split"):
		assert(preview.loaded)
		for i in 500:
			await process_frame
			if preview.ready_to_move:
				break
		assert(preview.ready_to_move and preview.running)
		assert(preview.world._chunks.has(preview.world._stream_cell))
		_key(KEY_SPACE)
		var point: Vector2 = preview.point
		await process_frame
		assert(not preview.running and preview.point == point)
		_key(KEY_SPACE)
		await process_frame
		assert(preview.running and preview.point.x > point.x)
		preview._move(Vector2(100000, -100000))
		assert(preview.point == Vector2(preview.LIMIT, -preview.LIMIT))
		for i in 500:
			await process_frame
			if preview.world._chunk_queue.is_empty():
				break
		assert(preview.world._chunk_queue.is_empty() and not preview.curtain.visible)
		_key(KEY_HOME)
		assert(preview.point == preview.START and preview.curtain.visible and not preview.running)
		for i in 500:
			await process_frame
			if preview.ready_to_move:
				break
		assert(preview.running and not preview.curtain.visible)
		assert(preview.world._chunks.has(preview.world._stream_cell))
	else:
		assert(not preview.loaded and preview.world._chunks.is_empty())
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	assert(not is_instance_valid(preview))
	assert(game.menu.visible and not game.started and game.campaign == null)
	assert(game.can_process())
	print("SPLIT_PREVIEW_OK")
	quit()

func _check_seabed() -> void:
	var world := preload("res://split/world.gd").new()
	var stride := world.Terrain.GRID_N + 1
	var cells := world.Terrain.GRID_N / world.CHUNKS
	world._hs.resize(stride * stride)
	world._hs.fill(world.SEA_FLOOR)
	world._hs[(cells / 2) * stride + cells / 2] = 1.0
	# Прерываем построение островка и переходим на полностью морской участок.
	assert(not world._build_chunk(0, 0, 0))
	assert(world._build_chunk(2, 0, Time.get_ticks_usec() + 1000000))
	var sea := Vector2i(2, 0)
	assert(world._chunks.has(sea) and world._chunks[sea] == null)
	assert(world._build_chunk(0, 0, Time.get_ticks_usec() + 1000000))
	assert(world._chunks[Vector2i.ZERO].mesh.get_aabb().end.y == 1.0)
	world._hs[cells * stride + cells] = 2.0
	assert(not world._flat_seabed(1, 1, cells))
	assert(not world._flat_seabed(0, 1, cells))
	world.stream(Vector2(20000, 20000))
	assert(not world._chunks.has(sea))
	world.free()
