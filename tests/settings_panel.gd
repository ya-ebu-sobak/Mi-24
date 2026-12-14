extends SceneTree

# Окно F1 при 1280×720, в том числе с длинным списком осей без физического устройства.
class Pad extends "res://ctl.gd":
	var connected := false
	func device() -> int:
		return 0 if connected else -1
	func device_name() -> String:
		return "Test" if connected else tr("джойстик не найден")
	func raw(_axis: int) -> float:
		return 0.0

func _initialize() -> void:
	call_deferred("_run")

func _settle() -> void:
	for i in 4:
		await process_frame

func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		root.push_input(key, true)
	await _settle()

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game._begin(false)
	game.set_process(false)
	game.set_physics_process(false)
	var hud = game.view.hud
	var panel: PanelContainer = hud.menu
	var pad := Pad.new()
	hud.ctl = pad
	hud._monitor.ctl = pad
	for language in ["ru", "en"]:
		TranslationServer.set_locale(language)
		await _key(KEY_F1)
		assert(hud.menu.close.has_focus() and not hud._monitor.is_processing())
		await _key(KEY_TAB)
		assert(hud.dev_btn.has_focus())
		hud.dz_slider.value = 0.13
		assert(hud._dead_zone.text == "13%")
		for connected in [true, false]:
			pad.connected = connected
			await _settle()
			assert(hud._monitor.is_processing() == connected)
			assert(root.get_visible_rect().encloses(panel.get_global_rect()))
			assert(hud.menu.body.size.x <= hud.menu.scroll.size.x + 1)
			hud._log_entry.grab_focus()
			await _settle()
			assert(hud.menu.scroll.get_global_rect().encloses(hud._log_entry.get_global_rect()))
			assert(panel.get_global_rect().encloses(hud.menu.close.get_global_rect()))
			if connected:
				assert(hud.menu.scroll.scroll_vertical > 0)
				hud.bind_btns.rol.grab_focus()
		await _key(KEY_ENTER)
		assert(hud.log_overlay.visible and not hud.center.visible and hud._log_close.has_focus())
		hud.log_box.text = "…\n".repeat(80)
		await _settle()
		await _key(KEY_END)
		assert(hud._journal.scroll_vertical > 0)
		await _key(KEY_HOME)
		assert(hud._journal.scroll_vertical == 0)
		await _key(KEY_ENTER)
		assert(hud._log_entry.has_focus() and hud.center.visible)
		hud._map_entry.grab_focus()
		await _key(KEY_ENTER)
		assert(hud._map_close.has_focus() and not hud.center.visible)
		await _key(KEY_ENTER)
		assert(hud._map_entry.has_focus() and hud.center.visible)
		hud.menu.close.grab_focus()
		await _key(KEY_ENTER)
		assert(not hud.menu_open and not hud._monitor.is_processing())
	# В маленьком окне Escape сначала закрывает вложенную страницу и
	# возвращает фокус на её кнопку. Следующее нажатие закрывает настройки.
	root.size = Vector2i(800, 450)
	await _key(KEY_F1)
	for entry: Button in [hud._log_entry, hud._map_entry]:
		entry.grab_focus()
		await _key(KEY_ENTER)
		assert(hud.menu_open and not hud.center.visible)
		await _key(KEY_ESCAPE)
		assert(hud.menu_open and hud.center.visible and entry.has_focus())
		assert(not hud.log_overlay.visible and not hud.map_overlay.visible)
	await _key(KEY_ESCAPE)
	assert(not hud.menu_open)
	game.to_menu()
	await create_timer(0.4).timeout
	game.free()
	print("SETTINGS_OK")
	quit()
