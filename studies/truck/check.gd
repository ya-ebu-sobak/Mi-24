extends SceneTree

# После импорта GLB: godot --headless -s check.gd
# Оси Godot в метрах. В дальней модели нет выступающих боковых зеркал.
const EDGE_TOLERANCE := Vector3(0.28, 0.08, 0.08)
var errors := PackedStringArray()

class Stats:
	var surfaces := 0
	var triangles := 0
	var degenerate := 0
	var low := Vector3.INF
	var high := -Vector3.INF

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var close := _model("near")
	var distant := _model("far")
	if close and distant:
		var delta := (close.low - distant.low).abs().max((close.high - distant.high).abs())
		for axis in 3:
			if delta[axis] > EDGE_TOLERANCE[axis]:
				errors.append("Расхождение по оси %s на %.4f м" % ["XYZ"[axis], delta[axis]])
		if distant.triangles >= close.triangles:
			errors.append("В far.glb должно быть меньше треугольников, чем в near.glb")
		_check_viewer()
	if not errors.is_empty():
		for reason in errors:
			printerr("Ошибка проверки: ", reason)
		quit(1)
		return
	print("STUDY_OK")
	quit(0)

func _model(label: String) -> Stats:
	var path := "res://%s.glb" % label
	if not ResourceLoader.exists(path):
		errors.append(path + ": нет модели или не выполнен импорт")
		return null
	var scene := load(path) as PackedScene
	if scene == null or not scene.can_instantiate():
		errors.append(path + ": повреждена сцена")
		return null
	var model := scene.instantiate()
	var stats := Stats.new()
	_visit(model, Transform3D.IDENTITY, stats, label)
	model.free()
	if not stats.low.is_finite() or not stats.high.is_finite() or stats.triangles < 1:
		errors.append(label + ": геометрия отсутствует или повреждена")
		return null
	var size := stats.high - stats.low
	var center := (stats.high + stats.low) * 0.5
	print("Модель %s поверхностей=%d треугольников=%d вырожденных=%d размер=%s мин=%s макс=%s" %
			[label, stats.surfaces, stats.triangles, stats.degenerate, size, stats.low, stats.high])
	if stats.triangles != (8682 if label == "near" else 244):
		errors.append(label + ": число треугольников не совпадает с подписью")
	if stats.surfaces != 2:
		errors.append(label + ": ожидались две поверхности (кузов и стекло)")
	if stats.degenerate > 0:
		errors.append(label + ": вырожденные треугольники")
	if absf(stats.low.y) > 0.005:
		errors.append(label + ": низ колёс должен быть на Y=0")
	if maxf(absf(center.x), absf(center.z)) > 0.03:
		errors.append(label + ": центр смещён относительно X=Z=0")
	var expected := Vector3(2.78 if label == "near" else 2.38, 3.49, 6.90)
	if not size.is_finite():
		errors.append(label + ": некорректные размеры")
	if (size - expected).length() > 0.25:
		errors.append(label + ": проверьте масштаб и оси, ожидаемые размеры " + str(expected))
	return stats

func _visit(node: Node, parent: Transform3D, stats: Stats, label: String) -> void:
	var pose := parent
	if node is Node3D:
		pose = parent * node.transform
	if node is MeshInstance3D:
		var mesh := node.mesh as ArrayMesh
		if mesh == null:
			errors.append(label + ": нет сетки ArrayMesh")
		else:
			stats.surfaces += mesh.get_surface_count()
			for s in mesh.get_surface_count():
				_surface(mesh, s, pose, stats, "%s/%s/%d" % [label, node.name, s])
	for child in node.get_children():
		_visit(child, pose, stats, label)

func _surface(mesh: ArrayMesh, s: int, pose: Transform3D, stats: Stats, label: String) -> void:
	if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
		errors.append(label + ": ожидались треугольники")
		return
	var arrays := mesh.surface_get_arrays(s)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var p := pose * vertices[i]
		if not p.is_finite():
			errors.append(label + ": координата вершины не является конечным числом")
			return
		vertices[i] = p
		stats.low = stats.low.min(p)
		stats.high = stats.high.max(p)
	for channel in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		if arrays[channel] != null:
			for value in arrays[channel]:
				if not value.is_finite():
					errors.append(label + ": некорректная нормаль или UV")
					return
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vertices.size()))
	if indices.is_empty() or indices.size() % 3 != 0:
		errors.append(label + ": неверное число треугольников")
		return
	for index in indices:
		if index < 0 or index >= vertices.size():
			errors.append(label + ": неверный индекс вершины")
			return
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		var normal := (b-a).cross(c-a)
		if not normal.is_finite() or normal.length_squared() < 1e-18:
			stats.degenerate += 1
		stats.triangles += 1

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	root.push_input(event)

func _wheel(button: MouseButton, count: int) -> void:
	var event := InputEventMouseButton.new()
	event.pressed = true
	event.button_index = button
	for i in count:
		root.push_input(event)

func _expect(view: Node, far: bool, label: String) -> void:
	if view.get_node("Near").visible == far or view.get_node("Far").visible != far:
		errors.append("Нарушено переключение моделей — " + label)

func _check_viewer() -> void:
	var path: String = ProjectSettings.get_setting("application/run/main_scene")
	var packed := load(path) as PackedScene
	if not packed or not packed.can_instantiate():
		errors.append("Не загружается стартовая сцена")
		return
	var view := packed.instantiate()
	if not view.has_method("_update_view"):
		errors.append("Скрипт просмотра не загружен")
		view.free()
		return
	root.add_child(view)
	var camera := view.get_node("Camera") as Camera3D
	var initial := camera.transform
	if view.english or not view.overlay.visible or not camera.current:
		errors.append("Неверный язык, интерфейс или камера при запуске")
	_expect(view, false, "старт")
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = view._tab(1).get_center()
	root.push_input(click, true)
	_expect(view, true, "выбор мышью")
	_key(KEY_1)
	_key(KEY_2)
	_expect(view, true, "клавиша 2")
	_key(KEY_1)
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, 9)
	_expect(view, false, "принудительная ближняя модель")
	_key(KEY_3)
	_expect(view, true, "автоматически при удалении за 36 м")
	_wheel(MOUSE_BUTTON_WHEEL_UP, 1)
	_expect(view, true, "возврат к 32 м со стороны дальней модели")
	_wheel(MOUSE_BUTTON_WHEEL_UP, 1)
	_expect(view, false, "приближение до 30 м")
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, 1)
	_expect(view, false, "возврат к 32 м со стороны ближней модели")
	_wheel(MOUSE_BUTTON_WHEEL_DOWN, 1)
	_expect(view, true, "повторное удаление")
	_key(KEY_H)
	_key(KEY_L)
	if view.overlay.visible or not view.english:
		errors.append("Не сработали H и L")
	_key(KEY_H)
	_key(KEY_L)
	_key(KEY_R)
	_expect(view, false, "сброс камеры")
	if not camera.transform.is_equal_approx(initial) or not view.overlay.visible or view.english:
		errors.append("Не восстановились камера, интерфейс или язык")
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(50, 30)
	root.push_input(drag)
	if camera.transform.is_equal_approx(initial):
		errors.append("Камера не повернулась при перетаскивании")
	_key(KEY_R)
	if not camera.transform.is_equal_approx(initial):
		errors.append("Не сбросился поворот камеры")
	view.free()
