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
		assert(rims.mesh.get_faces().size() == 3 * 48 * 5 * 6)
		assert(rims.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	cockpit.free()
	print("BEZELS_OK")
	quit()
