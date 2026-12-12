extends SceneTree

# Только рельеф и декорации. Запуск через tools/terrain_scale.sh.
const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var factor := int(OS.get_cmdline_user_args()[0])
	if Terrain.SIZE != 24000 * factor or Terrain.GRID_N != 420 * factor or World.CHUNKS != 6 * factor:
		push_error("Параметры сетки изменились. Обновите пример в tools/terrain_scale.sh")
		quit(1)
		return
	var world := World.new()
	root.add_child(world)
	world.set_process(false)
	var start := Time.get_ticks_msec()
	world.build(12345)
	var build_ms := Time.get_ticks_msec() - start
	var peak := 0
	var total := 0
	var cell := Terrain.SIZE / World.CHUNKS
	for i in World.CHUNKS:
		world.stream(Vector2((i + 0.5) * cell - Terrain.SIZE / 2, 0))
		while not world._chunk_queue.is_empty():
			var t := Time.get_ticks_usec()
			world._process(0)
			total += Time.get_ticks_usec() - t
		await process_frame
		peak = maxi(peak, world._chunks.size())
		if not world._chunks.has(Vector2i(i, World.CHUNKS / 2)):
			push_error("Пропущен центральный участок")
			quit(1)
			return
	print("Сторона %d км, подготовка %d мс, сетка %d КиБ, маршрут %d мс, максимум активных участков %d" % [
		Terrain.SIZE / 1000, build_ms, world._hs.size() * 4 / 1024, total / 1000, peak])
	print("SCALE_OK")
	quit()
