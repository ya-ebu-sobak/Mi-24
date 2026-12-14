extends SceneTree

# Проверяем старый профиль, повторный запуск и приоритет ключей запуска.
const Graphics = preload("res://graphics_menu.gd")
const Scenery = preload("res://scenery.gd")

func _check_display(expected: bool) -> void:
	var cockpit := preload("res://cockpit.gd").new()
	assert(cockpit.build())
	assert((cockpit.flight_display != null) == expected)
	cockpit.free()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_tree()
	_check_buildings()
	_check_contacts()
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or FileAccess.file_exists(Scenery.PATH):
		quit(2)
		return
	var cfg := ConfigFile.new()
	# На старом профиле низкого качества дополнительный материал не включается сам.
	cfg.set_value("graphics", "choice", Vector2i.ZERO)
	assert(not Scenery.saved(cfg, "ground") and not Scenery.saved(cfg, "smoke"))
	cfg.set_value("graphics", "choice", "bad")
	assert(Scenery.saved(cfg, "ground"))
	cfg.set_value("graphics", "choice", Vector2i(1, 1))
	cfg.set_value("scenery", "ground", true)
	cfg.set_value("scenery", "smoke", true)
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
	assert(Scenery.land_material() is StandardMaterial3D)
	menu._choose(2)
	assert(menu.details.smoke.button_pressed == not menu.details.smoke.disabled)
	if not menu.details.smoke.disabled:
		menu.details.smoke.button_pressed = false
		assert(menu.preset.selected == 3 and not Scenery.enabled("smoke"))
		menu._choose(2)
		assert(menu.preset.selected == 2 and Scenery.enabled("smoke"))
	assert(menu.details.ground.button_pressed == not menu.details.ground.disabled)
	if not menu.details.ground.disabled:
		var material := Scenery.land_material() as ShaderMaterial
		assert(material and material.shader and material.get_shader_parameter("grain") is NoiseTexture2D)
		menu.details.ground.button_pressed = false
		assert(menu.preset.selected == 3)
		menu._choose(1)
		assert(menu.preset.selected == 1 and menu.details.ground.button_pressed)
	else:
		assert(Scenery.land_material() is StandardMaterial3D)
	menu.free()
	print("SCENERY_OK")
	quit()

func _check_tree() -> void:
	var mesh := Scenery.conifer(9.0, 2.2)
	assert(mesh.get_surface_count() == 1)
	var arrays := mesh.surface_get_arrays(0)
	assert(arrays[Mesh.ARRAY_VERTEX].size() <= 40)
	assert(arrays[Mesh.ARRAY_INDEX].size() == 32 * 3)
	var material := mesh.surface_get_material(0)
	if Scenery.enabled("ground"):
		assert(material is ShaderMaterial and material.shader)
		var atlas: Texture2D = material.get_shader_parameter("needles")
		assert(atlas and atlas.get_size() == Vector2(1024, 512))
		assert(atlas.get_image().has_mipmaps())
		assert(arrays[Mesh.ARRAY_TEX_UV].size() == arrays[Mesh.ARRAY_VERTEX].size())
	else:
		assert(material is StandardMaterial3D and material.vertex_color_use_as_albedo)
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
	if not Scenery.enabled("ground"):
		var simple := Scenery.building_atlas()
		assert(simple.has_mipmaps() and simple.get_size() == Vector2i(576, 256))
		# Окно, дверь и кровля в разных ячейках стандартной развёртки BoxMesh.
		assert(simple.get_pixel(16, 23).b > simple.get_pixel(16, 23).r)
		assert(simple.get_pixel(96, 94).v < simple.get_pixel(72, 94).v)
		assert(simple.get_pixel(192, 128).v > simple.get_pixel(202, 149).v)
		return
	var atlas := load("res://assets/scenery/facade.png") as Texture2D
	var img := atlas.get_image()
	assert(img.has_mipmaps() and img.get_size() == Vector2i(1024, 512))
	# В левой половине окна и входы, справа кровля и кладка цоколя.
	assert(img.get_pixel(50, 60).b > img.get_pixel(50, 60).r)
	assert(img.get_pixel(59, 465).v < img.get_pixel(10, 465).v)
	assert(img.get_pixel(514, 14).v > img.get_pixel(555, 35).v)
	assert(img.get_pixel(713, 442).v < img.get_pixel(799, 442).v)
	# В правом нижнем углу черепица с повтором края для фильтрации.
	var clay := img.get_pixel(927, 430)
	assert(clay.r > clay.g * 1.4 and img.get_pixel(896, 423) == img.get_pixel(1008, 423))

# Проверяем мягкие края в соседних ячейках, перекрытие трёх теней в углу
# сетки и точность положения одиночного дерева.
func _check_contacts() -> void:
	var side := Scenery.CONTACT_SIDE
	var mid := side / 2
	var points := PackedVector4Array([
		Vector4(-0.25, 0.125, 1.375, 0.0),
		Vector4(0.5, 0.25, 12.0, 8.0),
		Vector4(0.125, -0.25, 0.9375, 0.0),
		Vector4(97.125, -94.75, 1.625, 0.0),
	])
	var map := Scenery.contact_map(points)
	assert(map.get_format() == Image.FORMAT_RGBAF and not map.has_mipmaps())
	assert(map.get_width() == side and map.get_height() > side)
	assert(map.get_pixel(0, 0) == Color(0, 0, 0, 0))
	assert(map.get_pixel(mid + 1, mid - 2) == Color(97.125, -94.75, 1.625, 0.0))
	for x in [mid - 1, mid]:
		for z in [mid - 1, mid]:
			var entry := map.get_pixel(x, z)
			assert(entry.b == -1.0 and entry.g - entry.r == 3.0)
			for i in 3:
				var k := int(entry.r) + i
				assert(k >= side * side and k < side * map.get_height())
				var c := map.get_pixel(k % side, k / side)
				assert(Vector4(c.r, c.g, c.b, c.a) == points[i])
	assert(map.get_data() == Scenery.contact_map(points).get_data())
