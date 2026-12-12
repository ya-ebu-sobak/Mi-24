extends SceneTree

# Запускать отдельно с аргументом -- --original-panel и без него.
func _initialize() -> void:
	var cockpit := preload("res://cockpit.gd").new()
	var enabled := not OS.get_cmdline_user_args().has("--original-panel")
	assert(not ResourceLoader.has_cached(cockpit.PANEL_FINISH))
	assert(cockpit.build())
	assert(ResourceLoader.has_cached(cockpit.PANEL_FINISH) == enabled)
	assert(ResourceLoader.has_cached(cockpit.PANEL_SHADER) == enabled)
	cockpit.free()
	print("RESOURCES_OK")
	quit()
