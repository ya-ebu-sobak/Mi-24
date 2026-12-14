extends SceneTree

# Проверка обоих вариантов в чистом профиле.
func _initialize() -> void:
	var cockpit := preload("res://cockpit.gd").new()
	assert(cockpit.build())
	var body := cockpit.get_child(0)
	var rims := body.get_node_or_null("Bezels") as MeshInstance3D
	var console := body.get_node_or_null("LeftConsole") as MeshInstance3D
	if OS.get_cmdline_user_args().has("--original-panel"):
		assert(rims == null and console == null and not body.has_node("Bridge"))
	else:
		assert(rims != null and rims.mesh.get_surface_count() == 1)
		var faces := rims.mesh.get_faces()
		# Десять ободков и 25 головок с крестообразным шлицем.
		var front := 10 * 48 * 5 * 6 + 25 * (12 * 5 + 4) * 3
		# Семь поясов, лицевая часть и метка (круг или полоска).
		var starts := [front]
		for key in 33:
			var mark := 36 if key == 12 else 6
			starts.append(starts.back() + 12 * (7 * 6 + 3) + mark)
		var end_keys: int = starts.back()
		var arch := PackedVector3Array()
		var block := PackedVector3Array()
		for i in range(end_keys, faces.size(), 3):
			if faces[i].y > 0.09:
				arch.append_array(faces.slice(i, i + 3))
			elif is_equal_approx(faces[i].x, 0.472) and is_equal_approx(faces[i+1].x, 0.472) and is_equal_approx(faces[i+2].x, 0.472):
				block.append_array(faces.slice(i, i + 3))
		assert(not arch.is_empty())
		_check_arch(body.mesh, arch)
		# Каждая кнопка должна выходить из панели, а не висеть или тонуть в ней.
		var surface := TriangleMesh.new()
		assert(not body.has_node("Bridge"))
		assert(surface.create_from_faces(body.mesh.get_faces()))
		# Клавиши в углу принадлежат только новой вставке, без второй копии в Bezels.
		for point in faces.slice(front):
			assert(not (point.x > 0.28 and point.x < 0.49 and point.z > 3.60 and point.y < -0.27))
		for key in 33:
			var start: int = starts[key]
			if key == 9:
				assert(surface.create_from_faces(block))
			var socket := (faces[start] + faces[start + 36]) * 0.5
			var cap := faces[start + 6 * 72 + 6]
			# Берём середины противоположных рёбер с обеих сторон пояса.
			var axis := ((faces[start + 5] + faces[start + 41]) * 0.5 - socket).normalized()
			assert((cap - socket).cross(axis).length() < 0.00015)
			for edge in 12:
				var base := faces[start + 6 * edge]
				var lip := faces[start + 6 * edge + 5]
				var hit := surface.intersect_segment(lip, base)
				assert(not hit.is_empty(), "Кнопка %d, край %d" % [key, edge])
				assert(lip.distance_to(hit.position) > 0.0008)
				assert((cap - hit.position).dot(axis) > 0.002)
		# Кромка не должна закрывать деления двух нижних шкал.
		for x in [0.103, 0.015]:
			for point: Vector3 in faces:
				assert(Vector2(point.x - x, point.y + 0.427).length() > 0.033)
		_check_dials(faces.slice(front))
		_check_console(console, body.mesh)
		assert(rims.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	cockpit.free()
	print("BEZELS_OK")
	quit()

# Из кресла пилота за каждой вершиной планки должна быть рама, а не стекло.
func _check_arch(mesh: Mesh, arch: PackedVector3Array) -> void:
	var frame := PackedVector3Array()
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		if not mat or mat.resource_name not in [preload("res://cockpit.gd").PANEL_MATERIAL, "vibe_black"]:
			continue
		var arrays := mesh.surface_get_arrays(i)
		for index in arrays[Mesh.ARRAY_INDEX]:
			frame.append(arrays[Mesh.ARRAY_VERTEX][index])
	var surface := TriangleMesh.new()
	assert(surface.create_from_faces(frame))
	var eye := Vector3(0.028, 0.21, 3.45)
	for point in arch:
		var end := point + eye.direction_to(point) * 0.015
		assert(not surface.intersect_segment(eye, end).is_empty())

# Кромки и колпачки не перекрывают шкалы при поворотах головы.
func _check_dials(trim: PackedVector3Array) -> void:
	var eyes := [Vector3(0.14905, 0.13253, 3.42627), Vector3(0.028, 0.21, 3.45),
		Vector3(0.024, 0.235, 3.355), Vector3(0.249, 0.118, 3.38)]
	const Bezels = preload("res://assets/mi-35m/bezels.gd")
	var cover := TriangleMesh.new()
	assert(cover.create_from_faces(trim))
	eyes.append(Vector3(0.146, 0.066, 3.42))
	# Включая маленькую шкалу без объёмного обода рядом с верхней кромкой скоса.
	for dial: Vector3 in Bezels.PLATES + Bezels.DIALS + [Vector3(152, 500, 0.76)]:
		for tick in 48:
			var p := Bezels._point(dial, Vector2.from_angle(TAU * tick / 48) * 36.9, 5.0)
			for eye: Vector3 in eyes:
				assert(cover.intersect_segment(eye, p).is_empty(), "Заслонена шкала %s" % dial)

func _check_console(console: MeshInstance3D, hull: Mesh) -> void:
	const Trim = preload("res://assets/mi-35m/left_console.gd")
	assert(console != null and console.mesh.get_surface_count() == 1)
	assert(console.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var trim := console.mesh.get_faces()
	_check_dials(trim)
	# Проверяем каждый крепёж и весь контур на пересечение с исходной обшивкой.
	var base := TriangleMesh.new()
	assert(base.create_from_faces(hull.get_faces()))
	var plate := TriangleMesh.new()
	# На крохотных треугольниках колпачков пересечения считаем в миллиметрах.
	assert(plate.create_from_faces(Transform3D.IDENTITY.scaled(Vector3.ONE * 1000) * trim))
	var normal := Trim.ACROSS.cross(Trim.DOWN).normalized()
	# Пластина параллельна нижней грани левого скоса.
	assert(normal.dot(Vector3(-0.479, 0.339, -0.810)) > 0.999)
	for i in Trim.BORDER.size():
		var a: Vector2 = Trim.BORDER[i]
		var b: Vector2 = Trim.BORDER[(i + 1) % Trim.BORDER.size()]
		for step in 12:
			var edge := Trim._pos(a.lerp(b, step / 12.0))
			assert(base.intersect_segment(edge + normal * 0.003, edge - normal * 0.001).is_empty())
	var centers := [Vector2(149, 217), Vector2(187, 217)]
	for x in [32, 63, 94]:
		for y in [132, 158]:
			centers.append(Vector2(x, y))
	for mm in centers:
		var p := Trim._pos(mm + Vector2(0.6, 0.4))
		assert(base.intersect_segment(p + normal * 0.010, p - normal * 0.001).is_empty())
		p *= 1000.0
		var cap := plate.intersect_segment(p + normal * 12.0, p)
		assert(not cap.is_empty() and cap.position.distance_to(p) > 5.0, str([mm, cap]))
		var face := plate.intersect_segment(p - normal, p + normal * 3.0)
		assert(not face.is_empty() and face.position.distance_to(p) < 0.2)
	# Контур скоса в исходной модели. Раньше над часами и у пола
	# оставались видны края старой обшивки. Проверяем взгляд из кресла.
	var shell := [
		Vector3(305, -564, 3782), Vector3(259, -875, 3680), Vector3(490, -875, 3543),
		Vector3(490, -527, 3689), Vector3(319, -473, 3841), Vector3(450, -281, 3877),
		Vector3(490, -283, 3850),
	]
	for face in [[0, 1, 2], [2, 3, 0], [4, 0, 3], [5, 4, 3], [3, 6, 5]]:
		var a: Vector3 = shell[face[0]]
		var b: Vector3 = shell[face[1]]
		var c: Vector3 = shell[face[2]]
		for i in range(1, 8):
			for j in range(1, 8 - i):
				var point := (a * (8 - i - j) + b * i + c * j) / 8.0
				for eye in [Vector3(28, 210, 3450), Vector3(130, 66, 3439), Vector3(266, 106, 3444)]:
					assert(not plate.intersect_segment(eye, point).is_empty(), "Виден старый скос %s" % point)
