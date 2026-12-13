extends SceneTree

# Проверка обоих вариантов в чистом профиле.
func _initialize() -> void:
	var cockpit := preload("res://cockpit.gd").new()
	assert(cockpit.build())
	var body := cockpit.get_child(0)
	var rims := body.get_node_or_null("Bezels") as MeshInstance3D
	if OS.get_cmdline_user_args().has("--original-panel"):
		assert(rims == null and not body.has_node("Bridge"))
	else:
		assert(rims != null and rims.mesh.get_surface_count() == 1)
		var faces := rims.mesh.get_faces()
		# Десять ободков и 25 головок с крестообразным шлицем.
		var front := 10 * 48 * 5 * 6 + 25 * (12 * 5 + 4) * 3
		# Семь поясов, лицевая часть и метка (круг или полоска).
		var starts := [front]
		for key in 47:
			var mark := 36 if key < 4 or key == 26 else 6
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
		var bridge: PackedVector3Array = body.get_node("Bridge").mesh.get_faces()
		assert(bridge.size() == 6)
		_check_bridge_shape(bridge)
		_check_bridge_clearance(body.mesh, bridge, faces.slice(front))
		assert(surface.create_from_faces(bridge))
		_check_grille(surface, faces, end_keys)
		for key in 47:
			var start: int = starts[key]
			if key == 14:
				assert(surface.create_from_faces(body.mesh.get_faces()))
			if key == 23:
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

# Выступ исходной сетки не должен пробиваться сквозь рёбра решётки.
func _check_grille(surface: TriangleMesh, faces: PackedVector3Array, start: int) -> void:
	var panel := start + 8 * 6
	var plane := Plane(faces[panel], faces[panel+1], faces[panel+2])
	var normal := plane.normal
	if normal.z > 0:
		normal = -normal
	for corner in [0, 1, 2, 5]:
		var p := faces[panel + corner]
		var hit := surface.intersect_segment(p, p-normal*0.005)
		assert(not hit.is_empty(), "Край решётки вышел за основание")
		assert(p.distance_to(hit.position) > 0.001)
	for i in 13:
		var rib := panel + (i+1)*6
		for point in [faces[rib], faces[rib+2], (faces[rib]+faces[rib+2])*0.5]:
			assert(absf(absf(plane.distance_to(point)) - 0.00096) < 0.00015)
			assert(surface.intersect_segment(point, point+normal*0.008).is_empty())

# Глаза в осях модели при повороте головы на 0,9 рад влево и 0,55 рад вниз.
const PILOT_EYE := Vector3(0.14905, 0.13253, 3.42627)

func _check_bridge_shape(bridge: PackedVector3Array) -> void:
	var across := bridge[1] - bridge[0]
	var down := bridge[5] - bridge[0]
	assert(across.is_equal_approx(bridge[2] - bridge[5]))
	assert(absf(across.y) < 0.0001 and absf(across.x + across.z) < 0.0001 and across.x < -0.095)
	assert(down.y < -0.17 and down.z < 0)
	# При правильной нормали сама панель всё ещё может быть косым параллелограммом.
	assert(absf(across.normalized().dot(down.normalized())) < 0.001, "Перекос левой панели")
	assert(absf(rad_to_deg(down.angle_to(Vector3.DOWN)) - 35.0) < 0.1)
	# Проверяем обе кромки с перспективой. Угол не зависит от масштаба изображения.
	var view := (Basis(Vector3.UP, PI) * Basis.from_euler(Vector3(-0.55, 0.9, 0))).transposed()
	for i in [0, 1]:
		var a := view * (bridge[i] - PILOT_EYE)
		var b := view * (bridge[i] + down - PILOT_EYE)
		assert(a.z < 0 and b.z < 0)
		var edge := Vector2(b.x, b.y) / -b.z - Vector2(a.x, a.y) / -a.z
		assert(absf(rad_to_deg(edge.angle_to(Vector2.UP))) < 5.0, "Боковой наклон из кресла")

# Проверяем обзор при стандартном, центральном, поднятом и боковом положении глаз.
func _check_bridge_clearance(mesh: Mesh, bridge: PackedVector3Array, trim: PackedVector3Array) -> void:
	var surface := TriangleMesh.new()
	assert(surface.create_from_faces(mesh.get_faces()))
	var eyes := [PILOT_EYE, Vector3(0.028, 0.21, 3.45), Vector3(0.024, 0.235, 3.355), Vector3(0.249, 0.118, 3.38)]
	for i in 11:
		var top := bridge[0].lerp(bridge[1], i / 10.0)
		var bottom := bridge[5].lerp(bridge[2], i / 10.0)
		for j in 19:
			var p := top.lerp(bottom, j / 18.0)
			for eye: Vector3 in eyes:
				var end := p + eye.direction_to(p) * 0.002
				assert(surface.intersect_segment(eye, end).is_empty(), "Заслонена панель %s" % p)
	# Консоль может заслонять деления даже без пересечения сеток.
	const Bezels = preload("res://assets/mi-35m/bezels.gd")
	var cover := TriangleMesh.new()
	assert(cover.create_from_faces(bridge + trim))
	for dial: Vector3 in Bezels.PLATES + Bezels.DIALS:
		for tick in 48:
			var p := Bezels._point(dial, Vector2.from_angle(TAU * tick / 48) * 36.9, 5.0)
			for eye: Vector3 in eyes:
				assert(cover.intersect_segment(eye, p).is_empty(), "Заслонена шкала %s" % dial)
