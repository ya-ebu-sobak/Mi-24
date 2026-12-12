extends SceneTree

# godot --headless -s tests/terrain_budget.gd
# Измеряем только обработку очереди на CPU, без ожидания следующего кадра.
const World = preload("res://world.gd")

func _initialize() -> void:
	var world := World.new()
	world.build(12345)
	for run in 3:
		world._chunk_queue.clear()
		for x in World.CHUNKS:
			for z in World.CHUNKS:
				world._chunk_queue.append(Vector2i(x, z))
		var samples := []
		var slow := 0
		while not world._chunk_queue.is_empty():
			var start := Time.get_ticks_usec()
			world._process(0.016)
			var duration := Time.get_ticks_usec() - start
			samples.append(duration)
			if duration > 7000:
				slow += 1
			if samples.size() > 10000:
				push_error("Очередь рельефа не опустела")
				world.free()
				quit(1)
				return
		var digest := 0
		for chunk in world._chunks.values():
			digest = hash([digest, chunk.mesh.surface_get_arrays(0)])
			chunk.free()
		world._chunks.clear()
		samples.sort()
		print("Серия %d: вызовов %d, дольше 7 мс %d, всего %d мкс, p95 %d мкс, максимум %d мкс, хеш %d" % [
			run + 1, samples.size(), slow, samples.reduce(func(acc, t): return acc + t, 0), samples[int(samples.size() * 0.95)], samples.max(), digest])
	world.free()
	quit()
