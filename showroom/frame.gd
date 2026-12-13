extends RefCounted

# Внутренняя отделка фонаря. Все профили, скобы и заклёпки рисуем одним мешем.
const SEAL := Color("182024")
const INK := Color("273038")
const COAT := Color("758179")
const EDGE := Color("98a39a")
const STEEL := Color("a9aa9c")
const CURVE := [
	Vector3(0.000, 2.665, -3.750), Vector3(0.090, 2.665, -3.750),
	Vector3(0.168, 2.662, -3.742), Vector3(0.239, 2.635, -3.718),
	Vector3(0.296, 2.591, -3.690), Vector3(0.348, 2.526, -3.649),
	Vector3(0.390, 2.440, -3.602), Vector3(0.427, 2.333, -3.552),
	Vector3(0.444, 2.220, -3.527), Vector3(0.457, 2.116, -3.510),
	Vector3(0.465, 2.003, -3.508),
]
var _mesh := SurfaceTool.new()

func build() -> MeshInstance3D:
	_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sign_x in [-1, 1]:
		var previous := _section(0, sign_x)
		for i in range(1, 81):
			var next := _section(float(i) / 8.0, sign_x)
			_profile(previous, next, 0.023)
			previous = next
		for t in [0.38, 0.88, 1.94, 2.56, 3.13, 3.82, 4.50, 5.74, 6.23, 6.72, 7.20, 7.69, 8.21, 8.84, 9.45]:
			_stud(_section(t, sign_x), 0.005)
		_plate(_section(5.1, sign_x), 0.023, 0.028)
		_plate(_section(1.32, sign_x), 0.022, 0.029)
		_rail(sign_x)
	_crown()
	var frame := MeshInstance3D.new()
	frame.name = "WindowTrim"
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := StandardMaterial3D.new()
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.metallic = 0.21
	paint.roughness = 0.53
	_mesh.set_material(paint)
	_mesh.index()
	frame.mesh = _mesh.commit()
	return frame

func _curve(t: float, side: int) -> Vector3:
	var i := clampi(floori(t), 0, CURVE.size() - 2)
	var a: Vector3 = CURVE[i]
	var b: Vector3 = CURVE[i + 1]
	var before: Vector3 = CURVE[i - 1] if i > 0 else a * 2 - b
	var after: Vector3 = CURVE[i + 2] if i + 2 < CURVE.size() else b * 2 - a
	return a.cubic_interpolate(b, before, after, t - i) * Vector3(side, 1, 1)

# Ось X идёт по дуге, Y — поперёк обода, Z смотрит внутрь кабины.
func _section(t: float, side: int) -> Transform3D:
	var x := (_curve(t + 0.005, side) - _curve(t - 0.005, side)).normalized() * side
	var y := Vector3.BACK.cross(x).normalized()
	var inset := 0.017 + 0.019 * smoothstep(2.0, 6.0, t) - 0.017 * smoothstep(7.0, 10.0, t)
	return Transform3D(Basis(x, y, x.cross(y)), _curve(t, side) - y * inset)

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, paint: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	_mesh.set_color(paint)
	_mesh.set_normal(normal)
	for vertex in [a, c, b, a, d, c]:
		_mesh.add_vertex(vertex)

func _stripe(a: Transform3D, b: Transform3D, start: Vector2, end: Vector2, paint: Color) -> void:
	var u := Vector3(0, start.x, start.y)
	var v := Vector3(0, end.x, end.y)
	if (b.origin - a.origin).dot(a.basis.x) < 0:
		_quad(b * u, a * u, a * v, b * v, paint)
	else:
		_quad(a * u, b * u, b * v, a * v, paint)

func _profile(a: Transform3D, b: Transform3D, r: float) -> void:
	var points := [Vector2(-r, -0.044), Vector2(-r, -0.005), Vector2(-r + 0.004, 0),
		Vector2(-r + 0.009, 0), Vector2(-r + 0.012, 0.003), Vector2(r - 0.009, 0.003),
		Vector2(r - 0.006, 0), Vector2(r, 0), Vector2(r, -0.036)]
	var tones := [SEAL, INK, SEAL, EDGE, COAT, COAT.darkened(0.28), INK, SEAL]
	for i in tones.size():
		_stripe(a, b, points[i], points[i + 1], tones[i])

func _rail(side: int) -> void:
	var a := Vector3(0.123 * side, 2.648, -3.805)
	var b := Vector3(0.184 * side, 2.251, -4.339)
	var x := Vector3.RIGHT * side
	var y := (a - b).normalized()
	var z := x.cross(y).normalized() * side
	x = y.cross(z).normalized()
	var basis := Basis(y, -x, z)
	var lower := Transform3D(basis, b)
	var upper := Transform3D(basis, a)
	_stripe(lower, upper, Vector2(-0.025, -0.016), Vector2(-0.023, 0), SEAL)
	_stripe(lower, upper, Vector2(-0.023, 0), Vector2(-0.020, 0.003), EDGE)
	_stripe(lower, upper, Vector2(-0.020, 0.003), Vector2(0.020, 0.003), INK.lightened(0.09))
	_stripe(lower, upper, Vector2(0.020, 0.003), Vector2(0.023, 0), STEEL.darkened(0.25))
	_stripe(lower, upper, Vector2(0.023, 0), Vector2(0.025, -0.016), SEAL)
	for u in [0.09, 0.26, 0.43, 0.6, 0.77, 0.94]:
		_stud(Transform3D(basis, b.lerp(a, u)), 0.004)

# Узкая дуга уплотнителя между стойками. По краям она уходит за обшивку.
func _crown() -> void:
	var previous := Transform3D.IDENTITY
	for i in 33:
		var t := (i - 16.0) / 16.0
		var position := Vector3(t * 0.115, 2.625 - t * t * 0.038, -3.866 - t * t * 0.044)
		var local := Basis(Vector3.BACK, atan(-0.66 * t))
		var current := Transform3D(local, position)
		if i != 0:
			_stripe(previous, current, Vector2(-0.007, -0.018), Vector2(-0.007, 0), SEAL)
			_stripe(previous, current, Vector2(-0.007, 0), Vector2(-0.004, 0.003), COAT)
			_stripe(previous, current, Vector2(-0.004, 0.003), Vector2(0.008, 0.003), INK)
			_stripe(previous, current, Vector2(0.008, 0.003), Vector2(0.070, 0.001), SEAL)
			_stripe(previous, current, Vector2(0.070, 0.001), Vector2(0.073, -0.018), INK)
		if i in [4, 10, 16, 22, 28]:
			_stud(current.translated_local(Vector3(0, 0.003, 0)), 0.0034)
		previous = current

func _plate(frame: Transform3D, w: float, h: float) -> void:
	var a := frame.translated_local(Vector3(-w, 0, 0.007))
	var b := frame.translated_local(Vector3(w, 0, 0.007))
	_profile(a, b, h)
	for x in [-w, w]:
		var edge := frame.translated_local(Vector3(x, 0, 0))
		_quad(edge * Vector3(0, -h, -0.021), edge * Vector3(0, h, -0.021),
			edge * Vector3(0, h, 0.007), edge * Vector3(0, -h, 0.007), INK)
	for x in [-0.012, 0.012]:
		for y in [-0.010, 0.010]:
			_stud(frame.translated_local(Vector3(x, y, 0.007)), 0.0045)

func _stud(frame: Transform3D, r: float) -> void:
	var base := frame.translated_local(Vector3(0, 0, 0.0035))
	var center := base * Vector3(0, 0, 0.002)
	for i in 10:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / 10.0) * r
		var b := a.rotated(Vector3.BACK, TAU / 10.0)
		_quad(base * a, base * b, base * (b * 0.69 + Vector3.BACK * 0.002),
			base * (a * 0.69 + Vector3.BACK * 0.002), SEAL.lightened(0.09))
		_mesh.set_normal(frame.basis.z)
		_mesh.set_color(STEEL)
		_mesh.add_vertex(center)
		_mesh.add_vertex(center + base.basis * (b * 0.69))
		_mesh.add_vertex(center + base.basis * (a * 0.69))
	var line := base.translated_local(Vector3(0, 0, 0.0022))
	line.basis = line.basis.rotated(line.basis.z, sin(frame.origin.y * 240.0))
	_quad(line * Vector3(-r * 0.53, -0.00055, 0), line * Vector3(r * 0.53, -0.00055, 0),
		line * Vector3(r * 0.53, 0.00055, 0), line * Vector3(-r * 0.53, 0.00055, 0), SEAL)
