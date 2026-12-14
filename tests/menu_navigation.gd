extends SceneTree

# В главной сцене без начального фокуса не работал даже Tab.
const Menu = preload("res://menu.gd")
const Campaign = preload("res://campaign.gd")
var menu: Menu
var manual := "Запасная кампания " + "W".repeat(86)
var broken := "campaign_12345_1710000000"

func _initialize() -> void:
	call_deferred("_run")

func _settle() -> void:
	for i in 4:
		await process_frame

func _key(key: Key, shift := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.pressed = down
		event.keycode = key
		event.physical_keycode = key
		event.shift_pressed = shift
		root.push_input(event, true)
	await _settle()

func _button(text: String) -> Button:
	for item: Button in menu._pages[menu._navigation.page].find_children("*", "Button", true, false):
		if item.text == text:
			return item
	return null

func _slot(name: String, column: int) -> Button:
	for row in menu._save_list.get_children():
		if row.get_child(0).get_meta("save_name") == name:
			return row.get_child(column)
	return null

func _expect(page: String) -> void:
	var focus := root.gui_get_focus_owner()
	assert(focus and focus.is_visible_in_tree() and menu._pages[page].is_ancestor_of(focus))
	assert(not (focus is BaseButton and focus.disabled))

func _seed() -> void:
	var save := Campaign.new()
	save.new_campaign(111)
	assert(save.save())
	assert(DirAccess.copy_absolute("user://campaigns/" + save.save_name() + ".json", "user://campaigns/" + manual + ".json") == OK)
	# Возвращение к последней строке за границей видимой части списка.
	for i in 24:
		var copy := "user://campaigns/campaign_%d_1710000000.json" % (20000 + i)
		assert(DirAccess.copy_absolute("user://campaigns/" + save.save_name() + ".json", copy) == OK)
	var file := FileAccess.open("user://campaigns/" + broken + ".json", FileAccess.WRITE)
	assert(file != null)
	file.close()

func _actions() -> Array:
	return [InputMap.action_get_events("ui_accept"), InputMap.action_get_events("ui_cancel"),
		InputMap.action_get_events("ui_close_dialog")]

# Событие проходит через окно, включая открытый список.
func _pad(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		await process_frame

func _check_pad() -> void:
	var graphics := _button("Графика…")
	graphics.grab_focus()
	await _pad(JOY_BUTTON_A)
	var preset: OptionButton = menu._pages.graphics.preset
	assert(preset.has_focus())
	await _pad(JOY_BUTTON_A)
	assert(preset.get_popup().visible)
	await _pad(JOY_BUTTON_B)
	assert(not preset.get_popup().visible and preset.has_focus())
	await _pad(JOY_BUTTON_B)
	assert(graphics.has_focus())
	# Первое нажатие отменяет привязку клавиши, второе закрывает страницу.
	var controls := _button("Настройки управления…")
	controls.grab_focus()
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_A)
	assert(not menu.bindings.binding.is_empty())
	await _pad(JOY_BUTTON_B)
	assert(menu.bindings.binding.is_empty() and menu._pages.ctr.visible)
	await _pad(JOY_BUTTON_B)
	assert(controls.has_focus())

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		push_error("Для проверки меню нужен пустой временный профиль")
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	_seed()
	var actions := _actions()
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	menu = game.menu
	await _settle()
	_expect("main")
	var initial := root.gui_get_focus_owner()
	await _key(KEY_TAB)
	assert(initial != root.gui_get_focus_owner())
	await _key(KEY_TAB, true)
	assert(initial == root.gui_get_focus_owner())
	await _check_pad()
	var other := Menu.new()
	root.add_child(other)
	menu.hide()
	await _settle()
	other._hard.grab_focus()
	var was := other._hard.button_pressed
	await _pad(JOY_BUTTON_A)
	assert(other._hard.button_pressed != was)
	other.free()
	assert(_actions() == actions)
	menu.show()
	await _settle()
	var selector := menu.find_child("Language", true, false) as OptionButton
	for english in [false, true]:
		for route in [["Графика…", "graphics"], ["Настройки управления…", "ctr"], ["Совместная игра…", "coop"]]:
			var button := _button(route[0])
			if route[1] == "coop":
				assert(button.tr(button.text) == ("Co-op…" if english else "Совместная игра…"))
			button.grab_focus()
			await _key(KEY_ENTER)
			_expect(route[1])
			if route[1] == "graphics":
				var panel: CheckBox = menu._pages.graphics.details.panel
				var display: CheckBox = menu._pages.graphics.details.flight_display
				panel.grab_focus()
				panel.button_pressed = false
				await _key(KEY_TAB)
				assert(display.disabled and not display.has_focus())
				panel.button_pressed = true
				display.grab_focus()
				panel.button_pressed = false
				_expect("graphics")
				panel.button_pressed = true
			await _key(KEY_ESCAPE)
			_expect("main")
			assert(button.has_focus())
		var campaign := _button("Кампания…")
		campaign.grab_focus()
		await _key(KEY_ENTER)
		_expect("camp")
		var create := _button("Новая кампания")
		assert(create.has_focus())
		await _key(KEY_ENTER)
		_expect("newcamp")
		await _key(KEY_ESCAPE)
		assert(create.has_focus())
		var name := _slot(manual, 0)
		assert(name.clip_text and name.tooltip_text == manual)
		for column in [1, 2]:
			var action := _slot(manual, column)
			var scroll := menu._save_list.get_parent() as ScrollContainer
			action.grab_focus()
			await _settle()
			assert(scroll.scroll_vertical > 0 and scroll.get_global_rect().encloses(action.get_global_rect()))
			await _key(KEY_ENTER)
			_expect("map" if column == 1 else "log")
			if column == 2:
				var journal := menu._navigation.journal
				assert(journal.scroll_vertical == 0)
				menu._log_box.text = "В полёте\n".repeat(110)
				await _settle()
				await _key(KEY_PAGEDOWN)
				var top := journal.scroll_vertical
				assert(top > 0)
				await _key(KEY_END)
				assert(journal.scroll_vertical > top)
				var last := journal.scroll_vertical
				await _key(KEY_PAGEUP)
				assert(journal.scroll_vertical < last)
				await _key(KEY_HOME)
				assert(journal.scroll_vertical == 0)
				await _key(KEY_END)
			await _key(KEY_ESCAPE)
			var restored := _slot(manual, column)
			assert(restored.has_focus())
			assert(scroll.get_global_rect().encloses(restored.get_global_rect()))
			assert(root.get_visible_rect().encloses(restored.get_global_rect()))
		# Esc при подтверждении удаления снимает только подтверждение.
		menu._del_btn.grab_focus()
		await _key(KEY_ENTER)
		assert(menu._del_arm)
		await _key(KEY_ESCAPE)
		assert(not menu._del_arm and Campaign.list_saves().size() == 27)
		_expect("camp")
		_slot(broken, 2).grab_focus()
		await _key(KEY_ENTER)
		assert(menu._status.text.begins_with("Could not open" if english else "Не удалось открыть"))
		await _key(KEY_ESCAPE)
		assert(campaign.has_focus())
		selector.select(1 - int(english))
		selector.item_selected.emit(selector.selected)
		assert(menu._status.text.begins_with("Не удалось открыть" if english else "Could not open"))
		assert(menu._status.text.ends_with(broken))
	# Конец кампании может наступить, пока выделена кнопка ускорения.
	menu._show("plan")
	menu.plan_speed_button.grab_focus()
	menu.set_plan_data({"over": {"finished": true}}, "")
	_expect("plan")
	await _key(KEY_TAB)
	_expect("plan")
	game.queue_free()
	await _settle()
	assert(_actions() == actions)
	print("NAVIGATION_OK")
	quit()
