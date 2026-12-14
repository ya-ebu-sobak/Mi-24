extends SceneTree

# Проверяем карту отдельно от игры. Раскладку геймпада берём из главного меню.
const Atlas = preload("res://balkans/atlas.gd")
const Places = preload("res://balkans/places.gd")

func _initialize() -> void:
	call_deferred("_run")

func _key(key: Key, ctrl := false, unicode := 0) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		event.ctrl_pressed = ctrl
		event.unicode = unicode if pressed else 0
		root.push_input(event, true)

func _type(text: String) -> void:
	for ch in text:
		_key(ch.to_upper().unicode_at(0) as Key, false, ch.unicode_at(0))

func _pad(button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame

func _click(button: Button) -> void:
	assert(button.is_visible_in_tree() and not button.disabled)
	assert(root.get_visible_rect().encloses(button.get_global_rect()))
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = button.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)

func _settle(view: Atlas) -> void:
	var deadline := Time.get_ticks_msec() + 18000
	while view.mode != Atlas.Mode.VIEW and Time.get_ticks_msec() < deadline:
		assert(view.mode != Atlas.Mode.ERROR)
		await process_frame
	assert(view.mode == Atlas.Mode.VIEW)

func _check(view: Atlas) -> bool:
	var ui := view.ui
	var finder := ui.finder
	var origin := view.path.location()
	var eye := view.camera.transform
	_key(KEY_TAB)
	assert(ui.shortcut.has_focus())
	_key(KEY_SPACE)
	assert(view.flying and view.mode == Atlas.Mode.VIEW)
	_key(KEY_SPACE)
	assert(not view.flying)
	_key(KEY_ENTER)
	var deadline := Time.get_ticks_msec() + 8000
	while not ui.chart._background and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(ui.chart._background and ui.chart.has_focus())
	var frame := ui.chart.get_global_rect()
	for button: Control in ui.locations + [ui.find_city, ui.detail, ui.page_back, ui.chart]:
		_key(KEY_TAB)
		assert(button.has_focus())
	_key(KEY_UP)
	var pin := ui.chart.cursor.point
	_key(KEY_F, true)
	await process_frame
	assert(finder.visible and finder.field.has_focus() and frame == ui.chart.get_global_rect())
	assert(finder.results.size() == Places.COUNT)
	var names := {}
	for i in Places.COUNT:
		assert(finder.selected == i and ui.chart._location == Places.point(finder.results[i]))
		names[finder.rows[i % finder.PAGE].accessibility_name] = true
		_key(KEY_DOWN)
	assert(finder.selected == 0 and names.size() == Places.COUNT)
	_type("m1")
	_key(KEY_ENTER)
	await process_frame
	assert(view.mode == Atlas.Mode.MAP and finder.results.is_empty() and finder.field.text == "m1")
	_key(KEY_TAB)
	assert(finder.back.has_focus())
	_key(KEY_F, true)
	_type("Печ")
	await process_frame
	assert(finder.results.size() == 2 and finder.rows[0].accessibility_name != finder.rows[1].accessibility_name)
	_key(KEY_DOWN)
	assert(ui.chart._location == Places.point(finder.results[1]))
	_key(KEY_ESCAPE)
	assert(not finder.visible and ui.chart.has_focus() and ui.chart._location == origin)
	assert(ui.chart.cursor.visible and ui.chart.cursor.point == pin)
	assert(view.path.location() == origin and view.camera.transform == eye)

	# Enter может прийти в одном кадре с последней буквой.
	_key(KEY_F, true)
	_type("sibenik")
	_key(KEY_ENTER)
	await _settle(view)
	assert(ui.title.text == Places.label(Places.search("sibenik")[0]))
	_key(KEY_M)
	await process_frame
	_click(ui.find_city)
	await process_frame
	_click(finder.following)
	var chosen := finder.results[finder.selected]
	_click(finder.rows[0])
	await _settle(view)
	assert(ui.title.text == Places.label(chosen))

	# Без клавиатуры находим кнопку, листаем, отменяем и выбираем.
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	assert(ui.shortcut.has_focus() and view.mode == Atlas.Mode.VIEW)
	await _pad(JOY_BUTTON_A)
	assert(view.mode == Atlas.Mode.MAP and ui.chart.has_focus())
	await process_frame
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	for i in ui.locations.size():
		if ui.find_city.has_focus():
			break
		await _pad(JOY_BUTTON_DPAD_DOWN)
	assert(ui.find_city.has_focus())
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	assert(finder.selected == finder.PAGE)
	await _pad(JOY_BUTTON_B)
	assert(not finder.visible and ui.find_city.has_focus() and view.mode == Atlas.Mode.MAP)
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	assert(finder.selected == 1)
	chosen = finder.results[1]
	await _pad(JOY_BUTTON_A)
	await _settle(view)
	assert(ui.title.text == Places.label(chosen) and view.path.location() == Places.point(chosen))
	return true

# И щелчок мышью, и касание у края должны вести в подтверждённую точку.
func _check_edges(view: Atlas) -> bool:
	var chart := view.ui.chart
	for touch in [false, true]:
		_key(KEY_M)
		await process_frame
		var rect := chart.map_rect().grow(-0.5)
		var point := chart.global_position + (rect.end if touch else rect.position)
		for pressed in [true, false]:
			if touch:
				var tap := InputEventScreenTouch.new()
				tap.position = point
				tap.pressed = pressed
				root.push_input(tap, true)
			else:
				var click := InputEventMouseButton.new()
				click.position = point
				click.pressed = pressed
				click.button_index = MOUSE_BUTTON_LEFT
				root.push_input(click, true)
		assert(view.mode == Atlas.Mode.BUILDING)
		assert(chart._location == view.path.location())
		await _settle(view)
		var expected := view.terrain.local_position(chart._location, view.camera.position.y)
		assert(view.camera.position.distance_to(expected) < 0.5)
	return true

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var menu := preload("res://menu_navigation.gd").new()
	menu.pad_actions(true)
	for locale in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		var view := Atlas.new()
		root.add_child(view)
		await _settle(view)
		if not await _check(view) or not await _check_edges(view):
			menu.pad_actions(false)
			view.close()
			quit(1)
			return
		view.close()
		await process_frame
		await process_frame
	menu.pad_actions(false)
	print("ATLAS_SEARCH_OK")
	quit()
