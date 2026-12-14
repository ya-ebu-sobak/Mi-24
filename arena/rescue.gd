extends RefCounted

# Вымышленный горный вертолёт. Продольные сечения в формате Flyer.Shape.
const CABIN := [
	Vector4(-4.42, -0.40, 0.035, 0.034), Vector4(-4.38, -0.39, 0.29, 0.226),
	Vector4(-4.24, -0.35, 0.57, 0.428), Vector4(-3.98, -0.285, 0.863, 0.666),
	Vector4(-3.58, -0.187, 1.076, 0.891), Vector4(-3.08, -0.074, 1.178, 1.071),
	Vector4(-2.50, -0.016, 1.23, 1.146), Vector4(-1.85, -0.014, 1.261, 1.186),
	Vector4(-0.72, -0.014, 1.282, 1.213), Vector4(0.27, 0.01, 1.266, 1.186),
	Vector4(0.97, 0.074, 1.178, 1.103), Vector4(1.52, 0.144, 1.012, 0.962),
	Vector4(1.96, 0.23, 0.828, 0.792), Vector4(2.39, 0.312, 0.565, 0.566),
	Vector4(2.92, 0.383, 0.214, 0.296),
]
const ROOF := [
	Vector4(-2.84, 0.838, 0.203, 0.121), Vector4(-2.50, 0.916, 0.539, 0.247),
	Vector4(-1.88, 1.016, 0.787, 0.364), Vector4(-1.16, 1.065, 0.933, 0.55),
	Vector4(-0.41, 1.084, 0.974, 0.586), Vector4(0.45, 1.066, 0.946, 0.574),
	Vector4(1.20, 1.008, 0.847, 0.497), Vector4(1.78, 0.858, 0.50, 0.346),
	Vector4(2.21, 0.689, 0.19, 0.126),
]
const BOOM := [
	Vector4(1.74, 0.249, 0.73, 0.677), Vector4(2.18, 0.322, 0.684, 0.638),
	Vector4(2.77, 0.418, 0.524, 0.495), Vector4(3.66, 0.502, 0.377, 0.348),
	Vector4(4.36, 0.54, 0.292, 0.27), Vector4(4.80, 0.557, 0.247, 0.22),
	Vector4(5.105, 0.563, 0.172, 0.17),
]
const TAIL := [
	Vector4(0.21, 0.48, 3.24, 4.35), Vector4(0.64, 0.554, 3.47, 4.405),
	Vector4(1.24, 0.693, 3.793, 4.57), Vector4(1.48, 0.798, 3.96, 4.58),
	Vector4(1.55, 0.84, 4.096, 4.489),
]
const HUB := Vector3(0, 2.345, -0.731)
const RING := Vector3(0, 1.231, 5.796)
const FACE := [0, 1, 3, 0, 3, 2]
var _builder: SurfaceTool

# Плоские борта кабины плавно переходят в округлый нос.
static func cabin_point(s: Vector4, angle: float) -> Vector3:
	var axis := Vector2(sin(angle), cos(angle))
	var weight := smoothstep(-4.41, -3.08, s.x) * (1.0 - smoothstep(1.02, 2.65, s.x))
	var flat := Vector2(signf(axis.x) * pow(absf(axis.x), 0.75),
			signf(axis.y) * pow(absf(axis.y), 0.79))
	axis = axis.lerp(flat, weight)
	return Vector3(axis.x * s.z, s.y + axis.y * s.w, s.x)

# Вся неподвижная часть попадает в общую сетку корпуса.
func details(builder: SurfaceTool) -> void:
	_builder = builder
	_lip(RING, Vector3.RIGHT, [
		Vector2(-0.12, 0.987), Vector2(-0.086, 1.037), Vector2(0.086, 1.037),
		Vector2(0.12, 0.987), Vector2(0.12, 0.81), Vector2(0.077, 0.767),
		Vector2(-0.077, 0.767), Vector2(-0.12, 0.81), Vector2(-0.12, 0.987),
	], 13, 36)
	_lip(HUB, Vector3.UP, [
		Vector2(-0.83, 0.522), Vector2(-0.695, 0.471), Vector2(-0.604, 0.343),
		Vector2(-0.554, 0.169), Vector2(-0.177, 0.096), Vector2(-0.121, 0.275),
		Vector2(0.046, 0.278), Vector2(0.116, 0.174), Vector2(0.137, 0.01),
	], 14, 20)
	for side in [-1.0, 1.0]:
		var s: float = side
		_rail([
			Vector3(1.116 * s, -1.42, -3.49), Vector3(1.116 * s, -1.606, -3.23),
			Vector3(1.116 * s, -1.659, -2.94), Vector3(1.116 * s, -1.659, 1.12),
			Vector3(1.116 * s, -1.612, 1.59), Vector3(1.116 * s, -1.534, 1.77),
		], 0.068)
		for z in [-2.138, 0.578]:
			var offset := signf(z) * 0.319
			_rail([
				Vector3(0.48 * s, -0.573, z), Vector3(0.852 * s, -1.005, z + offset * 0.57),
				Vector3(1.116 * s, -1.65, z + offset),
			], 0.074)

func _lip(origin: Vector3, axis: Vector3, profile: Array, layer: int, count: int) -> void:
	var u := Vector3.FORWARD if axis == Vector3.RIGHT else Vector3.RIGHT
	var v := axis.cross(u)
	_builder.set_smooth_group(layer)
	for i in profile.size() - 1:
		for j in count:
			for corner in FACE:
				var s: Vector2 = profile[i + (corner >> 1)]
				var angle := TAU * float((j + (corner & 1)) % count) / count
				var point := origin + axis * s.x + (u * sin(angle) + v * cos(angle)) * s.y
				if layer == 13:
					# Снаружи обтекатель вытянут до балки. Внутренний круг не меняется.
					var outside := smoothstep(0.81, 1.01, s.y)
					var front := pow(maxf(0.0, sin(angle)), 3.0)
					var top := pow(maxf(0.0, cos(angle)), 4.0)
					point.z += outside * (0.395 * top - 0.848 * front)
					point.y += outside * (0.409 * top - 0.465 * front)
				_vertex(point, Vector2(point.y - origin.y, point.z - origin.z), layer)

func _rail(path: Array, radius: float) -> void:
	const COUNT := 8
	_builder.set_smooth_group(15)
	for i in path.size() - 1:
		for k in COUNT:
			for corner in FACE:
				var j: int = i + (corner >> 1)
				var axis: Vector3 = (path[mini(path.size() - 1, j + 1)] - path[maxi(0, j - 1)]).normalized()
				var u := Vector3.RIGHT.cross(axis).normalized()
				var v := axis.cross(u)
				var angle := TAU * float((k + (corner & 1)) % COUNT) / COUNT
				var point: Vector3 = path[j] + (u * sin(angle) + v * cos(angle)) * radius
				_vertex(point, Vector2.ZERO, 15)
	_builder.set_smooth_group(-1)
	for end in [false, true]:
		var axis: Vector3 = (path[-1] - path[-2] if end else path[1] - path[0]).normalized()
		var u := Vector3.RIGHT.cross(axis).normalized()
		var v := axis.cross(u)
		for k in COUNT:
			for j in ([0, 1, -1] if end else [1, 0, -1]):
				var angle: float = TAU * (k + j) / COUNT
				var d := Vector3.ZERO if j < 0 else (u * sin(angle) + v * cos(angle)) * radius
				_vertex(path[-1 if end else 0] + d, Vector2.ZERO, 15)

func _vertex(point: Vector3, uv: Vector2, layer: int) -> void:
	_builder.set_uv(uv)
	_builder.set_uv2(Vector2(layer, 0))
	_builder.add_vertex(point)

# Оба винта используют одну общую прозрачную сетку, отдельную от корпуса.
static func discs() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for small in [false, true]:
		var count := 20 if small else 40
		var center := RING if small else HUB
		var radius := 0.751 if small else 5.94
		for i in count:
			for idx in [i, i + 1, -1]:
				var xy := Vector2.ZERO if idx < 0 else Vector2.from_angle(TAU * idx / count)
				var direction := Vector3(0, xy.y, xy.x) if small else Vector3(xy.x, xy.y * 0.028 + xy.length() * 0.043, xy.y)
				st.set_uv(xy)
				st.set_uv2(Vector2(1 if small else 0, 0))
				st.add_vertex(center + radius * direction)
	return st.commit()
