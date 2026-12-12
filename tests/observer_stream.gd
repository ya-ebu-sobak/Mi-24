extends SceneTree

# Наблюдатель улетает к противоположному краю карты и возвращается в кабину.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game._process(0.0)
	var initial: Vector2i = game.world._stream_cell
	var last: int = game.world.CHUNKS - 1
	var corner := Vector2i(last, last) if initial.x < 3 else Vector2i.ZERO
	game.view.set_seat(game.Roles.Seat.OBSERVER)
	game.view.obs_pos = Vector3(11000, 500, 11000) if corner.x else Vector3(-11000, 500, -11000)
	game._process(0.0)
	assert(game.world._stream_cell == corner)
	assert(game.world._chunk_queue.front() == corner)
	game.view.set_seat(game.Roles.Seat.PILOT)
	game._process(0.0)
	assert(game.world._stream_cell == initial)
	game.view.snd.stop()
	await create_timer(0.15).timeout
	game.free()
	await process_frame
	await process_frame
	print("OBSERVER_OK")
	quit()
