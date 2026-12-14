extends Node3D

# Нос смотрит вдоль −Z. Все участники делят одну сетку на каждый силуэт.
enum Style { SPORT, CLASSIC, CLUB, RESCUE }
const LIVERY := preload("res://arena/livery.gdshader")
const SPIN := 13.37
const CABIN := preload("res://arena/cabin.gdshader")
const BLADES := preload("res://arena/rotors.gdshader")
const GLOW := preload("res://arena/glow.gdshader")
const SKY := preload("res://arena/sky.gdshader")

var _body: MeshInstance3D
var _tail: MeshInstance3D
var _finish: ShaderMaterial
var _pulse: ShaderMaterial
var _thrust := 0.0
var _phase := 0.0
var _rotary := false
var _origin := 0.0

func configure(team: int, number: int, hull: ArrayMesh, light: ArrayMesh) -> void:
	if not _body:
		_body = MeshInstance3D.new()
		_body.name = "Shell"
		_finish = ShaderMaterial.new()
		_body.material_override = _finish
		add_child(_body)
		_tail = MeshInstance3D.new()
		_tail.name = "Glow"
		_tail.extra_cull_margin = 0.67
		_tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pulse = ShaderMaterial.new()
		_tail.material_override = _pulse
		add_child(_tail)
	_body.mesh = hull
	_rotary = hull.has_meta(&"rotors")
	var finish := CABIN if _rotary else LIVERY
	if _finish.shader != finish:
		_finish.shader = finish
		_pulse.shader = BLADES if _rotary else GLOW
	_tail.mesh = hull.get_meta(&"rotors") if _rotary else light
	if _rotary:
		_pulse.set_shader_parameter("gold", team == 1)
	else:
		_pulse.set_shader_parameter("size_factor", hull.get_meta(&"wake", 1.0))
		_pulse.set_shader_parameter("power", 0.0)
	_finish.set_shader_parameter("gold", team == 1)
	_finish.set_shader_parameter("number", clampi(number, 1, 4))
	_phase = fposmod(float(number) * 1.73, TAU)
	_origin = _phase
	_thrust = 0.0
	_pulse.set_shader_parameter("phase", _phase)
	if is_inside_tree():
		_sky()

func _ready() -> void:
	if _finish:
		_sky()

func _sky() -> void:
	# Отражаем ту же карту облаков, без дополнительной камеры.
	_finish.set_shader_parameter("compat", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	_finish.set_shader_parameter("clouds", false)
	var env := get_world_3d().environment
	if not env or not env.sky:
		return
	var sky := env.sky.sky_material as ShaderMaterial
	if sky and sky.shader == SKY:
		for key in ["grain", "sunlight", "simple"]:
			_finish.set_shader_parameter(key, sky.get_shader_parameter(key))
		_finish.set_shader_parameter("clouds", true)

func animate(speed_fraction: float, dt: float, boost: bool, simulation_seconds := -1.0) -> void:
	if not _pulse:
		return
	if _rotary:
		# Угол привязан к времени симуляции, а не к системным часам.
		var angle := (_origin + simulation_seconds * SPIN if simulation_seconds >= 0.0
				else _phase + maxf(dt, 0.0) * SPIN)
		var next := fposmod(angle, TAU)
		if next != _phase:
			_phase = next
			_pulse.set_shader_parameter("phase", _phase)
		return
	if dt <= 0.0:
		return
	var speed := clampf(speed_fraction, 0.0, 1.0)
	var target := 1.0 if boost else speed * 0.56
	if target == 0.0 and _thrust == 0.0:
		return
	_thrust = move_toward(_thrust, target, dt * 3.8)
	_phase = fposmod(_phase + dt * (5.0 + speed * 9.0), TAU)
	_pulse.set_shader_parameter("phase", _phase)
	_pulse.set_shader_parameter("power", _thrust)

class Shape:
	const Rescue := preload("res://arena/rescue.gd")
	const Frames := preload("res://arena/airframes.gd")
	# Номер поверхности в UV2.x выбирает материал в livery.gdshader.
	# Младший бит вершины указывает сторону, старший — следующий ряд.
	const FACE := [0, 1, 3, 0, 3, 2]
	const REVERSE := [0, 3, 1, 0, 2, 3]
	# Продольные сечения, от носа к хвосту. Z, подъём и две полуоси.
	const BODY := [
		Vector4(-6.42, -0.23, 0.022, 0.023), Vector4(-6.38, -0.23, 0.10, 0.11),
		Vector4(-6.18, -0.21, 0.23, 0.22), Vector4(-5.78, -0.17, 0.36, 0.31),
		Vector4(-5.10, -0.10, 0.53, 0.42), Vector4(-4.23, -0.04, 0.66, 0.53),
		Vector4(-3.30, 0.01, 0.72, 0.63), Vector4(-2.10, 0.04, 0.78, 0.715),
		Vector4(-1.22, 0.05, 0.86, 0.77), Vector4(-0.35, 0.06, 0.93, 0.80),
		Vector4(0.66, 0.07, 0.92, 0.78), Vector4(1.59, 0.07, 0.81, 0.73),
		Vector4(2.64, 0.07, 0.69, 0.65), Vector4(3.56, 0.07, 0.62, 0.59),
		Vector4(4.36, 0.07, 0.56, 0.54),
	]
	const RIM := [
		Vector4(4.54, 0.07, 0.55, 0.53),
		Vector4(4.57, 0.07, 0.51, 0.51), Vector4(4.65, 0.07, 0.51, 0.51),
		Vector4(5.08, 0.07, 0.464, 0.464), Vector4(5.14, 0.07, 0.45, 0.45),
		Vector4(5.14, 0.07, 0.412, 0.412), Vector4(4.94, 0.07, 0.37, 0.37),
		Vector4(4.63, 0.07, 0.33, 0.33),
	]
	const GLASS := [
		Vector4(-4.46, 0.33, 0.14, 0.045), Vector4(-4.13, 0.41, 0.26, 0.12),
		Vector4(-3.76, 0.46, 0.43, 0.33), Vector4(-3.15, 0.49, 0.52, 0.64),
		Vector4(-2.63, 0.515, 0.58, 0.819), Vector4(-2.15, 0.535, 0.61, 0.90),
		Vector4(-1.74, 0.545, 0.62, 0.89), Vector4(-1.10, 0.56, 0.614, 0.805),
		Vector4(-0.27, 0.565, 0.57, 0.62), Vector4(0.59, 0.56, 0.45, 0.45),
		Vector4(1.65, 0.52, 0.31, 0.29), Vector4(2.45, 0.50, 0.14, 0.18),
	]
	# У крыла, оперения и киля задаём вылет, подъём и две кромки.
	const WING := [
		Vector4(0.45, -0.085, -2.60, 2.52), Vector4(0.84, -0.085, -2.17, 2.31),
		Vector4(1.12, -0.10, -1.81, 2.23), Vector4(1.48, -0.11, -1.46, 2.20),
		Vector4(2.66, -0.038, -0.55, 2.22), Vector4(4.69, 0.123, 1.00, 2.28),
		Vector4(5.01, 0.154, 1.26, 2.28), Vector4(5.13, 0.17, 1.40, 2.25),
		Vector4(5.17, 0.176, 1.55, 2.17),
	]
	const TAIL := [
		Vector4(0.35, 0.30, 2.55, 4.79), Vector4(0.66, 0.27, 3.05, 4.98),
		Vector4(1.92, 0.42, 4.29, 5.38), Vector4(2.19, 0.45, 4.56, 5.44),
		Vector4(2.27, 0.46, 4.71, 5.41),
	]
	const FIN := [
		Vector4(0.49, 0, 0.48, 4.76), Vector4(0.80, 0, 1.37, 4.89),
		Vector4(1.00, 0, 2.31, 5.00), Vector4(1.18, 0, 2.77, 5.04),
		Vector4(2.76, 0, 4.15, 5.51), Vector4(2.85, 0, 4.29, 5.52),
		Vector4(2.88, 0, 4.42, 5.45),
	]
	const CHORD := [0.0, 0.012, 0.048, 0.14, 0.30, 0.53, 0.74, 0.92, 1.0]
	const CAMBER := [0.003, 0.023, 0.043, 0.063, 0.070, 0.058, 0.037, 0.015, 0.004]
	var st := SurfaceTool.new()
	var _hulls: Dictionary[int, ArrayMesh] = {}
	var _style := Style.SPORT

	func hull(kind: Style = Style.SPORT) -> ArrayMesh:
		if _hulls.has(kind):
			return _hulls[kind]
		_style = kind
		st.clear()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if kind == Style.RESCUE:
			_tube(Rescue.CABIN, 10)
			_tube(Rescue.ROOF, 11)
			_tube(Rescue.BOOM, 12)
			for side in [-1.0, 1.0]:
				_wing(Rescue.TAIL, side, 4)
			Rescue.new().details(st)
			var shell := _finish_hull()
			shell.set_meta(&"rotors", Rescue.discs())
			return shell
		var body := BODY.duplicate()
		var wing := WING
		var tail := TAIL
		var fin := FIN
		var wake := 1.0
		if kind != Style.SPORT:
			var club := kind == Style.CLUB
			body = (Frames.CLUB_BODY if club else Frames.CLASSIC_BODY).duplicate()
			wing = Frames.CLUB_WING if club else Frames.CLASSIC_WING
			tail = Frames.CLUB_TAIL if club else Frames.CLASSIC_TAIL
			fin = Frames.CLUB_FIN if club else Frames.CLASSIC_FIN
			wake = 0.42 if club else 1.0
		# Хвостовой срез общий, у мотопланера он заметно уже.
		for s: Vector4 in RIM:
			body.append(Vector4(s.x, s.y, s.z * wake, s.w * wake))
		_tube(body, 0)
		_tube(GLASS, 1)
		for sign_x in [-1.0, 1.0]:
			_wing(wing, sign_x, 2)
			_wing(tail, sign_x, 4)
		_wing(fin, 1.0, 6)
		if kind == Style.CLASSIC:
			_wing(fin, -1.0, 6)
		var mesh := _finish_hull()
		mesh.set_meta(&"wake", wake)
		return mesh

	func _finish_hull() -> ArrayMesh:
		st.generate_normals()
		st.index()
		var mesh := st.commit()
		st.clear()
		_hulls[_style] = mesh
		return mesh

	func _vertex(p: Vector3, uv: Vector2, layer: int) -> void:
		st.set_uv(uv)
		st.set_uv2(Vector2(layer, _style))
		st.add_vertex(p)

	func _canopy(p: Vector3) -> Vector3:
		if _style == Style.CLASSIC:
			return Vector3(p.x * 1.12, p.y * 1.11, p.z * 0.92 + 0.26)
		return Vector3(p.x * 0.83, p.y * 0.81 - 0.025 - maxf(0.0, p.z - 0.30) * 0.09, p.z)

	func _tube(shape: Array, layer: int) -> void:
		const COUNT := 32
		for i in shape.size() - 1:
			# На задней кромке не сглаживаем торец с внешней обшивкой.
			var back := layer == 0 and i >= shape.size() - 4
			st.set_smooth_group(i if back else layer)
			for k in COUNT:
				for id in FACE:
					var s: Vector4 = shape[i + (id >> 1)]
					var u := float(k + (id & 1)) / COUNT
					var angle := fposmod(u, 1.0) * TAU
					var point := Vector3(sin(angle) * s.z, s.y + cos(angle) * s.w, s.x)
					if layer == 10:
						point = Rescue.cabin_point(s, angle)
					if layer == 1 and _style != Style.SPORT:
						# Оставляем окраску стекла в исходных координатах.
						_vertex(_canopy(point), Vector2(point.y, point.z), layer)
					else:
						_vertex(point, Vector2(u, s.x), 8 if back and i > shape.size() - 4 else layer)
		st.set_smooth_group(-1)
		for end in [false, true]:
			var last: Vector4 = shape.back() if end else shape.front()
			var center := Vector3(0, last.y, last.x)
			for k in COUNT:
				for j in ([0, 1, -1] if end else [1, 0, -1]):
					var angle: float = TAU * (k + j) / COUNT
					var d := Vector2.ZERO if j < 0 else Vector2(sin(angle), cos(angle))
					var point := center + Vector3(d.x * last.z, d.y * last.w, 0)
					if layer == 1 and _style != Style.SPORT:
						point = _canopy(point)
					_vertex(point, d, 9 if end else 0)

	func _wing(shape: Array, side: float, layer: int) -> void:
		for face in [0, 1]:
			st.set_smooth_group(layer + face)
			var order := FACE if (face == 0) == (side > 0.0) else REVERSE
			for i in shape.size() - 1:
				for k in CHORD.size() - 1:
					for id in order:
						_foil(shape[i + (id & 1)], k + (id >> 1), side, face, layer)
		st.set_smooth_group(-1)
		for k in [0, CHORD.size() - 1]:
			for i in shape.size() - 1:
				var forward: bool = (k == 0) == (side < 0.0)
				for id in (FACE if forward else REVERSE):
					_foil(shape[i + (id & 1)], k, side, id >> 1, layer)
		for k in CHORD.size() - 1:
			for id in (FACE if side < 0.0 else REVERSE):
				_foil(shape.back(), k + (id & 1), side, id >> 1, layer)

	func _foil(section: Vector4, index: int, side: float, face: int, layer: int) -> void:
		var extent := section.w - section.z
		var t: float = CHORD[index]
		var depth: float = CAMBER[index] * extent
		if layer == 6:
			depth *= 0.72
		elif face == 1:
			depth *= 0.65
		var point := Vector3(section.x * side, section.y + (depth if face == 0 else -depth),
				lerpf(section.z, section.w, t))
		if layer == 6:
			point = Vector3(-point.y * side, section.x, point.z)
			if side < 0.0:
				face = 1 - face
		_vertex(point, Vector2(t, extent), layer + face)

	func plume() -> ArrayMesh:
		_style = Style.SPORT
		st.clear()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for id in FACE:
			var a := -1.0 if (id & 1) == 0 else 1.0
			var b := float(id >> 1)
			_vertex(Vector3(a * 0.64, 0.07, 5.14 + b * 3.7), Vector2(a, b), 0)
		return st.commit()
