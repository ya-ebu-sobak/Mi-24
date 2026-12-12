extends SceneTree

# godot --headless --fixed-fps 60 -s stress.gd
const World = preload("res://world.gd")
const Terrain = preload("res://terrain.gd")
const EDGE := Terrain.SIZE / 2.0
const STEP := 100.0
# Радиус подгрузки плюс один ряд, который остаётся в памяти при разворотах.
const SIDE := 2 * (World.STREAM_RADIUS + 1) + 1

var world := World.new()
var fixed_nodes := 0
var point := Vector2.ZERO
var peak := 0
var resident := 0
var misses := 0
var frames := 0
var visited := {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.add_child(world)
	world.set_process(false)
	if not world.build():
		quit(2)
		return
	fixed_nodes = world.get_child_count()
	world.stream(point)
	if not await _settle():
		quit(1)
		return

	var nw := Vector2(-EDGE, -EDGE)
	var se := Vector2(EDGE, EDGE)
	var ne := Vector2(EDGE, -EDGE)
	var sw := Vector2(-EDGE, EDGE)
	# Оба направления диагонали, затем повороты на самой границе карты.
	if not await _route("diagonal", [nw, se, nw], World.CHUNKS):
		quit(1)
		return
	if not await _route("corners", [ne, se, sw, nw], 4 * (World.CHUNKS - 1)):
		quit(1)
		return
	# Разворачиваемся сразу после смены ячейки, пока очередь ещё не пуста.
	var turns := [Vector2(-50, -50)]
	for i in 12:
		turns.append(Vector2(50, -50))
		turns.append(Vector2(-50, -50))
	turns.append(Vector2(EDGE, -50))
	turns.append(Vector2(-EDGE, -50))
	if not await _route("reverse", turns, World.CHUNKS):
		quit(1)
		return
	print("STRESS_OK")
	quit()

func _route(label: String, path: Array, minimum: int) -> bool:
	peak = 0
	resident = 0
	frames = 0
	misses = 0
	visited.clear()
	for target: Vector2 in path:
		var start := point
		var count := ceili(start.distance_to(target) / STEP)
		for i in range(1, count + 1):
			await process_frame
			point = start.lerp(target, float(i) / count)
			if not _step():
				return false
	if not await _settle():
		return false
	print("PATH %s frames=%d visited=%d misses=%d active_peak=%d resident_peak=%d" % [
		label, frames, visited.size(), misses, peak, resident])
	if misses > 0 or visited.size() < minimum:
		push_error("Участок под камерой отсутствует или маршрут пройден не полностью")
		return false
	return true

func _step() -> bool:
	# Сначала проверяем освобождение узлов, отложенное с прошлого кадра.
	if world.get_child_count() - fixed_nodes != world._chunks.size():
		push_error("Остались узлы выгруженных участков")
		return false
	world.stream(point)
	world._process(0.016)
	frames += 1
	peak = maxi(peak, world._chunks.size())
	resident = maxi(resident, world.get_child_count() - fixed_nodes)
	var cell := Vector2i(floori((point.x + EDGE) * World.CHUNKS / Terrain.SIZE),
			floori((point.y + EDGE) * World.CHUNKS / Terrain.SIZE))
	cell = cell.clampi(0, World.CHUNKS - 1)
	visited[cell] = true
	if not world._chunks.has(cell) or world._stream_cell != cell or world._chunks[cell].is_queued_for_deletion():
		misses += 1
	if peak > SIDE * SIDE:
		push_error("Превышен предел активных участков")
		return false
	return true

func _settle() -> bool:
	for i in 1000:
		await process_frame
		if world._chunk_queue.is_empty():
			return true
		if not _step():
			return false
	push_error("Очередь подгрузки не опустела")
	return false
