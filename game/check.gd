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
	var close := _model("near")
	var distant := _model("far")
	if close and distant:
		var delta := (close.low - distant.low).abs().max((close.high - distant.high).abs())
		for axis in 3:
			if delta[axis] > EDGE_TOLERANCE[axis]:
				errors.append("LOD mismatch along %s: %.4f m" % ["XYZ"[axis], delta[axis]])
		if distant.triangles >= close.triangles:
			errors.append("far.glb must have fewer triangles than near.glb")
	if not errors.is_empty():
		for reason in errors:
			printerr("TRUCK_FAIL ", reason)
		quit(1)
		return
	print("TRUCK_OK")
	quit(0)

func _model(label: String) -> Stats:
	var path := "res://%s.glb" % label
	if not ResourceLoader.exists(path):
		errors.append(path + ": missing model or import")
		return null
	var scene := load(path) as PackedScene
	if scene == null or not scene.can_instantiate():
		errors.append(path + ": invalid scene")
		return null
	var model := scene.instantiate()
	var stats := Stats.new()
	_visit(model, Transform3D.IDENTITY, stats, label)
	model.free()
	if not stats.low.is_finite() or not stats.high.is_finite() or stats.triangles < 1:
		errors.append(label + ": empty or invalid geometry")
		return null
	var size := stats.high - stats.low
	var center := (stats.high + stats.low) * 0.5
	print("%s surfaces=%d triangles=%d degenerate=%d size=%s min=%s max=%s" %
			[label, stats.surfaces, stats.triangles, stats.degenerate, size, stats.low, stats.high])
	if stats.surfaces != 2:
		errors.append(label + ": expected two surfaces (body and glass)")
	if stats.degenerate > 0:
		errors.append(label + ": degenerate triangles")
	if absf(stats.low.y) > 0.005:
		errors.append(label + ": bottom must rest at Y=0")
	if maxf(absf(center.x), absf(center.z)) > 0.03:
		errors.append(label + ": footprint not centered at X=Z=0")
	var expected := Vector3(2.78 if label == "near" else 2.38, 3.49, 6.90)
	if not size.is_finite():
		errors.append(label + ": invalid dimensions")
	if (size - expected).length() > 0.25:
		errors.append(label + ": check scale and orientation, expected approximately " + str(expected))
	return stats

func _visit(node: Node, parent: Transform3D, stats: Stats, label: String) -> void:
	var pose := parent
	if node is Node3D:
		pose = parent * node.transform
	if node is MeshInstance3D:
		var mesh := node.mesh as ArrayMesh
		if mesh == null:
			errors.append(label + ": missing array mesh")
		else:
			stats.surfaces += mesh.get_surface_count()
			for s in mesh.get_surface_count():
				_surface(mesh, s, pose, stats, "%s/%s/%d" % [label, node.name, s])
	for child in node.get_children():
		_visit(child, pose, stats, label)

func _surface(mesh: ArrayMesh, s: int, pose: Transform3D, stats: Stats, label: String) -> void:
	if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
		errors.append(label + ": expected triangles")
		return
	var arrays := mesh.surface_get_arrays(s)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var p := pose * vertices[i]
		if not p.is_finite():
			errors.append(label + ": non-finite vertex")
			return
		vertices[i] = p
		stats.low = stats.low.min(p)
		stats.high = stats.high.max(p)
	for channel in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		if arrays[channel] != null:
			for value in arrays[channel]:
				if not value.is_finite():
					errors.append(label + ": non-finite normal or UV")
					return
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vertices.size()))
	if indices.is_empty() or indices.size() % 3 != 0:
		errors.append(label + ": invalid triangle count")
		return
	for index in indices:
		if index < 0 or index >= vertices.size():
			errors.append(label + ": invalid vertex index")
			return
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		var normal := (b-a).cross(c-a)
		if not normal.is_finite() or normal.length_squared() < 1e-18:
			stats.degenerate += 1
		stats.triangles += 1
