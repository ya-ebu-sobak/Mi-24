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
	_controls(st)
	_windscreen(st)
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

# Локальные оси каждой накладки в метрах. Верх кнопки и фаски входят в общую сетку.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	st.set_color(color)
	for point in [a, b, c, a, c, d]:
		st.add_vertex(point)

static func _key(st: SurfaceTool, origin: Vector3, u: Vector3, v: Vector3, red := false) -> void:
	var normal := u.cross(v).normalized()
	if normal.dot(Vector3(0.02, 0.12, 3.5) - origin) < 0:
		normal = -normal
	var base := origin - normal * 0.003
	var lip := origin + normal * 0.006
	var top := origin + normal * 0.008
	var corners := [-u-v, u-v, u+v, v-u]
	var face := Color("923f30") if red else Color("54565a")
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		_quad(st, base+a, base+b, lip+b, lip+a, Color("191a1d"))
		_quad(st, lip+a, lip+b, top+b*0.79, top+a*0.79, face * [1.48, 0.74, 0.54, 1.1][i])
	# Гнездо и колпачок строятся от одного центра и в одних осях.
	var seat := origin + normal * 0.0014
	_quad(st, seat + corners[0]*1.25, seat + corners[1]*1.25,
		seat + corners[2]*1.25, seat + corners[3]*1.25, Color("101113"))
	u *= 0.79
	v *= 0.79
	_quad(st, top-u-v, top+u-v, top+u+v, top-u+v, face)
	var stripe := top + normal * 0.0003 - v * 0.47
	u *= 0.78
	v *= 0.15
	_quad(st, stripe-u-v, stripe+u-v, stripe+u+v, stripe-u+v, Color("d3cdb8"))

static func _controls(st: SurfaceTool) -> void:
	# Оси кнопок в плоскостях двух наклонных площадок.
	for row in [57, 76, 210, 243]:
		var upper: bool = row < 100
		var slope := 0.635 if upper else 0.68
		var rise := 0.663 if upper else 0.651
		var u := Vector3(-1, -0.145, slope - rise * 0.145).normalized() * 0.0065
		var v := Vector3(-slope, rise, -1).normalized().cross(u.normalized()) * (-0.005 if upper else -0.007)
		for i in (2 if upper else 5):
			var px := 31 + 21*i if upper else 33 + 24*i
			var x := 0.4902 - px / 1160.0
			var y: float = -0.28261 - (row + 0.15*px) / 1200.0
			var z := (4.34 if upper else 4.366) - slope*x + rise*y
			_key(st, Vector3(x,y,z), u, v, row == 210 and i == 2)
	# Правый наклонный блок.
	var across := Vector3(-0.9345, 0, -0.356)
	var down := Vector3(0.129, -0.932, -0.332)
	for row in 3:
		for i in 3:
			var p := Vector3(-0.29075, -0.49649, 3.82661)
			p += across * (0.2115 + 0.023*i) + down * (0.147 + 0.032*row)
			_key(st, p, across * 0.007, down * 0.007)
	for i in range(6, 10):
		_key(st, Vector3(0.472, -0.409, 3.402 + (i - 4.5) * 0.024),
			Vector3.BACK * 0.009, Vector3.DOWN * 0.011, i == 9)
	for row in [-0.456, -0.335]:
		for i in 10:
			var z := 3.402 + (i - 4.5) * 0.024
			_key(st, Vector3(0.472, row, z), Vector3.BACK * 0.008, Vector3.DOWN * 0.010)
	_wall_block(st)
	# Выступающий бортик над утопленным стыком.
	var a := Vector3(0.451, -0.30, 3.864)
	var b := Vector3(0.321, -0.4733, 3.8396)
	var c := Vector3(0.321, -0.543, 3.7894)
	var h := Vector3(-0.004, 0.004, -0.007)
	var w := Vector3(0.005, 0, -0.0034)
	for span in [[a, b], [b, c]]:
		var start: Vector3 = span[0]
		var end: Vector3 = span[1]
		_quad(st, start-h, end-h, end+h, start+h, Color("0e0f11"))
		_quad(st, start+h, end+h, end+h+w, start+h+w, Color("424348"))
		_quad(st, start+w-h, end+w-h, end+w+h, start+w+h, Color("1f2022"))

# Единый выступающий блок на левой стенке. Оси вдоль борта и вниз.
static func _wall_block(st: SurfaceTool) -> void:
	var center := Vector3(0.472, -0.397, 3.402)
	var u := Vector3.BACK * 0.145
	var v := Vector3.DOWN * 0.087
	var corners := [-u-v, u-v, u+v, v-u]
	for i in 4:
		var a: Vector3 = center + corners[i]
		var b: Vector3 = center + corners[(i+1)%4]
		var inset := Vector3.RIGHT * 0.018
		_quad(st, a, b, b+inset, a+inset, Color("101113"))
		_rivet(st, center + corners[i] * 0.89, Vector3.BACK, Vector3.DOWN, Vector3.LEFT)
	_quad(st, center-u-v, center+u-v, center+u+v, center-u+v, Color("303236"))
	for i in 10:
		var mount := center + Vector3.BACK * (i - 4.5) * 0.024
		var lamp := mount + Vector3.UP * 0.026 + Vector3.LEFT * 0.001
		var w := Vector3.BACK * 0.009
		var h := Vector3.DOWN * 0.006
		_quad(st, lamp-w-h, lamp+w-h, lamp+w+h, lamp-w+h, Color("777469") if i in [2, 6] else Color("464443"))
		mount += Vector3.DOWN * 0.012
		if i >= 6:
			continue
		_rivet(st, mount, Vector3.BACK, Vector3.DOWN, Vector3.LEFT)
		var tip := mount + Vector3(-0.021, -0.009 if i in [1, 4] else 0.009, 0)
		for k in 6:
			var angle := TAU * k / 6
			var a := Vector3(0, cos(angle), sin(angle)) * 0.0025
			var b := a.rotated(Vector3.RIGHT, TAU / 6)
			_quad(st, mount+a, mount+b, tip+b, tip+a, Color("94948e") * (0.8 - 0.37*cos(angle)))
			st.set_color(Color("acaca3"))
			st.add_vertex(tip)
			st.add_vertex(tip+a)
			st.add_vertex(tip+b)

# Середина обода в плоскости лобового стекла. Радиус в мм через 10° от -10° до 90°.
const ARCH_RADII := [334, 326, 321, 319, 319, 322, 324, 326, 329, 329, 327]
const ARCH_UP := Vector3(0, 1, -0.8)
const ARCH_CENTER := Vector3(0.0127, 0.15, 4.0465)

static func _windscreen(st: SurfaceTool) -> void:
	var up := ARCH_UP.normalized()
	var normal := up.cross(Vector3.RIGHT)
	# Профиль планки от внутренней кромки к наружной. Высота над рамой в мм.
	var profile := [Vector2(-11, -2), Vector2(-10, 3), Vector2(-8, 4),
		Vector2(8, 4), Vector2(10, 3), Vector2(11, -2)]
	var tones := [Color("17181a"), Color("515357"), Color("303236"), Color("202225"), Color("121315")]
	var previous := PackedVector3Array()
	for i in 81:
		# Оставляем вырезы под крепления по обеим сторонам окна.
		var index := mini(i, 80 - i)
		if index > 15 and index < 22:
			previous.clear()
			continue
		var step := index * 0.25
		var radius := lerpf(ARCH_RADII[floori(step)], ARCH_RADII[ceili(step)], fmod(step, 1.0))
		var angle := deg_to_rad(-10 + 2.5 * i)
		var radial := Vector3.RIGHT * cos(angle) + up * sin(angle)
		var center := ARCH_CENTER + radial * radius * 0.001
		var row := PackedVector3Array()
		for p in profile:
			row.append(center + (radial * p.x + normal * p.y) * 0.001)
		if not previous.is_empty():
			for j in tones.size():
				_quad(st, previous[j], previous[j+1], row[j+1], row[j], tones[j])
		if index in [0, 15, 22]:
			_quad(st, row[0], row[2], row[3], row[5], tones[0])
		if index in [4, 12, 25, 35]:
			_rivet(st, center + normal * 0.004, radial, normal.cross(radial), normal)
		previous = row

static func _rivet(st: SurfaceTool, center: Vector3, u: Vector3, v: Vector3, normal: Vector3) -> void:
	var top := center + normal * 0.0016
	for i in 10:
		var angle := TAU * i / 10
		var a := u * cos(angle) + v * sin(angle)
		var b := u * cos(angle + TAU / 10) + v * sin(angle + TAU / 10)
		var shade := 0.28 + 0.13 * a.y
		_quad(st, center + a * 0.005, center + b * 0.005, top + b * 0.0035,
			top + a * 0.0035, Color(shade, shade, shade))
		st.set_color(Color("535456"))
		st.add_vertex(top)
		st.add_vertex(top + a * 0.0035)
		st.add_vertex(top + b * 0.0035)
	top += normal * 0.0003
	u *= 0.0027
	v *= 0.0006
	_quad(st, top-u-v, top+u-v, top+u+v, top-u+v, Color("17181a"))
