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
		faces.append_array(node.global_transform * mesh.get_faces())
	assert(faces.size() > 0 and faces.size() % 3 == 0)
	for i in range(0, faces.size(), 3):
		var area := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i])
		assert(area.is_finite() and area.length_squared() > 1e-18)
	print("Модель %s, треугольников %d, поверхностей %d" % [model.name, faces.size() / 3, surfaces])
	return faces

func _check_exterior(viewer, faces: PackedVector3Array) -> bool:
	# Все три колеса касаются покрытия. Проверяем каждое отдельно.
	var bottom := Vector3(INF, INF, INF)
	for point in faces:
		var wheel := 0 if point.x < -0.5 else (2 if point.x > 0.5 else 1)
		bottom[wheel] = minf(bottom[wheel], point.y)
	for i in 3:
		assert(absf(bottom[i]) < 0.005)
	# В верхних ракурсах раньше обрезались хвост и законцовки крыла.
	var camera: Camera3D = viewer.camera
	var help_y: float = viewer.get_node("Controls").help.get_global_rect().position.y
	for angle in [viewer.angles, Vector2(180, 34.4), Vector2(-110, 70), Vector2(0, 86)]:
		viewer.angles = angle
		viewer._update_camera()
		for point in faces:
			assert(camera.is_position_in_frustum(point))
			assert(camera.unproject_position(point).y < help_y, "Хвост перекрыт подсказкой")
	viewer.reset_view()
	return true

# Проверяем края обоих корпусов и просвет над ними с настоящей камерой.
func _check_panel(viewer) -> void:
	var model: Node3D = viewer.get_node("Aircraft")
	var camera: Camera3D = viewer.camera
	var ui = viewer.get_node("Controls")
	var top: float = ui.buttons[0].get_global_rect().end.y
	var bottom: float = ui.help.get_global_rect().position.y
	var frame := root.get_visible_rect().grow(-5)
	for view in [viewer.View.COCKPIT, viewer.View.PANEL]:
		viewer.select_view(view)
		for corner in [Vector3(-0.412, 2.048, -4.092), Vector3(-0.407, 1.811, -4.045),
				Vector3(-0.218, 2.032, -4.121), Vector3(-0.218, 1.807, -4.081),
				Vector3(-0.102, 2.189, -4.035), Vector3(0.102, 2.189, -4.035),
				Vector3(-0.102, 2.021, -4.012), Vector3(0.102, 2.021, -4.012)]:
			var screen := camera.unproject_position(model.to_global(corner))
			assert(frame.has_point(screen) and screen.y > top and screen.y < bottom,
				"Обрезан экран, вид %d, окно %s, точка %s" % [view, root.size, screen])
	viewer.select_view(viewer.View.EXTERIOR)

func _run() -> void:
	var viewer = load("res://viewer.tscn").instantiate()
	root.size = Vector2i(1280, 720)
	root.add_child(viewer)
	await process_frame
	await process_frame
	var ui = viewer.get_node("Controls")
	var camera: Camera3D = viewer.camera
	var exterior := _geometry(viewer.get_node("Aircraft/Exterior"))
	var cabin := TriangleMesh.new()
	assert(cabin.create_from_faces(_geometry(viewer.get_node("Aircraft/Cabin"))))
	assert(_check_exterior(viewer, exterior))
	var center := _geometry(viewer.get_node("Aircraft/Center"))
	assert(center.size() > 4500)
	_check_panel(viewer)
	for i in [1, 2, 3]:
		_key([KEY_1, KEY_2, KEY_3, KEY_4][i])
		assert(viewer.view == i and ui.buttons[i].button_pressed)
		var eye := camera.global_position
		var hit := cabin.intersect_segment(eye, eye - camera.global_basis.z * 1.2)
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
	assert(viewer.zoom > 1.0)
	_click(ui.restore)
	assert(camera.transform.is_equal_approx(home) and viewer.zoom == 1.0)
	_key(KEY_LEFT)
	_key(KEY_MINUS)
	assert(camera.transform != home and viewer.zoom < 1.0)
	_key(KEY_R)
	assert(camera.transform.is_equal_approx(home))
	_click(ui.language)
	assert(ui.english and "Cockpit" in ui.buttons[1].text)
	_key(KEY_L)
	assert(not ui.english and "Кабина" in ui.buttons[1].text)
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
		for language in 2:
			await process_frame
			var previous := Rect2()
			for button in [ui.title, ui.buttons[0], ui.buttons[1], ui.buttons[2], ui.buttons[3], ui.restore, ui.language, ui.help]:
				var box: Rect2 = button.get_global_rect()
				assert(frame.encloses(box) and not previous.intersects(box))
				previous = box
			_key(KEY_L)
	print("STUDY_OK")
	quit()
