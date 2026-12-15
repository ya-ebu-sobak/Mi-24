extends SceneTree

# Закрытие при загрузке, повторное открытие и возврат к выбранной игре.
func _initialize() -> void:
	call_deferred("_run")

func _key(key: Key, shift := false, ctrl := false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.shift_pressed = shift
		event.ctrl_pressed = ctrl
		event.pressed = pressed
		root.push_input(event, true)

func _click(button: Button) -> void:
	assert(button.is_visible_in_tree() and not button.disabled)
	assert(root.get_visible_rect().encloses(button.get_global_rect()))
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)

func _check_finish(atlas) -> void:
	const Scenery = preload("res://scenery.gd")
	var land: ShaderMaterial = atlas.terrain.terrain_material
	var sky: ShaderMaterial = atlas.camera.environment.sky.sky_material
	assert(land.get_shader_parameter("sunlight").is_equal_approx(sky.get_shader_parameter("sunlight")))
	assert(land.get_shader_parameter("terrain_detail") == (not atlas.low and Scenery.enabled("ground")))
	assert(land.get_shader_parameter("ripples") == Scenery.enabled("water"))
	assert(sky.get_shader_parameter("clear_sky") == (not Scenery.enabled("clouds")))
	assert(land.get_shader_parameter("clear_sky") == (atlas.low or not Scenery.enabled("clouds")))

func _check_unloaded() -> void:
	for path in ["data/overview.png", "land.gdshader", "day.gdshader"]:
		assert(not ResourceLoader.has_cached("res://balkans/" + path), "Остался ресурс " + path)

# Сначала выбираем точку. Пока Enter не нажат, камера остаётся на месте.
func _check_keyboard(atlas) -> void:
	var chart = atlas.ui.chart
	var origin: Vector2 = atlas.path.location()
	assert(chart.has_focus() and not chart.cursor.visible)
	_key(KEY_UP)
	var step: float = chart.cursor.point.y - origin.y
	assert(chart.cursor.visible and step > 0 and atlas.path.location() == origin)
	_key(KEY_RIGHT, true)
	assert(chart.cursor.point.x > origin.x + step)
	var fast: float = chart.cursor.point.x
	_key(KEY_LEFT, false, true)
	assert(chart.cursor.point.x < fast and chart.cursor.point.x > fast - step)
	for direction in [KEY_LEFT, KEY_UP, KEY_RIGHT, KEY_DOWN]:
		for i in 44:
			_key(direction, true)
		var limit: Vector2 = chart.cursor.point
		_key(direction, true)
		assert(chart.cursor.point == limit and chart.map_rect().has_point(chart.cursor.position))
		assert(atlas.path.location() == origin)
	_key(KEY_HOME)
	assert(not chart.cursor.visible and chart.cursor.point == origin)
	_key(KEY_TAB)
	assert(atlas.ui.locations[0].has_focus())
	_key(KEY_TAB, true)
	assert(chart.has_focus())
	_key(KEY_TAB, true)
	assert(atlas.ui.page_back.has_focus())
	_key(KEY_TAB, true)
	assert(atlas.ui.detail.has_focus())
	_key(KEY_TAB)
	_key(KEY_TAB)
	assert(chart.has_focus())
	_key(KEY_RIGHT)
	_key(KEY_ESCAPE)
	assert(atlas.mode == atlas.Mode.VIEW and atlas.path.location() == origin)
	_key(KEY_M)
	assert(chart.has_focus() and not chart.cursor.visible)
	_key(KEY_DOWN, true)
	var target: Vector2 = chart.cursor.point
	_key(KEY_ENTER)
	assert(atlas.path.location().distance_to(target) < 0.00001 and atlas.mode == atlas.Mode.BUILDING)
	var t := Time.get_ticks_msec()
	while atlas.mode == atlas.Mode.BUILDING and Time.get_ticks_msec() - t < 18000:
		await process_frame
	assert(atlas.mode == atlas.Mode.VIEW and not atlas.is_processing())
	_key(KEY_M)
	_key(KEY_ENTER)
	assert(atlas.mode == atlas.Mode.VIEW and atlas.path.location() == target)
	_key(KEY_M)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var menu = game.menu
	var option := menu.find_child("Aircraft", true, false) as OptionButton
	var button: Button = menu._balkans_button
	var saves: Array = menu.Campaign.list_saves()
	var selection := option.selected
	var prior_camera := root.get_camera_3d()
	var prior_environment := root.world_3d.environment
	menu._hard.button_pressed = true
	await process_frame
	await process_frame
	_check_unloaded()
	assert(menu.balkans == null and root.disable_3d and not game.started)
	assert(button.tr(button.text) == "Балканы · Обзор в 3D")
	_click(button)
	var canceled: WeakRef = weakref(menu.balkans)
	assert(menu.balkans.mode == menu.balkans.Mode.LOADING and not menu._pages.main.is_visible_in_tree())
	_key(KEY_ESCAPE)
	assert(menu.balkans == null and button.has_focus() and button.is_visible_in_tree())
	for locale in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		assert(button.tr(button.text) == ("Balkans · 3D view" if locale == "en" else "Балканы · Обзор в 3D"))
		_click(button)
		var atlas = menu.balkans
		var view: WeakRef = weakref(atlas)
		var start := Time.get_ticks_msec()
		while atlas.mode != atlas.Mode.VIEW:
			if atlas.mode == atlas.Mode.ERROR or Time.get_ticks_msec() - start > 25000:
				push_error("Не дождались пейзажа")
				quit(1)
				return
			await process_frame
		await process_frame
		await process_frame
		assert(not canceled.get_ref() and not atlas.is_processing())
		assert(OS.low_processor_usage_mode and not game.sim.can_process())
		_key(KEY_H)
		assert(not atlas.ui.chrome.visible)
		_key(KEY_H)
		assert(OS.low_processor_usage_mode and atlas.ui.chrome.visible)
		assert(root.disable_3d and not game.started and not menu.showroom.visible)
		assert(atlas.stage.world_3d != root.world_3d and atlas.stage.get_camera_3d() == atlas.camera)
		_check_finish(atlas)
		assert(atlas.ui.title.text == ("Bay of Kotor" if locale == "en" else "Которский залив"))
		var previous_stage: WeakRef = weakref(atlas.stage)
		var previous_grid: WeakRef = weakref(atlas._grid)
		assert(not ResourceLoader.has_cached("res://balkans/data/overview.png"))
		_key(KEY_SPACE)
		assert(atlas.flying and not game.started and not game.sim.can_process() and not OS.low_processor_usage_mode)
		_click(atlas.ui.shortcut)
		assert(atlas.mode == atlas.Mode.MAP and not atlas.flying)
		var deadline := Time.get_ticks_msec() + 8000
		while not atlas.ui.chart._background and Time.get_ticks_msec() < deadline:
			await process_frame
		assert(atlas.ui.chart._background and atlas.ui.chart._marker.visible)
		assert(OS.low_processor_usage_mode and not game.sim.can_process())
		assert(ResourceLoader.has_cached("res://balkans/data/overview.png"))
		await _check_keyboard(atlas)
		_key(KEY_ESCAPE)
		assert(atlas.mode == atlas.Mode.VIEW and not menu._pages.main.is_visible_in_tree())
		if locale == "en":
			_click(atlas.ui.home)
		else:
			_key(KEY_ESCAPE)
		await process_frame
		await process_frame
		assert(not view.get_ref() and not previous_stage.get_ref() and not previous_grid.get_ref())
		assert(menu.balkans == null and button.has_focus() and button.is_visible_in_tree())
		assert(root.disable_3d and root.get_camera_3d() == prior_camera)
		assert(root.world_3d.environment == prior_environment)
		assert(not game.started and menu._hard.button_pressed)
		assert(menu.Aircraft.current == selection and option.selected == selection)
		assert(saves == menu.Campaign.list_saves())
		_check_unloaded()
	# Обычная кнопка кампании рядом с обзором всё ещё открывает список.
	_click(button.get_parent().get_child(0))
	assert(menu._pages.camp.is_visible_in_tree() and menu.balkans == null)
	menu.show_main()
	menu._balkans_button.pressed.emit()
	game.queue_free()
	await process_frame
	await process_frame
	_check_unloaded()
	print("ATLAS_MENU_OK")
	quit()
