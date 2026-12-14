extends TextureRect

# Воздушная арена. Собственные мир, звук, часы и ввод, без смены сцены кампании.
signal closed
signal activity_changed
const Flight = preload("res://arena/flight.gd")
const Session = preload("res://arena/session.gd")
const Stage = preload("res://arena/stage.gd")
const Overlay = preload("res://arena/overlay.gd")
const Screens = preload("res://arena/panel.gd")
const Controls = preload("res://arena/control.gd")
const Voices = preload("res://arena/sound.gd")

enum Mode { SETUP, FLYING, PAUSED, RESULTS, CLOSED }

var game := Flight.new()
var net := Session.new(game)
var _host_address := ""
var viewport := SubViewport.new()
var stage := Stage.new()
var panel := Screens.new()
var hud := Overlay.new()
var input := Controls.new()
var sound := Voices.new()
var mode := Mode.SETUP
var settings := {}
var _count := 0.0
var _seat := 0
var _rate := 1
var _display := true
var _seed := RandomNumberGenerator.new()

func _ready() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_seed.randomize()
	viewport.world_3d = World3D.new()
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(viewport)
	viewport.add_child(stage)
	texture = viewport.get_texture()
	stage.setup(get_viewport().scaling_3d_scale < 0.80)
	_resize()
	get_viewport().size_changed.connect(_resize)
	get_window().focus_exited.connect(input.clear)
	Input.joy_connection_changed.connect(input.removed)
	visibility_changed.connect(_hidden)
	add_child(sound)
	add_child(hud)
	hud.stage = stage
	hud.game = game
	hud.hide()
	add_child(panel)
	panel.launch.connect(start)
	panel.room.requested.connect(_invite)
	panel.room.cancelled.connect(_cancel_room)
	panel.lineup.connect(_preview)
	panel.resumed.connect(_resume)
	panel.finished.connect(_finish)
	panel.back.connect(close)
	panel.replay.connect(_again)
	panel.change.pressed.connect(_home)
	_running(false)

func _resize() -> void:
	var parent := get_viewport()
	var scale3d := clampf(parent.scaling_3d_scale, 0.5, 1.0)
	var pixels := Vector2(get_window().size) * scale3d
	viewport.size = Vector2i(pixels.round()).max(Vector2i(4, 4))
	viewport.msaa_3d = parent.msaa_3d
	if not is_processing():
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _hidden() -> void:
	if not is_visible_in_tree() and mode != Mode.CLOSED:
		close()

func _running(active: bool) -> void:
	set_process(active or net.active)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_ONCE
	activity_changed.emit()

func _preview(blue: int, amber: int) -> void:
	if mode == Mode.SETUP:
		stage.lineup(blue, amber)
		stage.intro()
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _invite(server: bool, address: String, port: int) -> void:
	if mode != Mode.SETUP or net.active:
		return
	if server:
		var options := panel.options()
		options["round_seed"] = _seed.randi_range(1, 1000000)
		if net.host(port, options, address) != OK:
			panel.room.problem(true)
			return
		_host_address = address
		_enter_room()
	else:
		if net.join(address, port) != OK:
			panel.room.problem(false)
			return
		panel.room.waiting(true)
		_running(false)

func _enter_room() -> void:
	settings = net.settings.duplicate()
	panel.room.waiting(false)
	panel.room.hide()
	_begin(net.countdown, net.seat)

func _cancel_room() -> void:
	if mode != Mode.SETUP:
		return
	net.close()
	_running(false)
	if panel.room.pending:
		panel.room.waiting(false)
		panel.room.confirm.grab_focus()
	else:
		panel.home()
		panel.network.grab_focus()

func _status() -> String:
	if net.seat == 4:
		return tr("Янтарные 01  ·  Гость")
	if net.seat != 0:
		return ""
	if game.guest:
		return tr("Синие 01  ·  Вдвоём")
	if net.state == Session.State.LOST:
		return tr("Гость вышел  ·  Играет бот")
	return tr("Синие 01  ·  Жду гостя")

func _note() -> String:
	if net.seat == 0:
		return _status() + "     %s  ·  %d" % [_host_address, net.port]
	if net.seat == 4:
		return tr("Ведущий поставил игру на паузу") if net.paused else tr("Полёт продолжается. При выходе вас сменит бот.")
	return ""

func _poll_room(dt: float) -> void:
	if mode == Mode.RESULTS:
		net.step(dt)
		if not net.active:
			panel.sending(false, net.last_error != OK and net.seat == 0)
			_running(false)
		return
	var error := net.step(dt)
	if mode == Mode.SETUP:
		if error != OK or not net.active:
			panel.room.problem(false)
			_running(false)
			return
		if not net.ready:
			return
		_enter_room()
	if _ended(error):
		return
	if mode == Mode.PAUSED:
		panel.connection(_note())
		if net.seat == 4:
			_count = net.countdown
			if not net.paused:
				viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			elif viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
				viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			stage.follow(game, _seat, 0.0 if net.paused else dt, false, net.display_time())

func _ended(error: Error) -> bool:
	if net.finished:
		_results(tr("Ведущий завершил полёт."))
		return true
	if not net.active:
		_results(tr("Связь прервалась. Показан последний известный счёт."))
		return true
	if error != OK and net.seat == 4 and not net.ready:
		net.close()
		_results(tr("Связь прервалась. Показан последний известный счёт."))
		return true
	return false

func start(options: Dictionary) -> void:
	if mode == Mode.CLOSED:
		return
	net.close()
	settings = options.duplicate()
	if not settings.has("round_seed"):
		settings.round_seed = _seed.randi_range(1, 1000000)
	game.reset(settings)
	_begin(3.0, -1 if game.spectator else 0)

func _begin(seconds: float, seat: int) -> void:
	input.clear()
	sound.stop()
	sound.set_paused(net.paused)
	_count = seconds
	_rate = 1
	_seat = seat
	_display = true
	hud.feedback = 0.0
	hud.details = true
	mode = Mode.FLYING
	panel.hide()
	stage.lineup(settings.get("blue", 0), settings.get("amber", 1))
	stage.arrange(game)
	_draw_game(0.0)
	if _count > 0.0 and not net.paused:
		sound.countdown(ceili(_count))
	_running(true)

func _again() -> void:
	if mode != Mode.RESULTS:
		return
	settings.erase("round_seed")
	start(settings)

func _home() -> void:
	var online := not panel.again.visible
	net.close()
	mode = Mode.SETUP
	if online:
		panel.network.grab_focus()
	sound.stop()
	_preview(panel.blue.selected, panel.amber.selected)
	_running(false)

func _pause() -> void:
	mode = Mode.PAUSED
	input.clear()
	hud.hide()
	sound.set_paused(true)
	if net.seat == 0:
		net.set_paused(true)
	panel.open_pause(game.spectator, _note(), net.seat == 4)
	_running(net.seat == 4 and not net.paused)

func _resume() -> void:
	mode = Mode.FLYING
	panel.hide()
	if net.seat == 0:
		net.set_paused(false)
	sound.set_paused(net.paused)
	_draw_game(0.0)
	_running(true)

func _finish() -> void:
	if mode != Mode.PAUSED:
		return
	if net.seat == 0:
		net.finish()
		_results(tr("Вы завершили полёт."))
	elif net.seat == 4:
		net.close()
		_results(tr("Вы вышли, игра ведущего продолжается."))
	else:
		_results()

func _results(note := "") -> void:
	mode = Mode.RESULTS
	game.stopped = true
	input.clear()
	hud.hide()
	sound.stop()
	var result := signi(game.scores[0] - game.scores[1])
	sound.result(0 if game.spectator else (-result if _seat == 4 else result))
	if not note.is_empty():
		note += " " + tr("У янтарных 01 учтены и полёты бота.")
	panel.totals(game.summary(), -1 if game.spectator else _seat, note)
	if net.active:
		panel.sending(true)
	elif net.seat == 0 and net.finished and net.last_error != OK:
		panel.sending(false, true)
	_running(false)

func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	if mode != Mode.FLYING:
		if net.active:
			_poll_room(dt)
		return
	if not net.active and _count > 0.0:
		var previous := ceili(_count)
		var spent := minf(dt, _count)
		_count -= spent
		dt -= spent
		if _count < 1e-9:
			_count = 0.0
		if ceili(_count) != previous:
			sound.countdown(ceili(_count))
		if dt < 1e-9:
			_draw_game(0.0)
			return
	input.read()
	var focus := game.players[_seat] if _seat >= 0 else null
	var was := focus.touches if focus else 0
	var lives := focus.hearts if focus else 0
	var pulses := focus.pulses if focus else 0
	var points := focus.points if focus else 0
	hud.feedback = maxf(hud.feedback - dt, 0.0)
	if net.active:
		var was_paused := net.paused
		var before := ceili(_count)
		var error := net.step(dt) if was_paused else net.step(dt, input.steer, input.boost, input.brake, input.action)
		if _ended(error):
			return
		_count = net.countdown
		if was_paused != net.paused:
			input.clear()
			sound.set_paused(net.paused)
		if net.paused:
			_draw_game(0.0)
			return
		if ceili(_count) != before:
			sound.countdown(ceili(_count))
		if _count > 0.0:
			_draw_game(0.0)
			return
	else:
		game.advance(dt * _rate, input.steer, input.boost, input.brake, input.action)
	if focus and focus.restart <= 0.0:
		sound.drive(focus.speed / Flight.MAX_SPEED, focus.boost)
	else:
		sound.drive(0.36)
	if focus:
		if focus.pulses > pulses and not game.spectator:
			sound.pulse()
		if focus.touches > was:
			hud.scored = focus.points > points
			hud.feedback = 0.9
		if focus.hearts < lives:
			sound.contact(false)
		elif focus.touches > was:
			sound.contact(true)
	_draw_game(dt * _rate)

func _draw_game(dt: float) -> void:
	stage.follow(game, _seat, dt, input.rear, net.display_time())
	hud.host_pause = net.paused
	hud.status = _status()
	hud.visible = _display or _count > 0.0 or net.paused
	hud.stick = input.stick
	hud.drag = input.drag
	hud.held = input.held
	hud.pad = input.pad
	hud.pace = _rate
	hud.remaining = _count
	hud.watching = _seat
	if hud.visible:
		hud.queue_redraw()

func _back() -> void:
	match mode:
		Mode.SETUP:
			if panel.room.visible:
				_cancel_room()
			else:
				close()
		Mode.FLYING: _pause()
		Mode.PAUSED: _resume()
		Mode.RESULTS:
			if net.active:
				return
			panel.home()
			_home()

func _input(event: InputEvent) -> void:
	if mode == Mode.CLOSED or not is_visible_in_tree():
		return
	var key := KEY_NONE
	var button := JOY_BUTTON_INVALID
	if event is InputEventKey and event.pressed and not event.echo:
		key = event.physical_keycode if event.physical_keycode else event.keycode
	elif event is InputEventJoypadButton and event.pressed:
		button = event.button_index
	if key == KEY_ESCAPE or button == JOY_BUTTON_B or (button == JOY_BUTTON_START and mode in [Mode.FLYING, Mode.PAUSED]):
		get_viewport().set_input_as_handled()
		_back()
		return
	if mode != Mode.FLYING:
		return
	get_viewport().set_input_as_handled()
	input.feed(event)
	if key == KEY_H or button == JOY_BUTTON_BACK:
		_display = not _display
	if game.spectator:
		if key == KEY_I or button == JOY_BUTTON_Y:
			hud.details = not hud.details
		if (key == KEY_TAB and not event.alt_pressed) or button == JOY_BUTTON_A:
			var n := game.active.find(_seat) + 1
			_seat = -1 if n >= game.active.size() else game.active[n]
		if key == KEY_R or button == JOY_BUTTON_X:
			_rate = _rate * 2 if _rate < 8 else 1

func close() -> void:
	if mode == Mode.CLOSED:
		return
	mode = Mode.CLOSED
	net.close()
	game.stopped = true
	set_process(false)
	set_process_input(false)
	input.clear()
	sound.stop()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	hide()
	closed.emit()
	queue_free()

func _exit_tree() -> void:
	net.close()
	if Input.joy_connection_changed.is_connected(input.removed):
		Input.joy_connection_changed.disconnect(input.removed)
	if get_window().focus_exited.is_connected(input.clear):
		get_window().focus_exited.disconnect(input.clear)
