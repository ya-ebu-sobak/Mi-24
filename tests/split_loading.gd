extends SceneTree

const Preview = preload("res://split/preview.gd")
const Graphics = preload("res://graphics_menu.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or FileAccess.file_exists(Graphics.PATH):
		quit(2)
		return
	var cfg := ConfigFile.new()
	for pair in [[Vector2i(1, 1), 0.85, Viewport.MSAA_2X], [Vector2i(-1, 9), 1.0, Viewport.MSAA_DISABLED]]:
		cfg.set_value("graphics", "choice", pair[0])
		assert(cfg.save(Graphics.PATH) == OK)
		var preview := Preview.new()
		root.add_child(preview)
		assert(is_equal_approx(root.scaling_3d_scale, pair[1]) and root.msaa_3d == pair[2])
		assert(preview.curtain.visible and not preview.loaded)
		preview.start("user://missing.hgt")
		assert(preview.preparing())
		var escape := InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.pressed = true
		preview._unhandled_key_input(escape)
		root.remove_child(preview)
		assert(not preview.preparing() and preview.world._hs.is_empty())
		preview.free()
	print("SPLIT_LOADING_OK")
	quit()
