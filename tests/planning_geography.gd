extends SceneTree

# Только временный профиль. Проверка в меню, без запуска игровой сессии.
var game
var menu
var button: Button
var atlas
var ui

func _initialize() -> void:
	call_deferred("_run")

func _key(k: Key, ctrl := false, unicode := 0) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = k
		event.physical_keycode = k
		event.pressed = pressed
		event.unicode = unicode if pressed else 0
		event.ctrl_pressed = ctrl
		root.push_input(event, true)

func _type(text: String) -> void:
	for c in text:
		_key(c.to_upper().unicode_at(0) as Key, false, c.unicode_at(0))

func _pad(k: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = k
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame

func _click(control: Control, uv := Vector2(0.5, 0.5)) -> void:
	assert(control.is_visible_in_tree() and root.get_visible_rect().encloses(control.get_global_rect()))
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = control.global_position + control.size * uv
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)

func _files() -> Dictionary:
	var files := {}
	for name in DirAccess.get_files_at("user://campaigns"):
		files[name] = FileAccess.get_sha256("user://campaigns/" + name)
	return files

func _wait_view() -> bool:
	var deadline := Time.get_ticks_msec() + 24000
	while atlas.mode != atlas.Mode.VIEW and Time.get_ticks_msec() < deadline:
		if atlas.mode == atlas.Mode.ERROR:
			return false
		await process_frame
	return atlas.mode == atlas.Mode.VIEW

func _check(locale: int) -> bool:
	menu._change_language(locale)
	menu._create_campaign()
	menu.training_toggle.button_pressed = locale == 1
	for i in 3:
		menu._ff_step()
		await process_frame
	game._plan_tick(0.0625)
	assert(not game.started and menu.plan_open and game._ff_acc == 0.5 and menu.ff_mult == 8)
	# Ускорение и незавершённая доля такта должны сохраниться.
	var before := _files()
	assert(not before.is_empty())
	var state: Dictionary = game.campaign.state.duplicate(true)
	var map = menu.plan_map
	var box: Rect2 = map.get_global_rect()
	var enabled: bool = menu.training_toggle.button_pressed
	var pause := OS.low_processor_usage_mode
	var sim_mode = game.sim.process_mode
	var environment := root.world_3d.environment
	button = menu._plan_region
	assert(root.get_visible_rect().encloses(button.get_global_rect()))
	assert(not button.get_global_rect().intersects(menu.training_toggle.get_global_rect()))
	assert(menu.training_toggle.has_focus())
	if locale:
		await _pad(JOY_BUTTON_DPAD_RIGHT)
		assert(button.has_focus())
		await _pad(JOY_BUTTON_A)
	else:
		_key(KEY_TAB)
		assert(button.has_focus())
		_click(button)
	atlas = menu.balkans
	ui = atlas.ui
	assert(atlas.planning and atlas.mode == atlas.Mode.MAP and not atlas.stage and not atlas._reader.is_started())
	assert(menu.plan_open and not map.is_visible_in_tree() and not game.started)
	assert(ui.chart.has_focus() and OS.low_processor_usage_mode and not atlas.is_processing())
	game.set_process(true)
	var deadline := Time.get_ticks_msec() + 8000
	while not ui.chart._background and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(ui.chart._background)
	_click(ui.detail)
	assert(atlas.mode == atlas.Mode.MAP and not atlas._reader.is_started())
	_click(ui.detail)
	_key(KEY_F, true)
	_type("t m1")
	await process_frame
	assert(ui.finder.field.text == "t m1" and menu.training_toggle.button_pressed == enabled)
	_key(KEY_F, true)
	_type("sibenik")
	await process_frame
	assert(ui.finder.results.size() == 1)
	var city: int = ui.finder.results[0]
	var pin: Vector2 = ui.chart._location
	_key(KEY_ENTER)
	assert(atlas.mode == atlas.Mode.LOADING and not OS.low_processor_usage_mode)
	_key(KEY_ESCAPE)
	assert(atlas.mode == atlas.Mode.MAP and ui.chart.has_focus() and ui.chart.cursor.point == pin)
	_key(KEY_ENTER)
	assert(await _wait_view())
	assert(ui.title.text == ui.Places.label(city) and atlas.path.location() == pin)
	assert(OS.low_processor_usage_mode and root.world_3d.environment == environment)
	_key(KEY_SPACE)
	for i in 8:
		await process_frame
	assert(atlas.path.location() != pin)
	if locale:
		await _pad(JOY_BUTTON_B)
	else:
		_key(KEY_ESCAPE)
	assert(atlas.mode == atlas.Mode.MAP and ui.chart.has_focus())
	assert(ui.chart._location == pin and ui.chart.cursor.visible and ui.chart.cursor.point == pin)
	assert(not ui.chart._marker.visible)
	assert(not atlas.flying and not atlas.is_processing())
	_key(KEY_RIGHT)
	var point: Vector2 = ui.chart.cursor.point
	_key(KEY_ENTER)
	assert(await _wait_view())
	assert(atlas.path.location() == point)
	_click(ui.shortcut)
	assert(ui.chart.has_focus() and ui.chart._location == point and ui.chart.cursor.point == point)
	_click(ui.chart, Vector2(0.001, 0.003))
	assert(await _wait_view())
	var edge: Vector2 = atlas.path.location()
	_key(KEY_M)
	assert(ui.chart.cursor.point == edge and ui.chart._location == edge)
	_key(KEY_3)
	assert(await _wait_view())
	assert(atlas.path.index == 2)
	_key(KEY_ESCAPE)
	assert(atlas.mode == atlas.Mode.MAP and ui.locations[2].button_pressed)
	game._plan_tick(1.25)
	assert(menu.ff_mult == 8 and game._ff_acc == 0.5 and game.campaign.state == state)
	assert(before == _files() and menu.plan_open and not game.started)
	game.set_process(false)
	var held: WeakRef = weakref(atlas)
	var held_map: WeakRef = weakref(ui.chart)
	var held_grid: WeakRef = weakref(atlas._grid)
	if locale:
		await _pad(JOY_BUTTON_B)
	else:
		_click(ui.page_back)
	atlas = null
	ui = null
	for i in 4:
		await process_frame
	assert(not held.get_ref() and not held_map.get_ref() and not held_grid.get_ref())
	assert(not ResourceLoader.has_cached("res://balkans/data/overview.png"))
	assert(not menu.balkans and menu.plan_open and menu.plan_map == map and map.is_visible_in_tree())
	assert(button.has_focus() and menu.training_toggle.button_pressed == enabled and map.get_global_rect() == box)
	assert(OS.low_processor_usage_mode == pause and game.sim.process_mode == sim_mode)
	assert(menu.ff_mult == 8 and game._ff_acc == 0.5 and game.campaign.state == state and _files() == before)
	game._plan_tick(0.03125)
	assert(game._ff_acc == 0.75)
	menu._show("camp")
	return true

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	menu = game.menu
	for locale in [0, 1]:
		if not await _check(locale):
			quit(1)
			return
	game.queue_free()
	await process_frame
	await process_frame
	print("PLAN_GEOGRAPHY_OK")
	quit()
