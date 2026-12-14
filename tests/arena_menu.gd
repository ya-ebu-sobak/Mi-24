extends SceneTree

# Заходим через главное меню. Состояние кампании, основная сцена и скорость
# движка остаются прежними, в том числе во время ускоренного просмотра.
var game
var menu
var session

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key, pressed := true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	root.push_input(event, true)

func _tap(code: Key) -> void:
	_key(code)
	_key(code, false)

func _pad(button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await process_frame

func _mouse(pos: Vector2, index: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = pos
	event.global_position = pos
	event.button_index = index
	event.pressed = down
	root.push_input(event, true)

func _step(frames: int) -> void:
	for i in frames:
		session._process(0.1)

func _idle() -> void:
	for i in 4:
		await process_frame

func _inside() -> void:
	var visible := root.get_visible_rect()
	for panel in [session.panel.setup, session.panel.pause, session.panel.results]:
		if panel.is_visible_in_tree():
			assert(visible.encloses(panel.get_global_rect()))
	assert(session.panel.is_ancestor_of(root.gui_get_focus_owner()))

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	menu = game.menu
	await _idle()
	var mode = game.sim.process_mode
	var world := root.world_3d
	var clock := Engine.time_scale
	var quiet := OS.low_processor_usage_mode
	assert(not ResourceLoader.has_cached("res://arena/arena.gd"))
	var entry: Button = menu._arena_button
	for language in 2:
		menu._change_language(language)
		assert(entry.tr(entry.text) == ("Air arena" if language else "Воздушная арена"))
		entry.grab_focus()
		if language:
			await _pad(JOY_BUTTON_A)
		else:
			_tap(KEY_ENTER)
		await _idle()
		session = menu.arena
		assert(session and session.panel.play.has_focus())
		assert(root.world_3d == world and session.viewport.world_3d != world and not game.started)
		assert(not session.is_processing() and not menu._pages.main.is_visible_in_tree())
		_inside()
		var panel = session.panel
		assert(panel.amber.item_count == 4 and panel.blue.item_count == 4)
		panel.network.grab_focus()
		await _pad(JOY_BUTTON_A)
		assert(panel.room.role.has_focus() and not session.net.active)
		await _idle()
		assert(root.get_visible_rect().encloses(panel.room.get_global_rect()))
		await _pad(JOY_BUTTON_B)
		assert(panel.setup.is_visible_in_tree() and panel.network.has_focus())
		assert(not session.net.active and not session.is_processing())
		panel.blue.select(3)
		panel.blue.item_selected.emit(3)
		var heli = session.stage.models[0]
		assert(heli._rotary and heli._body.mesh == session.stage.models[2]._body.mesh)
		assert(heli._tail.mesh == session.stage.models[3]._tail.mesh)
		assert(not session.stage.models[4]._rotary)
		heli.animate(0.8, 0.1, false, 2.5)
		var phase: float = heli._phase
		heli.animate(0.9, 0.2, true, 2.5)
		assert(heli._phase == phase)
		heli.animate(0.8, 0.1, false, 2.75)
		assert(heli._phase != phase)
		panel.blue.select(0)
		panel.blue.item_selected.emit(0)
		assert(not heli._rotary)
		heli = null
		panel.hosts.grab_focus()
		await _pad(JOY_BUTTON_A)
		assert(panel.hosts.get_popup().visible)
		await _pad(JOY_BUTTON_B)
		assert(not panel.hosts.get_popup().visible and menu.arena == session)
		# Вид команды меняем до старта, все пилоты команды делят одну сетку.
		var sport: Mesh = session.stage.models[0]._body.mesh
		var classic: Mesh = session.stage.models[4]._body.mesh
		assert(sport != classic and session.stage.models[1]._body.mesh == sport)
		panel.blue.grab_focus()
		await _pad(JOY_BUTTON_A)
		await _pad(JOY_BUTTON_DPAD_DOWN)
		await _pad(JOY_BUTTON_DPAD_DOWN)
		await _pad(JOY_BUTTON_A)
		assert(panel.blue.selected == 2 and not session.is_processing())
		assert(session.stage.models[0]._body.mesh != sport and session.stage.models[0]._body.mesh != classic)
		assert(session.stage.models[0]._body.mesh == session.stage.models[3]._body.mesh)
		sport = null
		classic = null
		panel.hosts.select(1)
		panel.rivals.select(2)
		panel.tempo.select(1)
		panel.invulnerable.button_pressed = true
		panel.play.grab_focus()
		_tap(KEY_ENTER)
		assert(session.is_processing() and not OS.low_processor_usage_mode)
		assert(session.game.invulnerable and session.game.fast and session.game.active.size() == 5)
		assert(session.settings.blue == 2 and session.settings.amber == 1)
		assert(not session.game.spectator and session.hud.visible and not panel.visible)
		_step(30)
		assert(session.game.elapsed == 0.0)
		_key(KEY_D)
		_key(KEY_W)
		_key(KEY_SHIFT)
		_tap(KEY_SPACE)
		_step(4)
		var pilot = session.game.players[0]
		assert(pilot.pulses == 1 and pilot.pitch > 0 and pilot.bank < 0.0 and pilot.boost)
		for key in [KEY_D, KEY_W, KEY_SHIFT]:
			_key(key, false)
		_mouse(Vector2(250, 430), MOUSE_BUTTON_LEFT, true)
		var drag := InputEventMouseMotion.new()
		drag.position = Vector2(191, 472)
		root.push_input(drag, true)
		_step(7)
		assert(pilot.bank > 0 and pilot.pitch < 0 and session.hud.held)
		_mouse(drag.position, MOUSE_BUTTON_LEFT, false)
		_key(KEY_C)
		_step(1)
		assert(not session.hud.held and session.stage._rear)
		_key(KEY_C, false)
		_tap(KEY_H)
		_step(1)
		assert(not session.hud.visible and not session.stage._rear)
		_tap(KEY_ESCAPE)
		var frozen: Dictionary = session.game.summary()
		await _idle()
		assert(session.game.summary() == frozen and panel.resume.has_focus() and not session.is_processing())
		_inside()
		await _pad(JOY_BUTTON_B)
		assert(session.is_processing() and not panel.visible)
		_tap(KEY_ESCAPE)
		_tap(KEY_DOWN)
		_tap(KEY_ENTER)
		await _idle()
		assert(session.game.stopped and panel.results.visible and panel.again.has_focus())
		_inside()
		_tap(KEY_ENTER)
		assert(not session.game.stopped and session.game.elapsed == 0.0 and session.is_processing())
		_tap(KEY_ESCAPE)
		panel.leave.pressed.emit()
		_tap(KEY_ESCAPE)
		assert(panel.setup.is_visible_in_tree() and panel.play.has_focus())
		panel.hosts.select(3)
		panel.rivals.select(3)
		panel.spectator.grab_focus()
		await _pad(JOY_BUTTON_A)
		assert(session.game.spectator and session.game.active.size() == 8)
		_step(31)
		await _pad(JOY_BUTTON_A)
		assert(session.hud.watching == 0 and session.hud.details)
		await _pad(JOY_BUTTON_Y)
		assert(not session.hud.details)
		_tap(KEY_I)
		assert(session.hud.details)
		for n in 3:
			await _pad(JOY_BUTTON_X)
		assert(session.hud.pace == 8)
		_step(40)
		assert(session.game.elapsed >= 32 and Engine.time_scale == clock and not game.started)
		_tap(KEY_ESCAPE)
		panel.leave.pressed.emit()
		await _idle()
		assert(panel.results.is_visible_in_tree() and panel._table.get_child_count() == 54)
		_inside()
		var resources: Array[WeakRef] = []
		for obj in [session.stage.models[0]._finish, session.stage.models[0]._body.mesh,
				session.stage.vista._grain, session.viewport.world_3d, session, session.game]:
			resources.append(weakref(obj))
		if language:
			menu._show("main")
		else:
			_tap(KEY_ESCAPE)
			await _pad(JOY_BUTTON_B)
		await _idle()
		assert(menu.arena == null)
		for resource in resources:
			assert(not resource.get_ref())
		assert(menu._pages.main.is_visible_in_tree() and entry.has_focus())
		assert(root.world_3d == world and mode == game.sim.process_mode and OS.low_processor_usage_mode == quiet)
		assert(Engine.time_scale == clock and not game.started)
	game.queue_free()
	await _idle()
	# Даём аудиосерверу закончить обработку последней остановленной дорожки.
	await create_timer(0.24).timeout
	print("ARENA_MENU_OK")
	quit()
