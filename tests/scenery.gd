extends SceneTree

# Проверяем старый профиль, повторный запуск и приоритет ключей запуска.
const Graphics = preload("res://graphics_menu.gd")
const Scenery = preload("res://scenery.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or FileAccess.file_exists(Scenery.PATH):
		quit(2)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "choice", Vector2i(1, 1))
	assert(cfg.save(Scenery.PATH) == OK)
	var menu := Graphics.new()
	root.add_child(menu)
	var forced := OS.get_cmdline_user_args().has("--flight-display")
	var original := OS.get_cmdline_user_args().has("--original-panel")
	var display: CheckBox = menu.details.flight_display
	assert(display.disabled == (forced or original))
	assert(display.button_pressed == (forced and not original))
	if not display.disabled:
		display.button_pressed = true
	for key in Scenery.OPTIONS:
		var locked := OS.get_cmdline_user_args().has(Scenery.OPTIONS[key][1])
		assert(menu.details[key].disabled == locked)
		assert(menu.details[key].button_pressed == not locked)
		if not locked:
			menu.details[key].button_pressed = false
	assert(display.disabled)
	menu._choose(0)
	menu.free()
	menu = Graphics.new()
	root.add_child(menu)
	assert(menu.preset.selected == 0)
	assert(cfg.load(Scenery.PATH) == OK)
	for key in Scenery.OPTIONS:
		assert(not Scenery.enabled(key))
		assert(Scenery.saved(cfg, key) == menu.details[key].disabled)
		assert(not menu.details[key].button_pressed)
	# Старая панель блокирует экран, но не стирает его настройку.
	assert(menu.details.flight_display.disabled)
	assert(cfg.get_value("scenery", "flight_display", false) == (not forced and not original))
	_check_display(false)
	if not original:
		menu.details.panel.button_pressed = true
		assert(menu.details.flight_display.disabled == forced)
		assert(menu.details.flight_display.button_pressed)
		menu.free()
		menu = Graphics.new()
		root.add_child(menu)
		assert(menu.details.flight_display.button_pressed)
		_check_display(true)
		if not forced:
			menu.details.flight_display.button_pressed = false
			_check_display(false)
	menu.free()
	print("SCENERY_OK")
	quit()

func _check_display(expected: bool) -> void:
	var cockpit := preload("res://cockpit.gd").new()
	assert(cockpit.build())
	assert((cockpit.flight_display != null) == expected)
	cockpit.free()
