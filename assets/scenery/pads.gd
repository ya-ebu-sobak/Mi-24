extends RefCounted

# Накладка повторяет поверхность, в том числе на склоне и в конце дороги.
# Один меш и один материал на пять площадок. Физика по-прежнему берёт
# высоту из Terrain.surface(), независимо от выбранной графики.
const Terrain = preload("res://terrain.gd")
const SEGMENTS := 64
const RADII := [0.0, 3.5, 7.0, 10.5, 13.68, 14.0, 14.0]
const OFFSET := [0.178, 0.216, 0.256, 0.269, 0.269, 0.224, -0.15]

static func centers() -> Array:
	var opposite := Vector2(-Terrain.AIRBASES[0].x, Terrain.AIRBASES[0].y)
	return [Terrain.BASE, opposite] + Terrain.AIRBASES

static func build(texture: Texture2D) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var start := 0
	for center: Vector2 in centers():
		var primary := center == Terrain.BASE
		for j in RADII.size():
			var count := 1 if j == 0 else SEGMENTS
			for i in count:
				var local: Vector2 = Vector2.from_angle(TAU * i / SEGMENTS) * RADII[j]
				var p := local + center
				var height: float = Terrain.surface(p.x, p.y) + OFFSET[j]
				surface.set_uv(local)
				surface.set_color(Color.WHITE if primary else Color("f0bc4b"))
				surface.add_vertex(Vector3(p.x, height, p.y))
				if j < 1:
					continue
				var next := (i + 1) % SEGMENTS
				if j == 1:
					surface.add_index(start - 1)
					surface.add_index(start + i)
					surface.add_index(start + next)
				else:
					for index: int in [i - SEGMENTS, i, next, i - SEGMENTS, next, next - SEGMENTS]:
						surface.add_index(start + index)
			start += count
	surface.generate_normals()
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://assets/scenery/pavement.gdshader")
	paint.set_shader_parameter("grain", texture)
	var apron := MeshInstance3D.new()
	apron.name = "LandingPads"
	apron.mesh = surface.commit()
	apron.material_override = paint
	return apron
