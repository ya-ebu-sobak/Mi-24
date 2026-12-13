extends SceneTree

# Проверка возврата из карты F1. Запуск только с пустым профилем через tools/check.sh.
func _initialize() -> void:
	call_deferred("_run")

func _press(game, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._input(event)
	game._unhandled_input(event)

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var hud = game.view.hud
	var cockpit = game.view.cockpit
	var menu = game.menu
	assert(root.disable_3d)
	menu._create_campaign()
	assert(root.disable_3d)
	menu.plan_launch.emit(false)
	for cycle in 2:
		assert(not root.disable_3d and game.view.cam.current)
		_press(game, KEY_R)
		assert(Engine.time_scale == 2.0 and hud.time_k == 2.0)
		_press(game, KEY_F1)
		assert(not root.disable_3d)
		hud.toggle_map()
		game._menu_ui_tick(1.0)
		assert(hud.plan_btn.is_visible_in_tree())
		hud.plan_btn.pressed.emit()
		hud.plan_btn.pressed.emit()
		assert(menu.plan_open and hud.start_open and not hud.menu_open and root.disable_3d)
		assert(Engine.time_scale == 1.0 and game.time_k == 1.0 and hud.time_k == 1.0)
		assert(not hud.map_overlay.visible and not hud.center.visible)
		var seat: int = game.view.seat
		var position: Vector3 = game.sim.heli.pos
		game.sim.heli.vel = Vector3(1, 0, 0)
		for code in [KEY_F1, KEY_F6, KEY_F7, KEY_F8, KEY_TAB]:
			_press(game, code)
		await physics_frame
		await physics_frame
		assert(game.sim.heli.pos == position and game.view.seat == seat)
		game.sim.heli.vel = Vector3.ZERO
		assert(not hud.menu_open and not cockpit.flight_display.map_open and cockpit.knee == null)
		menu.plan_launch.emit(false)
		assert(not menu.visible and not hud.start_open and not hud.menu_open)
		assert(not hud.map_overlay.visible and hud.game_ui)
		_press(game, KEY_F6)
		assert(cockpit.flight_display.map_open)
		_press(game, KEY_F6)
	game.view.toggle_observer()
	game.view.free_look = true
	hud.map_open = true
	game.to_menu()
	assert(root.disable_3d)
	game._on_mode_selected(menu.Mode.BATTLE, false, "")
	assert(game.view.seat == game.Roles.Seat.PILOT)
	assert(not game.view.free_look and not hud.map_open)
	_press(game, KEY_F1)
	for code in [KEY_ALT, KEY_R, KEY_M, KEY_TAB, KEY_F4]:
		_press(game, code)
	assert(not game.view.free_look and not hud.map_open and game.time_k == 1.0)
	_press(game, KEY_ESCAPE)
	assert(not hud.menu_open)
	game.to_menu()
	assert(root.disable_3d)
	game._on_menu_host(0, game.Roles.Seat.GUNNER, false)
	assert(game.view.seat == game.Roles.Seat.GUNNER)
	game.to_menu()
	assert(root.disable_3d)
	await create_timer(0.5).timeout
	game.free()
	assert(not root.disable_3d)
	print("PLANNING_INPUT_OK")
	quit()
