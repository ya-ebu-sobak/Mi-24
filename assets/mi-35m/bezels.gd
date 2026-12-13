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
	material.vertex_color_is_srgb = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rims := MeshInstance3D.new()
	rims.name = "Bezels"
	rims.mesh = st.commit()
	rims.material_override = material
	rims.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(rims)
	preload("res://assets/mi-35m/left_console.gd").attach(body, _key)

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
		var tones := [0.065, 0.22 + 0.115 * light, 0.125 + 0.04 * light, 0.17 - 0.095 * light, 0.04]
		if profile == HEAD:
			tones = [0.11, 0.44 + 0.24 * light, 0.32 + 0.06 * light]
		for k in profile.size() - 1:
			var t: float = tones[k]
			st.set_color(Color(t * 0.91, t, t * 1.07))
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
	var rotation := fmod(center.x * 0.17 + center.y * 0.08, PI)
	for angle in [rotation, rotation + PI / 2]:
		for corner: Vector2 in [Vector2(-3, -0.8), Vector2(3, -0.8), Vector2(3, 0.8),
				Vector2(-3, -0.8), Vector2(3, 0.8), Vector2(-3, 0.8)]:
			st.add_vertex(_point(center, corner.rotated(angle), 3.0))

# Локальные оси каждой накладки в метрах. Верх кнопки и фаски входят в общую сетку.
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	st.set_color(color)
	for point in [a, b, c, a, c, d]:
		st.add_vertex(point)

static func _key(st: SurfaceTool, origin: Vector3, u: Vector3, v: Vector3, red := false, round_key := false) -> void:
	var normal := u.cross(v).normalized()
	if normal.dot(Vector3(0.02, 0.12, 3.5) - origin) < 0:
		normal = -normal
	var face := Color("8e3928") if red else Color("39434d")
	var bezel: Array[Vector3] = []
	const SEGMENTS := 12
	for i in SEGMENTS:
		var a := TAU * i / SEGMENTS
		var x := cos(a)
		var y := sin(a)
		if not round_key:
			x = signf(x) * pow(absf(x), 0.32) if absf(x) > 0.001 else 0
			y = signf(y) * pow(absf(y), 0.32) if absf(y) > 0.001 else 0
		bezel.append(u * x + v * y)
	# Радиус и высота поясов от основания до края клавиши.
	var profile := [Vector2(1.27, -0.003), Vector2(1.27, 0.0023), Vector2(1.14, 0.0027),
		Vector2(0.97, 0.0027), Vector2(0.89, 0.002), Vector2(0.88, 0.0059),
		Vector2(0.8, 0.0067), Vector2(0.63, 0.00655)]
	var colors := [Color("101113"), Color("424141"), Color("242426"), Color("111114"), Color("1d1f21"), face * 1.23, face]
	var axis := v.normalized() * (0.0 if round_key else 0.24)
	for j in profile.size() - 1:
		for i in SEGMENTS:
			var a := bezel[i]
			var b := bezel[(i + 1) % SEGMENTS]
			var lo: Vector2 = profile[j]
			var hi: Vector2 = profile[j + 1]
			var ca := a.dot(axis)
			var cb := b.dot(axis)
			var p := origin + a * lo.x + normal * (lo.y + (ca if j >= 5 else 0.0))
			var q := origin + b * lo.x + normal * (lo.y + (cb if j >= 5 else 0.0))
			var r := origin + b * hi.x + normal * (hi.y + (cb if j >= 4 else 0.0))
			var t := origin + a * hi.x + normal * (hi.y + (ca if j >= 4 else 0.0))
			var shade := 0.87 + 0.55 * a.normalized().y
			_quad(st, p, q, r, t, colors[j] * shade)
			if j == 6:
				st.set_color(face)
				for pt in [origin + normal * 0.0064, r, t]:
					st.add_vertex(pt)
	var mark := origin + normal * 0.00695
	if round_key:
		var light := Color("c1a068") if red else Color("adada1")
		for i in SEGMENTS:
			st.set_color(light)
			for pt in [mark, mark + bezel[i] * 0.24, mark + bezel[(i + 1) % SEGMENTS] * 0.24]:
				st.add_vertex(pt)
	else:
		var up := v + normal * v.length() * 0.38
		mark -= up * 0.36
		u *= 0.54
		up *= 0.092
		_quad(st, mark - u - up, mark + u - up, mark + u + up, mark - u + up, Color("c8c4ae"))

static func _controls(st: SurfaceTool) -> void:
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
			Vector3.BACK * 0.009, Vector3.DOWN * 0.011, i == 9, i == 9)
	for row in [-0.456, -0.335]:
		for i in 10:
			var z := 3.402 + (i - 4.5) * 0.024
			_key(st, Vector3(0.472, row, z), Vector3.BACK * 0.008, Vector3.DOWN * 0.010)
	_wall_block(st)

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
	_quad(st, center-u-v, center+u-v, center+u+v, center-u+v, Color("364c58"))
	for i in 10:
		var mount := center + Vector3.BACK * (i - 4.5) * 0.024
		var lamp := mount + Vector3.UP * 0.026 + Vector3.LEFT * 0.001
		var w := Vector3.BACK * 0.009
		var h := Vector3.DOWN * 0.006
		_quad(st, lamp-w-h, lamp+w-h, lamp+w+h, lamp-w+h, Color("777469") if i in [2, 6] else Color("464443"))
		mount += Vector3.DOWN * 0.012
		if i >= 6:
			continue
		_wall_toggle(st, mount, i in [1, 4])

	# Перегородки между группами и нижняя кромка боковой стенки.
	for z in [3.354, 3.426]:
		_wall_plate(st, Vector3(0.458, -0.397, z), 2, 164, 0.472)
	_wall_plate(st, Vector3(0.477, -0.742, 3.261), 620, 6)

	# Два ряда тумблеров под окном, отдельная узкая секция над центральным блоком.
	var upper := Vector3(0.477, -0.217, 3.078)
	_wall_plate(st, upper, 310, 158)
	for i in 9:
		var axis := upper + Vector3.BACK * (i - 4) * 0.032
		for row in 2:
			var mount := axis + Vector3.DOWN * (row * 0.073 - 0.036)
			if row == 0 and i in [3, 4, 5]:
				_wall_knob(st, mount, 0.009)
			else:
				_wall_toggle(st, mount, (i + row) % 4 != 0)
	for i in [-1, 1]:
		_wall_plate(st, upper + Vector3(-0.015, 0, i * 0.048), 2, 158, upper.x)
	_wall_plate(st, upper + Vector3.LEFT * 0.002, 300, 2, upper.x)
	var strip := Vector3(0.478, -0.258, 3.347)
	_wall_plate(st, strip, 157, 59)
	for i in 3:
		_wall_toggle(st, strip + Vector3.BACK * (i - 1) * 0.036, true)

	# Небольшие группы ближе к креслу и возле края наклонной консоли.
	for row in 2:
		var bar := Vector3(0.476, -0.344 - 0.063 * row, 3.006)
		_wall_plate(st, bar, 166, 51)
		for i in 5:
			_wall_knob(st, bar + Vector3.BACK * (i - 2) * 0.031, 0.011)
	var rear := Vector3(0.477, -0.365, 3.17)
	_wall_plate(st, rear, 124, 95)
	_wall_knob(st, rear + Vector3.UP * 0.021, 0.018)
	for i in 3:
		_wall_toggle(st, rear + Vector3(0, -0.021, (i - 1) * 0.034), true)
	# Узкие кассеты в промежутке до нового края.
	for row in 2:
		var cassette := Vector3(0.476, -0.339 - 0.126 * row, 3.558)
		_wall_plate(st, cassette, 17, 110)
		for i in 3:
			_wall_knob(st, cassette + Vector3.UP * (i - 1) * 0.032, 0.007)
	for i in 2:
		var unit := Vector3(0.474 + 0.003 * i, -0.604, 3.333 + 0.145 * i)
		_wall_plate(st, unit, 128, 199)
		for j in 2:
			var col := unit + Vector3.BACK * (j - 0.5) * 0.065
			_wall_knob(st, col + Vector3.UP * 0.057, 0.022 if i == 1 else 0.015)
			_wall_knob(st, col - Vector3.UP * 0.012, 0.015 if i == 1 else 0.022)
			_wall_toggle(st, col - Vector3.UP * 0.067, i == j)
		_wall_mark(st, unit + Vector3.UP * 0.023, 99, 3, Color("747169"))
	var dial := Vector3(0.477, -0.505, 3.164)
	_wall_plate(st, dial, 140, 135)
	_wall_knob(st, dial, 0.038)
	_wall_plate(st, Vector3(0.477, -0.644, 3.144), 180, 104)
	for i in 4:
		_wall_toggle(st, Vector3(0.477, -0.659, 3.093 + i * 0.034), true)
	var grille := Vector3(0.48, -0.51, 2.997)
	_wall_plate(st, grille, 146, 122)
	for i in 8:
		_wall_mark(st, grille + Vector3.UP * (i - 3.5) * 0.011, 108, 6, Color("101114"))

# Координаты в модели, размеры накладок в миллиметрах. Все грани в общей сетке.
static func _wall_plate(st: SurfaceTool, center: Vector3, width: float, height: float, rear_x := 0.4902) -> void:
	var u := Vector3.BACK * width * 0.0005
	var v := Vector3.DOWN * height * 0.0005
	var corners := [-u-v, u-v, u+v, v-u]
	var depth := Vector3.RIGHT * (rear_x - center.x)
	var large := width > 40 and height > 40
	for i in 4:
		var a: Vector3 = center + corners[i]
		var b: Vector3 = center + corners[(i + 1) % 4]
		_quad(st, a, b, b + depth, a + depth, Color("6c8087") if i == 0 else Color("111215"))
	if not large:
		_quad(st, center-u-v, center+u-v, center+u+v, center-u+v, Color("3a5059"))
	else:
		# Окрашенная фаска и лёгкая тень под верхним рядом тумблеров.
		var du := u.normalized() * 0.002
		var dv := v.normalized() * 0.002
		var inner := [du+dv, dv-du, -du-dv, du-dv]
		for i in 4:
			var a: Vector3 = center + corners[i]
			var b: Vector3 = center + corners[(i + 1) % 4]
			_quad(st, a + Vector3.RIGHT * 0.001, b + Vector3.RIGHT * 0.001,
				b + inner[(i + 1) % 4], a + inner[i], Color("728992") if i == 0 else Color("23313b"))
		var x := u - du
		var y := v - dv
		for point: Vector3 in [-x-y, x-y, x+y, -x-y, x+y, y-x]:
			st.set_color(Color("435d69") if point.y > 0 else Color("2e414c"))
			st.add_vertex(center + point)
		for sign_at_corner in [-1, 1]:
			var screw: Vector3 = center + (u + v - (Vector3.BACK + Vector3.DOWN) * 0.009) * sign_at_corner
			_rivet(st, screw, Vector3.BACK, Vector3.DOWN, Vector3.LEFT)

static func _wall_mark(st: SurfaceTool, p: Vector3, width: float, height: float, color: Color) -> void:
	var u := Vector3.BACK * width * 0.0005
	var v := Vector3.DOWN * height * 0.0005
	p += Vector3.LEFT * 0.0006
	_quad(st, p-u-v, p+u-v, p+u+v, p-u+v, color)

static func _wall_knob(st: SurfaceTool, mount: Vector3, radius: float) -> void:
	var tip := mount + Vector3.LEFT * (0.009 + radius * 0.4)
	for i in 20:
		var a := Vector3.UP.rotated(Vector3.RIGHT, TAU * i / 20) * radius
		var b := a.rotated(Vector3.RIGHT, TAU / 20)
		_quad(st, mount+a, mount+b, tip+b*0.84, tip+a*0.84, Color("313942") * (0.96 + 0.44 * a.y / radius) * (0.65 if i % 2 else 1.0))
		st.set_color(Color("454c51"))
		st.add_vertex(tip)
		st.add_vertex(tip+a*0.84)
		st.add_vertex(tip+b*0.84)
	_wall_mark(st, tip + Vector3.UP * radius * 0.45, 2, radius * 520, Color("aaa58f"))

static func _wall_toggle(st: SurfaceTool, mount: Vector3, down: bool) -> void:
	_rivet(st, mount, Vector3.BACK, Vector3.DOWN, Vector3.LEFT)
	# Плоская шайба под осью.
	for i in 12:
		var u := Vector3.UP.rotated(Vector3.RIGHT, TAU*i/12.0)
		var v := u.rotated(Vector3.RIGHT, TAU/12.0)
		var ring := mount + Vector3.LEFT * 0.00035
		_quad(st, ring+u*0.0075, ring+v*0.0075, ring+v*0.004, ring+u*0.004,
			Color("171e25") * (1.1 - 0.5 * u.y))
	var tip := mount + Vector3(-0.021, -0.009 if down else 0.009, 0)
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
	var tones := [Color("17181a"), Color("566b71"), Color("364c58"), Color("202225"), Color("121315")]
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
		var shade := 0.37 + 0.18 * a.y
		_quad(st, center + a * 0.005, center + b * 0.005, top + b * 0.0035,
			top + a * 0.0035, Color(shade, shade, shade))
		st.set_color(Color("667177"))
		st.add_vertex(top)
		st.add_vertex(top + a * 0.0035)
		st.add_vertex(top + b * 0.0035)
	top += normal * 0.0003
	u *= 0.0027
	v *= 0.0006
	_quad(st, top-u-v, top+u-v, top+u+v, top-u+v, Color("17181a"))
