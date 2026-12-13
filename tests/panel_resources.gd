extends SceneTree

# Запускать отдельно с аргументом -- --original-panel и без него.
func _initialize() -> void:
	var cockpit := preload("res://cockpit.gd").new()
	var enabled := not OS.get_cmdline_user_args().has("--original-panel")
	const Left = preload("res://assets/mi-35m/left_console.gd")
	assert(not ResourceLoader.has_cached(cockpit.DOOR_SHADER))
	assert(not ResourceLoader.has_cached(Left.ART))
	assert(not ResourceLoader.has_cached(cockpit.PANEL_FINISH))
	assert(cockpit.build())
	assert(ResourceLoader.has_cached(Left.ART) == enabled)
	assert(ResourceLoader.has_cached(cockpit.PANEL_FINISH) == enabled)
	assert(ResourceLoader.has_cached(cockpit.PANEL_SHADER) == enabled)
	assert(ResourceLoader.has_cached(cockpit.DOOR_SHADER) == enabled)
	var body := cockpit.get_child(0) as MeshInstance3D
	var door := cockpit._cabin_surface(body.mesh, 3485, 3525)
	assert(door >= 0 and door != cockpit._panel_surface(body.mesh))
	for i in body.mesh.get_surface_count():
		var mat := body.get_surface_override_material(i)
		if enabled and i == door:
			assert(mat is ShaderMaterial and mat.shader.resource_path == cockpit.DOOR_SHADER)
		else:
			assert(mat is StandardMaterial3D)
		if body.mesh.surface_get_material(i).resource_name == cockpit.GLASS:
			assert(mat.next_pass == null and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA)
	if enabled:
		for part in ["Bezels", "LeftConsole"]:
			assert(body.get_node(part).material_override.vertex_color_is_srgb)
	var live := enabled and OS.get_cmdline_user_args().has("--flight-display")
	assert((cockpit.flight_display != null) == live)
	if live:
		var display = cockpit.flight_display
		var data := {"speed": 123.4, "alt": 405.8, "hdg": 359.9, "vs": -2.1, "col": 0.55}
		assert(display.get_parent().render_target_update_mode == SubViewport.UPDATE_DISABLED)
		display.refresh(data)
		assert(display._values == PackedInt32Array([123, 406, 0, -21, 55]))
		data.speed = 150
		display._next_ms = Time.get_ticks_msec() + 10000
		display.refresh(data)
		assert(display._values[0] == 123)
		display._next_ms = 0
		display.refresh(data)
		assert(display._values[0] == 150)
	if enabled:
		var texture := load(cockpit.PANEL_FINISH) as Texture2D
		var image := texture.get_image()
		assert(image.get_size() == Vector2i(2560, 1200))
		# У каждой шкалы справа видна светлая риска над тёмной ступицей.
		for hub: Vector2i in [Vector2i(1042, 109), Vector2i(998, 212), Vector2i(1087, 213),
				Vector2i(999, 300), Vector2i(1087, 300)]:
			var mark := image.get_pixelv((hub + Vector2i(0, -30)) * 2)
			assert(mark.get_luminance() > image.get_pixelv(hub * 2).get_luminance() + 0.3)
	cockpit.free()
	print("RESOURCES_OK")
	quit()
