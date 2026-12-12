extends RefCounted

# Центры и масштаб трёх шкал в координатах front_panel.svg.
const DIALS := [Vector3(218, 337, 1.26), Vector3(347, 507, 0.9), Vector3(435, 507, 0.9)]
# Радиус и выступ в мм. Край заглублён в панель, чтобы не было щели.
const PROFILE := [Vector2(41, -4), Vector2(41, 6), Vector2(39, 8),
	Vector2(36, 8), Vector2(34, 5), Vector2(34, -4)]
const SEGMENTS := 48

static func attach(body: Node3D) -> void:
	if not body is MeshInstance3D:
		return
	# Привязываемся только к включённой отделке, в том числе после переимпорта.
	for i in body.get_surface_override_material_count():
		var mat: Material = body.get_surface_override_material(i)
		if mat and mat.next_pass is ShaderMaterial and mat.next_pass.shader.resource_path == "res://assets/mi-35m/front_panel.gdshader":
			_build(body)
			return

static func _build(body: MeshInstance3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := 0
	for dial: Vector3 in DIALS:
		for i in SEGMENTS:
			var a := Vector2.from_angle(TAU * i / SEGMENTS)
			var b := Vector2.from_angle(TAU * (i + 1) / SEGMENTS)
			# Мягкий свет сверху слева, внутренняя кромка темнее внешней.
			var light := a.dot(Vector2(-0.45, -0.89))
			var tones := [0.085, 0.22 + 0.13 * light, 0.15 + 0.04 * light, 0.20 - 0.13 * light, 0.054]
			for k in PROFILE.size() - 1:
				var t: float = tones[k]
				st.set_color(Color(t, t, t * 1.04))
				for dir: Vector2 in [a, b]:
					for p: Vector2 in [PROFILE[k], PROFILE[k + 1]]:
						var x := (450 - dial.x - dir.x * p.x * dial.z) * 0.001
						var y := (80 - dial.y - dir.y * p.x * dial.z) * 0.001
						st.add_vertex(Vector3(x, y, 3.912 + 0.176 * y - p.y * 0.001))
				for index in [0, 1, 2, 2, 1, 3]:
					st.add_index(base + index)
				base += 4
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rims := MeshInstance3D.new()
	rims.name = "Bezels"
	rims.mesh = st.commit()
	rims.material_override = material
	rims.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(rims)
