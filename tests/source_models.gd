extends SceneTree

# Сверяем импорт с самими моделями, в том числе после добавления рельефа.
# Эталоны формирует tools/gallery/source_digest.py независимо от Godot.
const Signature = preload("res://tests/source_digest.gd")
const Aircraft = preload("res://aircraft.gd")
const Room = preload("res://showroom/showroom.gd")

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)

func _loaded(room: Room) -> void:
	while not room._pending.is_empty():
		await process_frame
	await process_frame
	await process_frame

func _glass(relief: Node3D, material: StandardMaterial3D, tandem: bool) -> void:
	var glass := relief.get_node("Glazing") as MeshInstance3D
	var finish := glass.get_active_material(0) as ShaderMaterial
	assert(finish and finish.get_shader_parameter("paint") == material.albedo_texture)
	if tandem:
		assert(finish.get_shader_parameter("surface_map") == material.roughness_texture)
		assert(finish.get_shader_parameter("use_surface_map"))
	var arrays := glass.mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in positions.size():
		assert(positions[i].is_finite() and normals[i].is_normalized())
		# При увеличении читаем окрестность 4×4. Она целиком внутри атласа.
		var texel := uv[i] * material.albedo_texture.get_size()
		assert(Rect2(Vector2.ZERO, material.albedo_texture.get_size()).grow(-2).has_point(texel))
	for i in range(0, faces.size(), 3):
		var a := positions[faces[i]]
		var normal := (positions[faces[i + 2]] - a).cross(positions[faces[i + 1]] - a)
		assert(normal.normalized().dot(normals[faces[i]]) > 0.99)

func _finish(body: MeshInstance3D, material: StandardMaterial3D, enabled: bool) -> void:
	# Меняется только назначение на экземпляре и только внутри.
	assert(body.mesh.surface_get_material(0) == material)
	if enabled:
		var finish := body.get_active_material(0) as ShaderMaterial
		assert(finish and finish.get_shader_parameter("dye") == material.albedo_texture)
		assert(finish.get_shader_parameter("mesh_normal") == material.normal_texture)
		assert(finish.get_shader_parameter("surface") == material.metallic_texture)
	else:
		assert(body.get_active_material(0) == material)

func _verify(room: Room, tandem: bool, raw_glb := false) -> void:
	var viewer := room.viewer
	assert(viewer and viewer.from_assets and viewer.exterior_only == tandem)
	var original := viewer.get_node("Aircraft/Exterior") as Node3D
	var relief := viewer.get_node("Aircraft/Relief") as Node3D
	assert(relief.visible and relief.has_node("Glazing"))
	assert(not original.is_ancestor_of(relief))
	assert(relief.transform == (Transform3D.IDENTITY if tandem else original.transform))
	assert(relief.get_node("Glazing").transform == Transform3D.IDENTITY)
	assert(not ResourceLoader.has_cached("res://showroom/cabin.glb"))
	assert(not ResourceLoader.has_cached("res://showroom/display.glb"))
	var expected := Signature.GLB_SHA256 if tandem else Signature.OBJ_SHA256
	assert(Signature.geometry(original, tandem) == expected)
	var part := "fuselage" if tandem else "vehicle#cockpit_58"
	var body := original.find_child(part, true, false) as MeshInstance3D
	var material := body.mesh.surface_get_material(0) as StandardMaterial3D
	_glass(relief, material, tandem)
	var floor_y := INF
	var contacts: Array[Vector3] = []
	for item: MeshInstance3D in original.find_children("*", "MeshInstance3D", true, false):
		for index in item.mesh.get_surface_count():
			var vertices: PackedVector3Array = item.mesh.surface_get_arrays(index)[Mesh.ARRAY_VERTEX]
			for point in item.global_transform * vertices:
				floor_y = minf(floor_y, point.y)
				if not tandem and absf(point.y) < 0.00002 and not contacts.has(point):
					contacts.append(point)
	if raw_glb:
		var paint := material.albedo_texture
		assert(paint and paint.get_size() == Vector2(4096, 4096))
		assert(paint.get_image().get_mipmap_count() == 12)
	# Низ модели касается либо пола, либо обеих площадок над полом.
	assert(absf(floor_y) < 0.00002)
	var stands := viewer.get_node_or_null("Pedestals") as MeshInstance3D
	if tandem:
		assert(not stands)
	else:
		assert(stands and stands.mesh.get_surface_count() == 1)
		var bounds := stands.get_aabb()
		assert(absf(bounds.end.y - floor_y) < 0.00002)
		assert(bounds.position.y < -1.0 and not original.is_ancestor_of(stands))
		assert(contacts.size() == 3)
		var expected_contacts := contacts.duplicate()
		var faces := stands.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			assert((b - a).cross(c - a).length_squared() > 1.0e-12)
			for point in contacts:
				var hit: Variant = Geometry3D.ray_intersects_triangle(point + Vector3.UP, Vector3.DOWN, a, b, c)
				if hit != null and point.distance_to(hit) < 0.00002:
					expected_contacts.erase(point)
		assert(expected_contacts.is_empty())
	var ui := room.ui
	assert(ui.buttons.size() == (8 if tandem else 5))
	for i in ui.buttons.size():
		_key(KEY_1 + i)
		assert(ui.buttons[i].button_pressed and viewer.view == i)
		assert(viewer.camera.transform.is_finite())
		var inside := i >= 5 if tandem else i in [1, 2, 3]
		_finish(body, material, inside)
		var home := viewer.camera.transform
		_key(KEY_V)
		assert(not relief.visible and not ui.details.button_pressed)
		_finish(body, material, false)
		if i == (6 if tandem else 2):
			assert(Signature.geometry(original, tandem) == expected)
		assert(viewer.camera.transform == home)
		_key(KEY_V)
		assert(relief.visible and ui.details.button_pressed)
		_finish(body, material, inside)
		_key(KEY_RIGHT)
		assert(viewer.camera.transform != home)
		_key(KEY_R)
		assert(viewer.camera.transform.is_equal_approx(home))
	_key(KEY_KP_8 if tandem else KEY_KP_3)
	assert(viewer.view == (7 if tandem else 2))
	for size in [Vector2i(800, 450), Vector2i(360, 640), Vector2i(2560, 1080), Vector2i(1280, 720)]:
		root.size = size
		for frame in 3:
			await process_frame
		var boxes: Array[Rect2] = []
		for control: Control in [ui.title, ui.restore, ui.back, ui.details, ui.help] + ui.buttons:
			var rect := control.get_global_rect()
			assert(root.get_visible_rect().grow(1).encloses(rect), str(size, rect))
			for other in boxes:
				assert(not rect.intersects(other), str(size, rect, other))
			boxes.append(rect)
	var mesh: WeakRef = weakref(relief)
	var asset: WeakRef = weakref(original)
	_key(KEY_ESCAPE)
	for frame in 4:
		await process_frame
	assert(not room.visible and not room.stage and not room.viewer and not room._source)
	assert(not mesh.get_ref() and not asset.get_ref())

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var args := OS.get_cmdline_user_args()
	var folder := ""
	for arg in args:
		if arg.begins_with("--models="):
			folder = arg.trim_prefix("--models=")
	var menu = load("res://menu.gd").new()
	root.add_child(menu)
	var room: Room = menu.showroom
	await process_frame
	for id in [Aircraft.Id.SU25, Aircraft.Id.SU30]:
		var tandem: bool = id == Aircraft.Id.SU30
		var info := Aircraft.info(id)
		var original: String = info.models[0]
		var path := Aircraft.showroom(id)
		var asset := original.trim_prefix("res://")
		# В Windows папка может содержать полную копию репозитория,
		# включая gallery.tscn и .import без ресурсов редактора.
		assert(Aircraft._showroom_path(info, "user://missing") == info.showroom)
		if folder:
			path = Aircraft._showroom_path(info, folder)
			assert(path == folder.path_join(asset))
		elif OS.has_feature("editor") and FileAccess.file_exists(original):
			var project := ProjectSettings.globalize_path("res://")
			assert(Aircraft._showroom_path(info, project) == project.path_join(asset))
		if path == info.showroom:
			# В обычной самостоятельной сборке исходные файлы отсутствуют.
			assert(not args.has("--require-models") and not folder and ResourceLoader.exists(path))
			continue
		TranslationServer.set_locale("en" if tandem else "ru")
		if folder:
			room.open(path)
		else:
			var button: Button = menu._inspect_30 if tandem else menu._inspect
			button.pressed.emit()
		assert(room.visible and not room._pending.is_empty())
		await _loaded(room)
		await _verify(room, tandem, path.ends_with(".glb"))
		if tandem and not folder and ResourceLoader.exists(original):
			# В Windows GLB читается напрямую, без импортёра редактора.
			room.open(original)
			await _loaded(room)
			await _verify(room, true, true)
		assert(Aircraft.current == Aircraft.Id.MI24)
		assert(not ResourceLoader.has_cached(original))
	# Esc во время разбора архива и немедленный выбор другой сцены.
	if args.has("--require-models"):
		var archive: String = Aircraft.info(Aircraft.Id.SU25).models[0]
		if folder:
			archive = folder.path_join(archive.trim_prefix("res://"))
		room.open(archive)
		assert(room._source and room._pending == archive)
		_key(KEY_ESCAPE)
		room.open("res://showroom/display.tscn")
		await _loaded(room)
		assert(room.viewer and room.viewer.exterior_only and not room.viewer.from_assets)
		assert(not room._source and room._pending.is_empty())
		_key(KEY_ESCAPE)
		await process_frame
	# Не подменяем повреждённую модель похожей. Должен остаться выход в меню.
	for suffix in ["zip", "glb"]:
		var file := FileAccess.create_temp(FileAccess.READ_WRITE, "mi24-gallery-", suffix)
		assert(file)
		file.store_string("invalid")
		file.flush()
		room.open(file.get_path_absolute())
		await _loaded(room)
		assert(room.visible and not room.viewer and room._back.visible and not room._bar.visible)
		_key(KEY_ESCAPE)
		assert(not room.visible and not room._source)
	# При выходе во время загрузки забираем и дочернюю сцену.
	var probe := Room.new()
	root.add_child(probe)
	probe.open("res://showroom/viewer.tscn")
	var child := probe._child_scene
	assert(child == "res://showroom/cabin.glb")
	probe.free()
	await process_frame
	assert(ResourceLoader.load_threaded_get_status(child) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE)
	menu.queue_free()
	await process_frame
	print("SOURCES_OK")
	quit()
