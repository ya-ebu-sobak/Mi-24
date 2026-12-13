extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _press(game, code: Key) -> void:
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = code
	game._unhandled_input(key)

func _run() -> void:
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var cockpit = game.view.cockpit
	var display = cockpit.flight_display
	assert(display and not display.map_open and cockpit.knee == null)
	assert(cockpit.right_display == null)
	_press(game, KEY_F8)
	assert(cockpit.knee == null)
	game._on_mode_selected(game.menu.Mode.BATTLE, false, "")
	game.view.apply_look(Vector2(0, 950))
	assert(is_equal_approx(game.view.head.y, -game.view.HEAD_DOWN))
	game.view.toggle_free_look()
	game.view.apply_look(Vector2(0, 950))
	assert(is_equal_approx(game.view.head.y, -1.12))
	game.view.toggle_free_look()
	assert(game.view.head == Vector2.ZERO)
	var binding = game.roles.bindings.keys.keys()[0]
	var old = game.roles.bindings.keys[binding]
	game.roles.bindings.keys[binding] = KEY_F6
	_press(game, KEY_F6)
	assert(not display.map_open)
	game.roles.bindings.keys[binding] = old
	game.view.hud.menu_open = true
	_press(game, KEY_F6)
	assert(not display.map_open)
	game.view.hud.menu_open = false
	_press(game, KEY_F6)
	assert(display.map_open)
	display.refresh(game.view.hud, Vector2(200, -300))
	assert(display._chart and display._position == Vector2(200, -300))
	_check_zoom_hint(game, display, binding, old)
	var chart = display._chart
	var right = cockpit.right_display
	assert(right and not right.map_open and cockpit._panel_finish.get_shader_parameter("show_right"))
	await process_frame
	await process_frame
	assert(right._values.size() == 5 and right._chart == null)
	for expected in [1, 2, 0]:
		_press(game, KEY_F7)
		display.refresh(game.view.hud, Vector2.ZERO)
		assert(display.zoom_index == expected and display._chart == chart)
	_press(game, KEY_F8)
	assert(not display.map_open and cockpit.knee.visible and cockpit.knee_map.map_open)
	assert(cockpit.knee_map._chart == chart)
	assert(not cockpit._panel_finish.get_shader_parameter("show_right"))
	_press(game, KEY_F7)
	assert(cockpit.knee_map.zoom_index == 1)
	# На стоянке координаты и курс одинаковы при любом масштабе.
	var knee = cockpit.knee_map
	knee.refresh(game.view.hud, Vector2.ZERO)
	_check_zoom_hint(game, knee, binding, old)
	var screen = knee.get_parent()
	screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	knee._next_ms = Time.get_ticks_msec() + 10000
	_press(game, KEY_F6)
	assert(not cockpit.knee.visible and display.map_open and display.zoom_index == 1)
	_press(game, KEY_F7)
	_press(game, KEY_F8)
	assert(knee.zoom_index == 2 and knee._chart == chart)
	knee.refresh(game.view.hud, Vector2.ZERO)
	assert(screen.render_target_update_mode == SubViewport.UPDATE_ONCE)
	screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	knee._next_ms = 0
	knee.refresh(game.view.hud, Vector2.ZERO)
	assert(screen.render_target_update_mode == SubViewport.UPDATE_DISABLED)
	game.view.apply_look(Vector2(0, 900))
	assert(is_equal_approx(game.view.head.y, -1.28))
	game.view.cycle_seat()
	assert(not cockpit.knee.visible)
	_press(game, KEY_F8)
	assert(not cockpit.knee.visible)
	game.view.cycle_seat()
	_press(game, KEY_F8)
	game.net.state_changed.emit()
	assert(cockpit.knee.visible)
	_press(game, KEY_F6)
	assert(cockpit.right_display == right and display.map_open)
	game.view.hud.toggle_menu()
	game.view.hud._on_to_menu()
	game._on_mode_selected(game.menu.Mode.BATTLE, false, "")
	assert(not game.view.hud.menu_open and not game.view.hud.center.visible)
	assert(not cockpit.knee.visible and not display.map_open and display.zoom_index == 0)
	assert(not cockpit._panel_finish.get_shader_parameter("show_right"))
	_press(game, KEY_F8)
	assert(cockpit.knee.visible)
	game.to_menu()
	await create_timer(0.5).timeout
	print("COCKPIT_MAP_OK")
	quit()

func _check_zoom_hint(game, display, binding, old) -> void:
	var zoom: int = display.zoom_index
	for blocked in [true, false]:
		game.roles.bindings.keys[binding] = KEY_F7 if blocked else old
		display._next_ms = 0
		display.refresh(game.view.hud, display._position)
		assert(display._zoom_hint == (not blocked))
		if blocked:
			_press(game, KEY_F7)
			assert(display.zoom_index == zoom)
