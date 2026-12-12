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
	for key in Scenery.OPTIONS:
		var locked := OS.get_cmdline_user_args().has(Scenery.OPTIONS[key][1])
		assert(menu.details[key].disabled == locked)
		assert(menu.details[key].button_pressed == not locked)
		if not locked:
			menu.details[key].button_pressed = false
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
	menu.free()
	print("SCENERY_OK")
	quit()
