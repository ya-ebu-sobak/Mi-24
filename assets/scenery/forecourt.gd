extends RefCounted

# Бетонная площадка перед ангаром лежит ниже кромки посадочного круга.
# Один меш для всех площадок, только при наличии самих построек.
const Terrain = preload("res://terrain.gd")
const SIDE := 14

static func build(sites: Array[Vector2], texture: Texture2D) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var index := 0
	for center in sites:
		for z in SIDE + 1:
			for x in SIDE + 1:
				var local := Vector2(-37 + x * 2, 9 + z * 2)
				var p := center + local
				st.set_uv(local)
				st.add_vertex(Vector3(p.x, Terrain.surface(p.x, p.y) + 0.092, p.y))
				if x > 0 and z > 0:
					for corner: int in [-SIDE - 2, -SIDE - 1, -1, -1, -SIDE - 1, 0]:
						st.add_index(index + corner)
				index += 1
	st.generate_normals()
	var paving := MeshInstance3D.new()
	paving.name = "Forecourt"
	paving.mesh = st.commit()
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://assets/scenery/forecourt.gdshader")
	paint.set_shader_parameter("grain", texture)
	paving.material_override = paint
	return paving
