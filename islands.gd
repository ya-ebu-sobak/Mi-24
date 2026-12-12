extends SceneTree

const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")
const START := Vector2(-22000, -3200)
const STEPS := 440
var world := World.new()
var observer := Camera3D.new()
var samples: Array[int] = []
var peak := 0
var peak_nodes := 0
var visited := {}
var misses := 0
var frames := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.add_child(world)
	# Ровно один шаг очереди на кадр, в том числе при первой загрузке.
	world.set_process(false)
	var start := Time.get_ticks_usec()
	if not world.build():
		quit(2)
		return
	var build_us := Time.get_ticks_usec() - start
	print("GRID %d samples=%d KiB=%d build_us=%d" % [
		hash(world._hs), world._hs.size(), world._hs.size() * 4 / 1024, build_us])
	root.add_child(observer)
	observer.near = 50
	observer.far = 12500
	observer.fov = 39
	var capture := OS.get_cmdline_user_args().has("--shots") and DisplayServer.get_name() != "headless"
	_step(START)
	while not world._chunk_queue.is_empty():
		await process_frame
		_step(START)
		if frames > 1000:
			_fail("Начальная очередь не опустела")
			return
	var warmup := frames
	for i in range(1, STEPS + 1):
		await process_frame
		var point := START + Vector2(100 * i, 0)
		_step(point)
		if not world._chunks.has(world._stream_cell):
			misses += 1
		if capture and i in [172, 220]:
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			if image.save_png("res://stream%d.png" % i) != OK:
				_fail("Ошибка записи снимка")
				return
	while not world._chunk_queue.is_empty():
		await process_frame
		_step(START + Vector2(100 * STEPS, 0))
		if frames > warmup + STEPS + 1000:
			_fail("Очередь в конце маршрута не опустела")
			return
	var total := 0
	var over := 0
	for value in samples:
		total += value
		if value > World.CHUNK_BUDGET_US:
			over += 1
	samples.sort()
	print("ROUTE warmup=%d frames=%d work_frames=%d visited=%d misses=%d active_peak=%d resident_peak=%d" % [
		warmup, frames, samples.size(), visited.size(), misses, peak, peak_nodes])
	print("MESH budget_us=%d cpu_us=%d median_us=%d p95_us=%d max_us=%d over=%d" % [
		World.CHUNK_BUDGET_US, total, samples[samples.size() / 2],
		samples[ceili(samples.size() * 0.95) - 1], samples.back(), over])
	if misses or visited.size() != World.CHUNKS or peak > 30 or peak_nodes > 30:
		_fail("Пропуск под камерой или превышен предел для прямого маршрута")
		return
	print("STREAM_OK")
	quit()

func _step(point: Vector2) -> void:
	observer.position = Vector3(point.x, 2900, point.y)
	observer.look_at(Vector3(point.x, 0, point.y - 3400))
	var start := Time.get_ticks_usec()
	world.stream(point)
	var work := not world._chunk_queue.is_empty()
	world._process(0.016)
	if work:
		samples.append(Time.get_ticks_usec() - start)
	frames += 1
	visited[world._stream_cell] = true
	peak = maxi(peak, world._chunks.size())
	# Не считаем небо, солнце и плоскость воды.
	peak_nodes = maxi(peak_nodes, world.get_child_count() - 3)

func _fail(message: String) -> void:
	push_error(message)
	quit(1)
