extends RefCounted

# Две выставочные опоры в системе координат сцены. Верхние площадки проходят
# через три нижние точки исходной модели. Самолёт и камера остаются на месте.
const FLOOR := -1.13
const FRONT := -3.02325
const BACK := 1.99471

static func build(parent: Node3D) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	_pedestal(surface, FRONT, 0.57)
	_pedestal(surface, BACK, 0.98)
	surface.generate_normals()
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.63
	paint.metallic = 0.16
	surface.set_material(paint)
	var stand := MeshInstance3D.new()
	stand.name = "Pedestals"
	stand.mesh = surface.commit()
	parent.add_child(stand)

static func _pedestal(st: SurfaceTool, center: float, width: float) -> void:
	var rings := [
		_ring(center, FLOOR, width + 0.24, 0.58),
		_ring(center, FLOOR + 0.09, width + 0.24, 0.58),
		_ring(center, FLOOR + 0.13, width + 0.19, 0.53),
		_ring(center, FLOOR + 0.13, width + 0.07, 0.43),
		_ring(center, FLOOR + 0.19, width + 0.05, 0.41),
		_ring(center, -0.31, width - 0.16, 0.24),
		_ring(center, -0.25, width - 0.16, 0.24),
		_ring(center, -0.23, width, 0.32),
		_ring(center, -0.11, width, 0.32),
		_ring(center, -0.09, width - 0.05, 0.28),
		_ring(center, 0.0, width - 0.05, 0.28),
	]
	var colors := ["24303a", "63757c", "495862", "253139", "3d505c",
			"dc9c45", "242c32", "536470", "72858b", "1c2328"]
	for j in colors.size():
		var low: PackedVector3Array = rings[j]
		var high: PackedVector3Array = rings[j + 1]
		st.set_color(Color(colors[j]))
		for i in low.size():
			var k := (i + 1) % low.size()
			for point in [low[i], low[k], high[i], high[i], low[k], high[k]]:
				st.add_vertex(point)
	var top: PackedVector3Array = rings.back()
	for i in range(1, top.size() - 1):
		st.add_vertex(top[0])
		st.add_vertex(top[i])
		st.add_vertex(top[i + 1])

static func _ring(z: float, y: float, x: float, depth: float) -> PackedVector3Array:
	var a := z - depth
	var b := z + depth
	const D := 0.08
	return PackedVector3Array([
		Vector3(-x + D, y, a), Vector3(x - D, y, a),
		Vector3(x, y, a + D), Vector3(x, y, b - D),
		Vector3(x - D, y, b), Vector3(-x + D, y, b),
		Vector3(-x, y, b - D), Vector3(-x, y, a + D)])
