extends SceneTree

# Проверяем только форму и её сигнал. Кампания не запускается.
const Menu = preload("res://menu.gd")
var menu := Menu.new()
var sent := []

func _initialize() -> void:
	call_deferred("_run")

func _button(key: int, pad := false) -> void:
	for down in [true, false]:
		var event
		if pad:
			event = InputEventJoypadButton.new()
			event.button_index = key
		else:
			event = InputEventKey.new()
			event.keycode = key
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await process_frame
	await process_frame

func _click(p: Vector2) -> void:
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = p
		click.global_position = p
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		root.push_input(click, true)
		await process_frame
	await process_frame

func _run() -> void:
	root.size = Vector2i(800, 450)
	root.add_child(menu)
	menu.campaign_created.connect(func(a, b, c, side): sent.append([a, b, c, side]))
	menu._show("camp")
	var create := root.gui_get_focus_owner()
	await _button(KEY_ENTER)
	var page: Control = menu._pages.newcamp
	var profile := page.find_child("CampaignProfile", true, false) as OptionButton
	var popup := profile.get_popup()
	var fields: Dictionary = menu._new_sliders
	assert(page.is_visible_in_tree() and page.size.x <= 800 and page.size.y <= 450)
	assert(profile.selected == 0 and profile.item_count == 7)
	for field: Control in [profile, fields.eco, fields.army, fields.terr]:
		assert(field.get_node(field.accessibility_labeled_by_nodes[0]) is Label)
	menu._create_campaign()
	assert(sent.pop_back() == [0, 0, 0, "coast"])
	await _button(KEY_RIGHT)
	await _button(KEY_ENTER)
	await _button(KEY_DOWN)
	assert(profile.has_focus())
	await _button(KEY_ENTER)
	await _button(KEY_DOWN)
	await _button(KEY_ENTER)
	assert(profile.selected == 1)
	menu._create_campaign()
	assert(sent.pop_back() == [1, 0, 0, "highlands"])
	await _button(JOY_BUTTON_DPAD_DOWN, true)
	await _button(JOY_BUTTON_DPAD_RIGHT, true)
	assert(fields.eco.has_focus() and fields.eco.value == 2 and profile.selected == 6)
	await _button(JOY_BUTTON_DPAD_UP, true)
	await _button(JOY_BUTTON_A, true)
	assert(popup.visible)
	await _button(JOY_BUTTON_B, true)
	assert(not popup.visible and profile.has_focus() and page.is_visible_in_tree())
	await _button(JOY_BUTTON_A, true)
	for i in 4:
		await _button(JOY_BUTTON_DPAD_UP, true)
	await _button(JOY_BUTTON_A, true)
	assert(profile.selected == 2)
	menu._create_campaign()
	assert(sent.pop_back() == [0, 0, 1, "highlands"])
	TranslationServer.set_locale("en")
	await process_frame
	assert(profile.tr(profile.text) == "More territory")
	await _click(profile.get_global_rect().get_center())
	assert(popup.visible)
	await _click(Vector2(popup.position) + Vector2(popup.size) * Vector2(0.5, 6.5 / profile.item_count))
	assert(profile.selected == 6 and fields.eco.has_focus() and fields.terr.value == 1)
	for field: HSlider in fields.values():
		assert(field.min_value == -5 and field.max_value == 5 and field.step == 1)
	fields.eco.value = -5
	fields.army.value = 5
	fields.terr.value = -3
	assert(profile.tr(profile.text) == "Custom")
	menu._create_campaign()
	assert(sent.pop_back() == [-5, 5, -3, "highlands"] and sent.is_empty())
	profile.grab_focus()
	await _button(KEY_ENTER)
	await _button(KEY_ESCAPE)
	assert(not popup.visible and page.is_visible_in_tree())
	await _button(JOY_BUTTON_B, true)
	assert(create.has_focus())
	await _button(KEY_ENTER)
	assert(fields.eco.value == -5 and fields.army.value == 5 and fields.terr.value == -3)
	await _click(profile.get_global_rect().get_center())
	await _click(Vector2(popup.position) + Vector2(popup.size) * Vector2(0.5, 0.5 / profile.item_count))
	menu._create_campaign()
	assert(sent.pop_back() == [0, 0, 0, "highlands"])
	var variants := [[2, 0, -2], [-1, 2, 0], [-1, -1, -1]]
	for i in variants.size():
		await _click(profile.get_global_rect().get_center())
		await _click(Vector2(popup.position) + Vector2(popup.size) * Vector2(0.5, (3.5 + i) / profile.item_count))
		assert(profile.selected == 3 + i)
		menu._create_campaign()
		assert(sent.pop_back() == variants[i] + ["highlands"])
	menu.free()
	print("CAMPAIGN_PROFILES_OK")
	quit()
