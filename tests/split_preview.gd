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
	_check_stream_window()
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var preview = game.get_child(0)
	assert(game.sim == null and game.campaign == null and game.traffic == null)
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
		preview._task._smooth_coast(grid, 4)
		assert((grid[12] > preview.Terrain.WATER_LEVEL) == island)
	var until := Time.get_ticks_msec() + 30000
	while preview.preparing() and Time.get_ticks_msec() < until:
		await process_frame
		# На сервере без отрисовки кадры с --fixed-fps проходят быстрее рабочего потока.
		if preview.preparing():
			OS.delay_msec(20)
	assert(not preview.preparing())
	if OS.get_cmdline_user_args().has("--expect-split"):
		# Прерываем второй экземпляр прямо во время обработки настоящей плитки.
		var extra := preload("res://split/preview.gd").new()
		root.add_child(extra)
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--split-preview="):
				extra.start(arg.trim_prefix("--split-preview="))
		var wait_until := Time.get_ticks_msec() + 7000
		while extra._task.progress() < 10 and Time.get_ticks_msec() < wait_until:
			OS.delay_msec(5)
			await process_frame
		assert(extra.preparing() and extra.curtain.visible and not extra.loaded)
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		extra._unhandled_key_input(escape)
		root.remove_child(extra)
		assert(not extra.preparing() and extra.world._hs.is_empty())
		extra.free()
		assert(hash(preview.world._hs) == 2979803343, "Изменились высоты или береговая линия")
		assert(preview.loaded)
		_check_scenery(preview.world)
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
		if OS.get_cmdline_user_args().has("--turns"):
			await _turns(preview)
	else:
		assert(not preview.loaded and preview.world._chunks.is_empty())
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	assert(not is_instance_valid(preview))
	assert(game.menu.visible and not game.started and game.campaign == null)
	assert(game.can_process() and game.traffic.get_parent() == game)
	print("SPLIT_PREVIEW_OK")
	quit()

func _check_scenery(world) -> void:
	# На карте высот не должно быть вымышленных гор за морем.
	assert(not world.has_node("Foothills"))
	var sea: ShaderMaterial
	for node in world.get_children():
		if node is MeshInstance3D and node.mesh is PlaneMesh:
			assert(is_equal_approx(node.position.y, world.Terrain.WATER_LEVEL))
			sea = node.mesh.material
	assert(sea != null)
	var land: ShaderMaterial = world._tm
	assert(sea.get_shader_parameter("clear_sky") == (not world.Scenery.enabled("clouds")))
	for pair in [[land, "ground"], [sea, "water"]]:
		var mat: ShaderMaterial = pair[0]
		var detail: bool = world.Scenery.enabled(pair[1])
		assert(mat.get_shader_parameter("simple") == (not detail))
		assert((mat.get_shader_parameter("elevations") != null) == detail)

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

# Сборка прерывается на краях карты. После разворота крайние точки кадра
# должны остаться в кэше и до тех пор, пока новые участки ещё в очереди.
func _check_stream_window() -> void:
	var world := preload("res://split/world.gd").new()
	var n := world.Terrain.GRID_N
	world._hs.resize((n + 1) * (n + 1))
	world._hs.fill(world.SEA_FLOOR)
	var cells := n / world.CHUNKS
	var mid := (6 * cells + cells / 2) * (n + 1) + 6 * cells + cells / 2
	world._hs[mid] = 5.0
	var cell := world.Terrain.SIZE / world.CHUNKS
	var middle := Vector2i(6, 6)
	var digest := 0
	assert(not world.view_ready())
	for point in [Vector2(1500, 1500), Vector2(16000, -16000), Vector2(-16000, 16000), Vector2(1500, 1500)]:
		world.stream(point)
		assert(not world.view_ready())
		# Резерв не блокирует первый видимый кадр.
		while not world.view_ready():
			var key: Vector2i = world._chunk_queue.pop_front()
			assert(world._build_chunk(key.x, key.y, Time.get_ticks_usec() + 1000000))
		if point.x == 1500:
			assert(not world._chunk_queue.is_empty())
		for step in 100:
			if world._chunk_queue.is_empty():
				break
			world._process(0.016)
		assert(world._chunk_queue.is_empty() and world.view_ready())
		if point.x != 1500:
			assert(not world._chunks.has(middle))
			continue
		var mesh: Mesh = world._chunks[middle].mesh
		assert(mesh.get_aabb().end.y == 5.0)
		var checksum := hash(mesh.surface_get_arrays(0))
		assert(digest == 0 or checksum == digest)
		digest = checksum
		# Быстрые развороты через границу, без одного шага сборки между ними.
		for x in [-480, 480, -480, 480]:
			var p := Vector2(x, -1120)
			world.stream(p)
			var queue := world._chunk_queue.duplicate()
			world.stream(p)
			assert(world._chunk_queue == queue)
			for corner in [Vector2(-7800, -7100), Vector2(7800, -7100), Vector2.ZERO]:
				var key := Vector2i((p + corner + Vector2.ONE * (world.Terrain.SIZE * 0.5)) / cell)
				assert(world._chunks.has(key))
			var diameter := 2 * (world.STREAM_RADIUS + 1) + 1
			assert(world._chunks.size() <= diameter * diameter)
	world.free()


# На настоящем рельефе проверяем углы, диагональ и движение вдоль границ.
# Время отрисовки здесь не измеряется. Шаг равен максимальному шагу обзора.
func _turns(preview) -> void:
	preview.set_process(false)
	var world = preview.world
	world.set_process(false)
	var edge: float = preview.LIMIT
	var cell: float = world.Terrain.SIZE / world.CHUNKS
	for width in [1920, 3840, 5120]:
		root.size = Vector2i(width, 1080)
		await process_frame
		var offsets: Array[Vector2] = []
		for x in 15:
			for y in 9:
				var pixel := root.get_visible_rect().size * Vector2(x / 14.0, y / 8.0)
				var ray: Vector3 = preview.camera.project_ray_normal(pixel)
				offsets.append(Vector2(ray.x, ray.z) * (-2901.0 / ray.y))
		var start := Vector2(-edge, edge)
		preview._move(start - preview.point)
		while not world.view_ready():
			world._process(0.01)
		var frames := 0
		var peak := 0
		for dest: Vector2 in [Vector2(edge, edge), Vector2(edge, -edge), -Vector2.ONE * edge, Vector2.ONE * edge, start]:
			while preview.point.distance_to(dest) > 0.01:
				preview._move((dest - preview.point).limit_length(80))
				world._process(0.01)
				frames += 1
				peak = maxi(peak, world._chunks.size())
				var grid: Vector2 = preview.point + Vector2.ONE * (world.Terrain.SIZE * 0.5)
				for offset in offsets:
					assert(world._chunks.has(Vector2i((grid + offset) / cell)), "Пропуск при ширине %d в точке %s" % [width, preview.point])
				# Разрешаем движку удалить выгруженные сетки.
				if frames % 120 == 0:
					await process_frame
		print("Ширина %d, кадров %d, максимум участков %d" % [width, frames, peak])
