extends SceneTree

func _initialize() -> void:
	var cockpit := preload("res://cockpit.gd").new()
	var mesh := load(cockpit.MODELS[0]) as ArrayMesh
	var index := cockpit._panel_surface(mesh)
	assert(index >= 0)
	var copy := ArrayMesh.new()
	assert(cockpit._panel_surface(copy) == -1)
	var arrays := mesh.surface_get_arrays(index)
	var mat := mesh.surface_get_material(index)
	copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	assert(cockpit._panel_surface(copy) == -1)
	copy.surface_set_material(0, mat)
	assert(cockpit._panel_surface(copy) == 0)
	copy.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	copy.surface_set_material(1, mat)
	assert(cockpit._panel_surface(copy) == -1)
	cockpit.free()
	print("SURFACE_OK")
	quit()
