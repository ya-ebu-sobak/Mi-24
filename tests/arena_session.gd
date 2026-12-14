extends SceneTree

const Flight = preload("res://arena/flight.gd")
const Session = preload("res://arena/session.gd")
const LOCAL := "127.0.0.1"
const DT := 1.0 / 60.0

var game := Flight.new()
var view := Flight.new()
var host := Session.new(game)
var guest := Session.new(view)

func _initialize() -> void:
	call_deferred("_run")

func _pump(until: Callable) -> bool:
	for i in 220:
		if guest.step(0.05, Vector2.LEFT, false, true, true) != OK:
			return false
		if host.step(0.05, Vector2.RIGHT, true, false, true) != OK:
			return false
		if until.call():
			return true
		await process_frame
	return false

func _paired() -> bool:
	return guest.ready and host.state == Session.State.PLAYING and game.guest_action

func _run() -> void:
	var original := root.multiplayer.multiplayer_peer
	var scale := Engine.time_scale
	var was_paused := paused
	await _bad_options()
	assert(host.host(0, {"spectator": true}, LOCAL) == ERR_INVALID_PARAMETER)
	assert(guest.join(LOCAL, 0) == ERR_INVALID_PARAMETER)
	assert(guest.state == Session.State.FAILED and guest.last_error == ERR_INVALID_PARAMETER)
	var options := {"size": 2, "rivals": 3, "round_seed": 42, "invulnerable": true,
			"blue": 2, "amber": 0}
	assert(host.host(0, options, LOCAL) == OK)
	options.invulnerable = false
	options.blue = 1
	options.amber = 2
	assert(host.step(NAN) == OK and host.step(-1.0) == OK and host.countdown == 3.0)
	assert(host.ready and host.seat == 0 and host.state == Session.State.WAITING)
	# Ведущий играет без ожидания гостя.
	for i in 240:
		assert(host.step(DT) == OK)
	assert(game.elapsed == 1.0 and not game.guest and host.countdown == 0.0)
	assert(host.set_paused(true) == OK)
	game.players[4].buffered = Flight.INPUT_WINDOW
	assert(guest.join(LOCAL, host.port) == OK and guest.state == Session.State.JOINING)
	guest.close()
	assert(guest.state == Session.State.IDLE and not guest.active)
	assert(guest.join(LOCAL, host.port) == OK and not guest.ready)
	assert(await _pump(_paired))
	assert(guest.seat == 4 and guest.settings == host.settings and guest.settings.is_read_only())
	assert(view.invulnerable and view.guest and view.active == game.active)
	assert(guest.settings.blue == 2 and guest.settings.amber == 0 and game.players[4].buffered == 0.0)
	assert(guest.paused and game.elapsed == 1.0 and view.elapsed == game.elapsed)
	assert(guest.set_paused(false) == ERR_UNAUTHORIZED and guest.finish() == ERR_UNAUTHORIZED)
	assert(guest.host(0, {}, LOCAL) == ERR_ALREADY_IN_USE and host.paused)
	assert(game.guest_steer == Vector2.LEFT and game.guest_brake and not game.guest_boost)
	# Некорректная ось не мешает приёму обновлений или отпусканию кнопок.
	for i in 60:
		assert(guest.step(DT, Vector2(INF, NAN)) == OK and host.step(DT) == OK)
		if game.guest_steer == Vector2.ZERO and not game.guest_action:
			break
		await process_frame
	assert(game.guest_steer == Vector2.ZERO and not game.guest_action and guest.paused)
	assert(await _pump(_paired))
	# Нет свежего ввода. Сохраняем место и защиту, снимаем кнопки и сбрасываем нажатие.
	for i in 4:
		assert(host.step(DT) == OK)
		await process_frame
	game.players[4].buffered = Flight.INPUT_WINDOW
	host._link._input_ms -= Session.Link.INPUT_MS + 1
	assert(host.step(DT) == OK and game.guest and game.players[4].buffered == 0.0)
	assert(game.guest_steer == Vector2.ZERO and not game.guest_brake and not game.guest_action)
	assert(await _pump(_paired))
	assert(host.set_paused(false) == OK)
	assert(await _pump(func(): return view.elapsed >= 3.0 and not guest.paused))
	assert(game.players[0].bank < 0.0 and game.players[4].bank > 0.0)
	assert(game.players[0].pulses > 0 and game.players[4].pulses > 0)
	# Разрыв освобождает место для бота, но не сбрасывает ход игры.
	guest.close()
	assert(await _pump(func(): return host.state == Session.State.LOST))
	assert(host.active and not game.guest and not game.guest_action and game.guest_steer == Vector2.ZERO)
	var before := game.elapsed
	assert(host.step(0.1) == OK and game.elapsed > before)
	assert(guest.join(LOCAL, host.port) == OK and guest.settings.is_empty())
	assert(await _pump(_paired))
	assert(guest.settings.invulnerable and view.elapsed > before)
	assert(guest.settings.blue == 2 and guest.settings.amber == 0)
	# Итоги изменились уже после последнего обычного кадра.
	game.scores[1] = 13
	game.players[4].points = 13
	assert(host.finish() == OK and host.finished and host.active)
	assert(await _pump(func(): return not host.active and not guest.active))
	assert(host.finished and guest.finished and host.delivered and guest.ready)
	assert(host.last_error == OK and guest.last_error == OK)
	assert(view.stopped and view.summary() == game.summary() and guest.seat == 4)

	# Свежий сеанс. Отсчёт синхронно замораживается и продолжает идти после паузы.
	assert(host.host(0, {}, LOCAL) == OK and not host.finished and not host.delivered)
	assert(guest.join(LOCAL, host.port) == OK and not guest.finished)
	assert(await _pump(_paired))
	assert(guest.countdown > 0.0 and not view.invulnerable and not view.stopped)
	assert(guest.settings.blue == 0 and guest.settings.amber == 1)
	assert(host.set_paused(true) == OK)
	assert(await _pump(func(): return guest.paused))
	assert(is_equal_approx(guest.countdown, host.countdown) and game.elapsed == 0.0)
	assert(host.set_paused(false) == OK)
	assert(await _pump(func(): return guest.countdown == 0.0 and view.elapsed > 0.0))
	# Аварийный разрыв и подтверждённые итоги различимы для меню.
	host.close()
	for i in 220:
		if guest.step(DT) == ERR_CONNECTION_ERROR:
			break
		await process_frame
	assert(guest.state == Session.State.LOST and not guest.ready and not guest.finished)
	assert(not guest.active and guest.last_error == ERR_CONNECTION_ERROR)
	# Нет подтверждения. Ожидание ограничено, сводка остаётся у ведущего.
	assert(host.host(0, {"blue": 1, "amber": 2}, LOCAL) == OK)
	assert(guest.join(LOCAL, host.port) == OK and await _pump(_paired))
	assert(guest.settings.blue == 1 and guest.settings.amber == 2)
	assert(host.finish() == OK)
	host._deadline = 1
	assert(host.step(DT) == OK and host.finished and host.last_error == ERR_TIMEOUT)
	assert(not host.active and not host.delivered)
	guest.close()
	assert(host.host(0, {}, LOCAL) == OK and host.step(1.0) == OK)
	assert(is_equal_approx(host.countdown, 2.9) and host.finish() == OK)
	assert(not host.active and host.finished and not host.delivered and host.last_error == OK)
	host.close()
	guest.close()
	assert(root.multiplayer.multiplayer_peer == original and paused == was_paused)
	assert(Engine.time_scale == scale)
	print("ARENA_SESSION_OK")
	quit()

func _bad_options() -> void:
	for value in [-1, 4, true, "1", null, 1.25, INF]:
		assert(host.host(0, {"blue": value}, LOCAL) == ERR_INVALID_PARAMETER)
		assert(host.host(0, {"amber": value}, LOCAL) == ERR_INVALID_PARAMETER)
	assert(host.state == Session.State.FAILED and not host.active and host.settings.is_empty())
	# Проверяем и принимающую сторону через обычное подключение к локальному узлу.
	var source := Session.Link.new()
	assert(source.host(0, {"blue": 1, "amber": 4}, LOCAL) == OK)
	assert(guest.join(LOCAL, source.port) == OK)
	for i in 220:
		assert(source.poll() == OK)
		if guest.step(DT) == ERR_INVALID_DATA:
			break
		await process_frame
	assert(not guest.active and guest.state == Session.State.FAILED and guest.settings.is_empty())
	assert(guest.last_error == ERR_INVALID_DATA and not guest.ready)
	source.close()
	# Настройки дошли, но ни одного кадра не было. Не оставляем меню в ожидании.
	assert(source.host(0, {"blue": 2, "amber": 1}, LOCAL) == OK)
	assert(guest.join(LOCAL, source.port) == OK)
	for i in 220:
		assert(source.poll() == OK and guest.step(DT) == OK)
		if source.connected:
			break
		await process_frame
	assert(source.connected and not guest.ready and guest.state == Session.State.JOINING)
	guest._deadline = 1
	assert(guest.step(DT) == ERR_TIMEOUT and guest.state == Session.State.FAILED)
	assert(not guest.active and guest.settings.is_empty() and guest.last_error == ERR_TIMEOUT)
	source.close()
