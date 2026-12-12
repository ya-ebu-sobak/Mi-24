extends SceneTree

# Проверяем старый профиль, повторный запуск и приоритет ключей запуска.
const Graphics = preload("res://graphics_menu.gd")
const Scenery = preload("res://scenery.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_tree()
	_check_buildings()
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

func _check_tree() -> void:
	var mesh := Scenery.conifer(9.0, 2.2)
	assert(mesh.get_surface_count() == 1)
	var arrays := mesh.surface_get_arrays(0)
	assert(arrays[Mesh.ARRAY_VERTEX].size() <= 40)
	assert(arrays[Mesh.ARRAY_INDEX].size() == 32 * 3)
	var faces := mesh.get_faces()
	for i in range(0, faces.size(), 3):
		assert((faces[i+1] - faces[i]).cross(faces[i+2] - faces[i]).length_squared() > 0.0001)
	assert(mesh.get_aabb().position.y == -4.5 and mesh.get_aabb().end.y == 4.5)
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		var point: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		var normal: Vector3 = arrays[Mesh.ARRAY_NORMAL][i]
		assert(normal.is_normalized() and normal.y >= -0.001)
		assert(Vector2(point.x, point.z).length() <= 2.201)

func _check_buildings() -> void:
	var img := Scenery.building_atlas()
	assert(img.has_mipmaps() and img.get_size() == Vector2i(576, 256))
	# Окно, дверь и кровля в разных ячейках стандартной развёртки BoxMesh.
	assert(img.get_pixel(16, 23).b > img.get_pixel(16, 23).r)
	assert(img.get_pixel(96, 94).v < img.get_pixel(72, 94).v)
	assert(img.get_pixel(192, 128).v > img.get_pixel(202, 149).v)
