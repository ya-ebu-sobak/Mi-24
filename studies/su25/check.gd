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

func _run() -> void:
	var viewer = load("res://viewer.tscn").instantiate()
	root.size = Vector2i(1280, 720)
	root.add_child(viewer)
	await process_frame
	await process_frame
	var ui = viewer.get_node("Controls")
	var camera: Camera3D = viewer.camera
	var exterior := _geometry(viewer.get_node("Exterior"))
	var cabin := TriangleMesh.new()
	assert(cabin.create_from_faces(_geometry(viewer.get_node("Cabin"))))
	var bottom := INF
	for vertex in exterior:
		bottom = minf(bottom, vertex.y)
		assert(camera.is_position_in_frustum(vertex))
	assert(absf(bottom) < 0.005)
	for i in [1, 2, 3]:
		_key([KEY_1, KEY_2, KEY_3, KEY_4][i])
		assert(viewer.view == i and ui.buttons[i].button_pressed)
		var eye := camera.global_position
		var hit := cabin.intersect_segment(eye, eye - camera.global_basis.z * 1.2)
		assert(not hit.is_empty() and eye.distance_to(hit.position) > 0.25)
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
	for size in [Vector2i(1024, 768), Vector2i(2560, 1080)]:
		root.size = size
		await process_frame
		var frame := root.get_visible_rect()
		var previous := Rect2()
		for button in [ui.title, ui.buttons[0], ui.buttons[1], ui.buttons[2], ui.buttons[3], ui.restore, ui.language, ui.help]:
			var box: Rect2 = button.get_global_rect()
			assert(frame.encloses(box) and not previous.intersects(box))
			previous = box
	print("STUDY_OK")
	quit()
