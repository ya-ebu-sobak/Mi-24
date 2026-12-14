extends RefCounted

# Одна сетка на все костры. Траектории и прозрачность меняются в шейдере.
# Общий параметр seconds — время сцены. Окно задаётся каждому экземпляру
# отдельно в тех же секундах (появление, конец пламени, конец дыма).
func build(wind: Vector2) -> ArrayMesh:
	var points := PackedVector3Array()
	var phases := PackedVector2Array()
	var indices := PackedInt32Array()
	# Клубы, зарево, языки огня, искры. У каждой частицы свой сдвиг и поворот.
	var counts := [20, 1, 5, 12]
	for kind in counts.size():
		for i in counts[kind]:
			var base := points.size()
			var phase := Vector2(float(i) / counts[kind], fposmod(0.618034 * (i + 1), 1.0))
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				points.append(Vector3(corner.x, corner.y, kind))
				phases.append(phase)
			for offset in [0, 1, 2, 0, 2, 3]:
				indices.append(base + offset)
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_TEX_UV] = phases
	data[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	var drift := Vector3(wind.x, 0, wind.y) * 8.0
	var start := AABB(Vector3(-6, -5, -6), Vector3(12, 22, 12))
	mesh.custom_aabb = start.merge(AABB(start.position + drift, start.size))
	var finish := ShaderMaterial.new()
	finish.shader = load("res://assets/scenery/plume.gdshader")
	finish.set_shader_parameter("grain", load("res://assets/scenery/plume.png"))
	finish.set_shader_parameter("wind", wind)
	mesh.surface_set_material(0, finish)
	return mesh
