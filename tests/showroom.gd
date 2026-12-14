extends SceneTree

# Проверяем импорт обеих частей, обзор из кресла и настоящий ввод окна.
func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event, true)

func _mouse(button: MouseButton, pos: Vector2, down := true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	event.position = pos
	root.push_input(event, true)

func _click(button: Button) -> void:
	var center := button.get_global_rect().get_center()
	_mouse(MOUSE_BUTTON_LEFT, center)
	_mouse(MOUSE_BUTTON_LEFT, center, false)

func _geometry(model: Node3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	var surfaces := 0
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		assert(mesh != null)
		surfaces += mesh.get_surface_count()
		# get_faces округляет почти совпавшие точки. Отдельно проверяем
		# исходные индексы и вершины, которые будут переданы рендереру.
		for surface in mesh.get_surface_count():
			var data := mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
			for j in range(0, indices.size(), 3):
				var a := verts[indices[j]]
				var b := verts[indices[j + 1]]
				var c := verts[indices[j + 2]]
				var cross := (b - a).cross(c - a)
				assert(cross.is_finite() and cross.length_squared() > 1e-18)
		faces.append_array(node.global_transform * mesh.get_faces())
	assert(faces.size() > 0 and faces.size() % 3 == 0)
	for i in range(0, faces.size(), 3):
		var area := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
		assert(area.is_finite() and area.length_squared() > 1e-18)
	print("Модель %s, треугольников %d, поверхностей %d" % [model.name, faces.size() / 3, surfaces])
	return faces

func _check_exterior(viewer, faces: PackedVector3Array) -> bool:
	viewer.select_view(viewer.View.EXTERIOR)
	# Все три колеса касаются покрытия. Проверяем каждое отдельно.
	var bottom := Vector3(INF, INF, INF)
	for point in faces:
		var wheel := 0 if point.x < -0.5 else (2 if point.x > 0.5 else 1)
		bottom[wheel] = minf(bottom[wheel], point.y)
	for i in 3:
		assert(absf(bottom[i]) < 0.005)
	# В верхних ракурсах раньше обрезались хвост и законцовки крыла.
	var camera: Camera3D = viewer.camera
	var help_y: float = viewer.ui.help.get_global_rect().position.y
	for angle in [viewer.angles, Vector2(180, 34.4), Vector2(-110, 70), Vector2(0, 86)]:
		viewer.angles = angle
		viewer._update_camera()
		for point in faces:
			assert(camera.is_position_in_frustum(point))
			assert(camera.unproject_position(point).y * root.get_visible_rect().size.y / root.size.y < help_y, "Хвост перекрыт подсказкой")
	viewer.reset_view()
	return true

# Проверяем края обоих корпусов и просвет над ними с настоящей камерой.
func _check_panel(viewer) -> void:
	var model: Node3D = viewer.get_node("Aircraft")
	var camera: Camera3D = viewer.camera
	var ui = viewer.ui
	var top: float = ui.buttons[0].get_global_rect().end.y
	var bottom: float = ui.help.get_global_rect().position.y
	var frame := root.get_visible_rect().grow(-5)
	viewer.select_view(viewer.View.PANEL)
	for corner in [Vector3(-0.412, 2.048, -4.092), Vector3(-0.407, 1.811, -4.045),
			Vector3(-0.218, 2.032, -4.121), Vector3(-0.218, 1.807, -4.081),
			Vector3(-0.102, 2.189, -4.035), Vector3(0.102, 2.189, -4.035),
			Vector3(-0.102, 2.021, -4.012), Vector3(0.102, 2.021, -4.012)]:
		var screen := camera.unproject_position(model.to_global(corner)) * root.get_visible_rect().size / Vector2(root.size)
		assert(frame.has_point(screen) and screen.y > top and screen.y < bottom,
			"Обрезан экран, окно %s, точка %s" % [root.size, screen])
	viewer.select_view(viewer.View.EXTERIOR)

func _check_released() -> void:
	for path in ["viewer.tscn", "display.tscn", "display.glb", "exterior.glb", "cabin.glb", "center.glb", "daylight.jpg", "concrete.jpg"]:
		assert(not ResourceLoader.has_cached("res://showroom/" + path), "Остался ресурс " + path)

func _wait_for_model(room) -> void:
	var start := Time.get_ticks_msec()
	while not room.viewer:
		if Time.get_ticks_msec() - start > 30000:
			push_error("Не дождались загрузки модели")
			quit(1)
			return
		await process_frame
	await process_frame
	await process_frame

# Проверяем сам импорт до показа модели. В просмотре те же свойства
# устанавливаются и для старых импортов, поэтому там ошибку уже не заметить.
func _check_paint() -> void:
	var model: Node = load("res://showroom/display.glb").instantiate()
	var total := 0
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		assert(mesh)
		for i in mesh.get_surface_count():
			var material := mesh.surface_get_material(i) as StandardMaterial3D
			assert(material)
			assert(material.vertex_color_use_as_albedo == ((mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR) != 0))
			assert(material.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC)
			total += 1
	assert(total > 0)
	model.free()

func _check_display(menu, option: OptionButton) -> void:
	var room = menu.showroom
	# За одним Esc может сразу последовать выбор другой модели.
	option.item_selected.emit(1)
	_key(KEY_ESCAPE)
	option.select(2)
	option.item_selected.emit(2)
	assert(room.visible and option.selected == 0)
	await _wait_for_model(room)
	var viewer = room.viewer
	assert(viewer.exterior_only and room.ui.buttons[0].button_pressed)
	assert("Су-30" in room.ui.title.text)
	assert(not ResourceLoader.has_cached("res://showroom/cabin.glb"))
	var model: Node3D = viewer.get_node("Aircraft/Exterior")
	var faces := _geometry(model)
	assert(faces.size() > 120000 and _check_exterior(viewer, faces))
	var start: Transform3D = viewer.camera.transform
	for i in 4:
		_key(KEY_1 + i)
		assert(viewer.view == i and viewer.ui.buttons[i].button_pressed)
		assert((viewer.camera.transform != start) == (i > 0))
		for point in faces:
			assert(viewer.camera.is_position_in_frustum(point))
	_click(viewer.ui.buttons[0])
	_key(KEY_UP)
	_key(KEY_PLUS)
	assert(viewer.zoom > 1.0 and viewer.camera.transform != start)
	_key(KEY_R)
	assert(viewer.camera.transform.is_equal_approx(start))
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	assert(menu._inspect_30.has_focus() and menu.Aircraft.current == 0 and option.selected == 0)
	_check_released()

func _run() -> void:
	root.size = Vector2i(1280, 720)
	_check_paint()
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var menu = game.menu
	var room = menu.showroom
	var option := menu.find_child("Aircraft", true, false) as OptionButton
	_check_released()
	assert(room.viewer == null and root.disable_3d)
	var env := root.world_3d.environment
	var old_cam := root.get_camera_3d()
	await process_frame
	await process_frame
	# Вход из списка и быстрый Esc во время фоновой загрузки.
	option.select(1)
	option.item_selected.emit(1)
	assert(room.visible and not room._pending.is_empty() and option.selected == 0)
	_key(KEY_ESCAPE)
	assert(not room.visible and not game.started and menu._pages.main.is_visible_in_tree())
	await process_frame
	await process_frame
	_click(menu._inspect)
	await _wait_for_model(room)
	var viewer = room.viewer
	assert(OS.low_processor_usage_mode and not game.sim.can_process())
	assert(room.stage.world_3d != root.world_3d and viewer.get_world_3d() == room.stage.world_3d)
	assert(root.disable_3d and room.stage.get_camera_3d() == viewer.camera)
	assert(viewer.view == viewer.View.COCKPIT and viewer.ui.buttons[1].button_pressed)
	# Центр исходного кадра выше приборной панели, по линии горизонта.
	assert(absf(viewer.camera.global_basis.z.y) < 0.001)
	var top: Vector3 = viewer.get_node("Aircraft").to_global(Vector3(0, 2.23, -4.04))
	assert(viewer.camera.unproject_position(top).y > root.size.y * 0.54)
	var ui = viewer.ui
	var camera: Camera3D = viewer.camera
	assert(viewer._trim.visible and viewer._trim.mesh.get_surface_count() == 1)
	var trim: PackedVector3Array = viewer._trim.mesh.get_faces()
	assert(trim.size() > 0)
	for i in range(0, trim.size(), 3):
		var area := (trim[i + 1] - trim[i]).cross(trim[i + 2] - trim[i])
		assert(area.is_finite() and area.length_squared() > 1e-18)
	for i in 10:
		_key(KEY_RIGHT)
	assert(absf(camera.global_basis.y.y - 1.0) < 0.001 and absf(camera.global_basis.x.y) < 0.001)
	_key(KEY_R)
	var exterior := _geometry(viewer.get_node("Aircraft/Exterior"))
	var cabin := TriangleMesh.new()
	assert(cabin.create_from_faces(_geometry(viewer.get_node("Aircraft/Cabin"))))
	assert(_check_exterior(viewer, exterior) and not viewer._trim.visible)
	var center := _geometry(viewer.get_node("Aircraft/Center"))
	assert(center.size() > 4500)
	_check_panel(viewer)
	for i in [1, 2, 3]:
		_key([KEY_1, KEY_2, KEY_3, KEY_4][i])
		assert(viewer.view == i and ui.buttons[i].button_pressed)
		var eye := camera.global_position
		var hit := cabin.intersect_segment(eye, eye - camera.global_basis.z * 1.2)
		if i == viewer.View.COCKPIT:
			assert(hit.is_empty() or eye.distance_to(hit.position) > 0.6)
		else:
			assert(not hit.is_empty() and eye.distance_to(hit.position) > 0.25)
	# На нижнем пределе обзора кресла козырёк раньше заслонял середину кадра.
	var seat_home := camera.transform
	for i in 10:
		_key(KEY_DOWN)
	var seat_eye := camera.global_position
	var seat_hit := cabin.intersect_segment(seat_eye, seat_eye - camera.global_basis.z * 1.5)
	assert(not seat_hit.is_empty() and seat_eye.distance_to(seat_hit.position) > 0.45)
	_key(KEY_R)
	assert(camera.transform.is_equal_approx(seat_home))
	_click(ui.buttons[0])
	assert(viewer.view == 0 and ui.buttons[0].button_pressed)
	var home := camera.transform
	var pos := root.get_visible_rect().get_center()
	_mouse(MOUSE_BUTTON_LEFT, pos)
	var drag := InputEventMouseMotion.new()
	drag.position = pos
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(260, -90)
	root.push_input(drag, true)
	_mouse(MOUSE_BUTTON_LEFT, pos, false)
	assert(not viewer.dragging and camera.transform != home)
	_mouse(MOUSE_BUTTON_WHEEL_UP, pos)
	_mouse(MOUSE_BUTTON_WHEEL_UP, pos, false)
	assert(viewer.zoom > 1.0)
	_click(ui.restore)
	assert(camera.transform.is_equal_approx(home) and viewer.zoom == 1.0)
	_key(KEY_LEFT)
	_key(KEY_MINUS)
	assert(camera.transform != home and viewer.zoom < 1.0)
	_key(KEY_R)
	assert(camera.transform.is_equal_approx(home))
	assert("Из кабины" in ui.buttons[1].text)
	_key(KEY_H)
	assert(not ui.visible)
	_key(KEY_H)
	assert(ui.visible)
	var sun: DirectionalLight3D = viewer.find_children("*", "DirectionalLight3D", true, false).front()
	for size in [Vector2i(1024, 768), Vector2i(2560, 1080), Vector2i(720, 1280)]:
		root.size = size
		await process_frame
		_check_panel(viewer)
		# Даже в вертикальном окне тень должна покрывать весь самолёт.
		for vertex in exterior:
			assert(camera.is_position_in_frustum(vertex))
			assert(camera.position.distance_to(vertex) < sun.directional_shadow_max_distance)
		var frame := root.get_visible_rect()
		await process_frame
		var previous := Rect2()
		for button in [ui.title, ui.buttons[0], ui.buttons[1], ui.buttons[2], ui.buttons[3], ui.restore, ui.back, ui.help]:
			var box: Rect2 = button.get_global_rect()
			assert(frame.encloses(box) and not previous.intersects(box))
			previous = box
	# Закрытие освобождает ресурсы и восстанавливает выбранную машину.
	var ref: WeakRef = weakref(viewer)
	var previous_stage: WeakRef = weakref(room.stage)
	_click(ui.back)
	await process_frame
	await process_frame
	assert(room.texture == null and not room.visible and menu._inspect.has_focus())
	assert(not ref.get_ref() and not previous_stage.get_ref())
	_check_released()
	assert(env == root.world_3d.environment and old_cam == root.get_camera_3d())
	assert(not game.started and menu.Aircraft.current == 0 and option.selected == 0)
	root.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	await _check_display(menu, option)
	TranslationServer.set_locale("en")
	_click(menu._inspect_30)
	await _wait_for_model(room)
	assert(room.viewer.exterior_only and "Side" in room.ui.buttons[1].text)
	assert(room.ui.title.tr(room.ui.title.text).strip_edges() == "Su-30")
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check_released()
	# Быстрое открытие основной модели после выбора другой.
	menu._inspect_30.pressed.emit()
	_key(KEY_ESCAPE)
	option.item_selected.emit(1)
	await _wait_for_model(room)
	assert("Cockpit" in room.ui.buttons[1].text and room.viewer.view == 1)
	_key(KEY_H)
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	assert(not room.visible and room.viewer == null and root.disable_3d)
	# Если вернулись до готовности, фоновый запрос должен погаснуть сам.
	menu._inspect.pressed.emit()
	assert(room._bar.visible and not room._pending.is_empty())
	_key(KEY_ESCAPE)
	while not room._pending.is_empty():
		await process_frame
	assert(not room.visible and not room.stage)
	_check_released()
	menu._select(menu.Mode.BATTLE, "")
	assert(game.started and game.view.cam.current and not root.disable_3d)
	game.to_menu()
	# Звук вылета останавливается в аудиопотоке.
	await create_timer(0.25).timeout
	game.queue_free()
	await process_frame
	await process_frame
	print("SHOWROOM_OK")
	quit()
