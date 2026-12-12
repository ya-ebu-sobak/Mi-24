extends SceneTree

# Проверка обоих вариантов в чистом профиле.
func _initialize() -> void:
	var cockpit := preload("res://cockpit.gd").new()
	assert(cockpit.build())
	var body := cockpit.get_child(0)
	var rims := body.get_node_or_null("Bezels") as MeshInstance3D
	if OS.get_cmdline_user_args().has("--original-panel"):
		assert(rims == null)
	else:
		assert(rims != null and rims.mesh.get_surface_count() == 1)
		var faces := rims.mesh.get_faces()
		# Десять ободков и 25 головок с крестообразным шлицем.
		var front := 10 * 48 * 5 * 6 + 25 * (12 * 5 + 4) * 3
		# По четыре стенки и фаски, лицевая грань и риска на каждой кнопке.
		assert(faces.size() == front + (16 + 20 + 9 + 12) * 10 * 6)
		# Каждая кнопка должна выходить из панели, а не висеть или тонуть в ней.
		var surface := TriangleMesh.new()
		assert(surface.create_from_faces(body.mesh.get_faces()))
		for start in range(front, faces.size(), 60):
			for edge in 4:
				var base := faces[start + 12 * edge]
				var lip := faces[start + 12 * edge + 5]
				var hit := surface.intersect_segment(lip, base)
				assert(not hit.is_empty(), "Кнопка %d, угол %d" % [(start - front) / 60, edge])
				assert(lip.distance_to(hit.position) > 0.002)
		# Кромка не должна закрывать деления двух нижних шкал.
		for x in [0.103, 0.015]:
			for point: Vector3 in faces:
				assert(Vector2(point.x - x, point.y + 0.427).length() > 0.033)
		assert(rims.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	cockpit.free()
	print("BEZELS_OK")
	quit()
