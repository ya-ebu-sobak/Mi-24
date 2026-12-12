extends RefCounted

# Координаты шкал и крепежа из front_panel.svg, масштаб в третьей компоненте.
const PLATES := [Vector3(218, 337, 1.26), Vector3(347, 507, 0.9), Vector3(435, 507, 0.9)]
const DIALS := [Vector3(130, 211, 1), Vector3(224, 222, 1), Vector3(115, 316, 1),
	Vector3(114, 408, 1), Vector3(239, 465, 1), Vector3(587, 512, 1), Vector3(622, 121, 1)]
const SCREWS := [Vector2(173, 270), Vector2(278, 300), Vector2(536, 491), Vector2(70, 356),
	Vector2(158, 256), Vector2(147, 365), Vector2(291, 540), Vector2(494, 473),
	Vector2(495, 540), Vector2(638, 477), Vector2(638, 540), Vector2(172, 159), Vector2(261, 176)]
# Радиус и выступ в мм. Шкала лежит примерно на 5 мм выше основания панели.
const PROFILE := [Vector2(41, -1), Vector2(41, 7), Vector2(40, 8),
	Vector2(38, 8), Vector2(37, 7), Vector2(37, -1)]
const HEAD := [Vector2(4.6, -1), Vector2(4.6, 1.5), Vector2(3.6, 2.6), Vector2(0, 2.6)]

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
	for dial: Vector3 in PLATES + DIALS:
		_turn(st, dial, PROFILE, 48)
	for plate: Vector3 in PLATES:
		for x in [-36, 36]:
			for y in [-36, 35]:
				_screw(st, plate + Vector3(x, y, 0) * plate.z)
	for pos: Vector2 in SCREWS:
		_screw(st, Vector3(pos.x, pos.y, 1))
	st.index()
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

# Одна сетка для всей отделки. Координаты переводим из мм в локальные метры модели.
static func _point(center: Vector3, offset: Vector2, height: float) -> Vector3:
	var x := (450 - center.x - offset.x * center.z) * 0.001
	var y := (80 - center.y - offset.y * center.z) * 0.001
	return Vector3(x, y, 3.917 + 0.176 * y - height * 0.001)

static func _turn(st: SurfaceTool, center: Vector3, profile: Array, segments: int) -> void:
	for i in segments:
		var a := Vector2.from_angle(TAU * i / segments)
		var b := Vector2.from_angle(TAU * (i + 1) / segments)
		var light := a.dot(Vector2(-0.45, -0.89))
		var tones := [0.05, 0.085 + 0.045 * light, 0.065, 0.07 - 0.04 * light, 0.035]
		if profile == HEAD:
			tones = [0.07, 0.27 + 0.19 * light, 0.19]
		for k in profile.size() - 1:
			var t: float = tones[k]
			st.set_color(Color(t, t, t * 1.04))
			var p: Vector2 = profile[k]
			var q: Vector2 = profile[k + 1]
			var start := _point(center, a * p.x, p.y)
			var end := _point(center, b * q.x, q.y)
			st.add_vertex(start)
			st.add_vertex(_point(center, b * p.x, p.y))
			st.add_vertex(end)
			if q.x > 0:
				st.add_vertex(start)
				st.add_vertex(end)
				st.add_vertex(_point(center, a * q.x, q.y))

static func _screw(st: SurfaceTool, center: Vector3) -> void:
	_turn(st, center, HEAD, 12)
	# Крестообразный шлиц на головке.
	st.set_color(Color(0.025, 0.025, 0.03))
	for angle in [PI / 4, -PI / 4]:
		for corner: Vector2 in [Vector2(-3, -0.8), Vector2(3, -0.8), Vector2(3, 0.8),
				Vector2(-3, -0.8), Vector2(3, 0.8), Vector2(-3, 0.8)]:
			st.add_vertex(_point(center, corner.rotated(angle), 3.0))
