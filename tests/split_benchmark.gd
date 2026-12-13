extends SceneTree

# Одинаковый маршрут при любом FPS. За кадр проходим максимум обычного обзора.
const Preview = preload("res://split/preview.gd")
const Scenery = preload("res://scenery.gd")
const FRAMES := 260

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Нужен графический режим / Run without --headless")
		quit(2)
		return
	var path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--split-preview="):
			path = arg.trim_prefix("--split-preview=")
	var preview := Preview.new()
	root.add_child(preview)
	preview.set_process(false)
	preview.set_process_unhandled_key_input(false)
	var start := Time.get_ticks_usec()
	preview.start(path)
	while preview.preparing():
		await process_frame
		preview.poll_loading()
		if Time.get_ticks_usec() - start > 60000000:
			quit(1)
			return
	if not preview.loaded:
		printerr("Укажите файл / Supply --split-preview=N43E016.hgt")
		quit(2)
		return
	var world := preview.world
	while not world.view_ready():
		await process_frame
		if Time.get_ticks_usec() - start > 60000000:
			printerr("Превышено время загрузки / Loading timed out")
			quit(1)
			return
	preview.curtain.hide()
	preview.status.text = "Сплит / Split     ·     Замер / Benchmark"
	await RenderingServer.frame_post_draw
	var load_ms := (Time.get_ticks_usec() - start) / 1000.0
	for i in 20:
		await RenderingServer.frame_post_draw
	var samples := PackedInt64Array()
	var peak := 0
	var misses := 0
	var edge_misses := 0
	# Дальние углы кадра на уровне моря. Пересчитывать каждый кадр не нужно.
	var ray := preview.camera.project_ray_normal(Vector2(root.get_visible_rect().size.x, 0))
	var far_corner := Vector2(absf(ray.x), ray.z) * (-2901.0 / ray.y)
	var cell := world.Terrain.SIZE / world.CHUNKS
	var previous := Time.get_ticks_usec()
	for frame in FRAMES:
		await process_frame
		preview._move(Vector2(80, 0))
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		samples.append(now - previous)
		previous = now
		peak = maxi(peak, world._chunks.size())
		if not world._chunks.has(world._stream_cell):
			misses += 1
		# Проверяем весь прямоугольник между камерой и дальними углами.
		var grid := preview.point + Vector2.ONE * (world.Terrain.SIZE * 0.5)
		var left := Vector2i((grid + Vector2(-far_corner.x, far_corner.y)) / cell)
		var right := int((grid.x + far_corner.x) / cell)
		var gap := false
		for x in range(left.x, right + 1):
			for z in range(left.y, world._stream_cell.y + 1):
				if not world._chunks.has(Vector2i(x, z)):
					gap = true
		if gap:
			edge_misses += 1
	samples.sort()
	print("scale=%.2f msaa=%d peak_bytes=%d" % [
		root.scaling_3d_scale, root.msaa_3d, OS.get_static_memory_peak_usage()])
	print("SPLIT_BENCH GPU=%s size=%s clouds=%s water=%s" % [
		RenderingServer.get_video_adapter_name(), root.size, Scenery.enabled("clouds"), Scenery.enabled("water")])
	print("frames=%d load_ms=%.1f p50_ms=%.2f p95_ms=%.2f max_ms=%.2f peak_chunks=%d misses=%d view_misses=%d" % [
		FRAMES, load_ms, samples[FRAMES / 2] / 1000.0, samples[ceili(FRAMES * 0.95) - 1] / 1000.0,
		samples[-1] / 1000.0, peak, misses, edge_misses])
	var diameter := 2 * (world.STREAM_RADIUS + 1) + 1
	quit(1 if misses or edge_misses or peak > diameter * diameter or preview.point.x != preview.LIMIT else 0)
