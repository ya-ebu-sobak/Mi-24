extends RefCounted

# Панели cockpit_58. Координаты рисунка в пикселях su_25sm3_interior_c (512×512).
# Столбцы преобразований взяты из вершин OBJ и их UV. Первые два дают шаг
# по рисунку, третий — подъём на миллиметр к зрителю. Начало тоже в миллиметрах.
const CENTER := Transform3D(
	Vector3(-2.98982, -0.00235, -0.00017), Vector3(0.00127, -3.00694, -0.15792),
	Vector3(0.00002, 0.05245, -0.99862), Vector3(977.00679, 633.55006, 4013.22842))
const LEFT := Transform3D(
	Vector3(-2.89390, -0.04471, 0.82718), Vector3(0.00163, -3.00621, -0.15975),
	Vector3(-0.27520, 0.05087, -0.96004), Vector3(622.95633, 666.91240, 3881.76574))
const RIGHT := Transform3D(
	Vector3(-2.89734, 0.03590, -0.82817), Vector3(0.00068, -3.00581, -0.15717),
	Vector3(0.27506, 0.05027, -0.96011), Vector3(46.23719, 344.87588, 4063.33873))
const TOP_LEFT := Transform3D(
	Vector3(-2.98992, -0.00315, 0.31478), Vector3(-0.01051, -3.01241, -0.15678),
	Vector3(-0.10462, 0.05205, -0.99315), Vector3(1082.19598, 1141.39843, 3898.52360))
const TOP_RIGHT := Transform3D(
	Vector3(-2.99183, 0.00353, -0.31358), Vector3(0.01073, -2.99941, -0.15664),
	Vector3(0.10416, 0.05224, -0.99319), Vector3(392.78680, 547.14492, 4022.47620))
const FRONT := Transform3D(
	Vector3(-2.77709, -0.00149, 0), Vector3(0.00379, -2.73353, 0),
	Vector3(0, 0, -1), Vector3(100.48911, 744.98838, 3753.65))

# Сечения от наружной стороны к внутренней. X — отступ на рисунке, Y — высота.
const SEAM := [Vector2(0, -0.3), Vector2(0.12, 0.55), Vector2(0.37, 1.35),
		Vector2(0.68, 1.5), Vector2(0.94, 1.1), Vector2(1.08, -0.3)]
const ENAMEL := [Color("141e1b"), Color("1a2322"), Color("344443"), Color("64766f"),
		Color("556561"), Color("222e2c")]
const LIP := [Vector2(0, -0.3), Vector2(0.20, 0.8), Vector2(0.44, 1.5), Vector2(0.58, 4.7),
		Vector2(0.92, 6.3), Vector2(1.42, 6.3), Vector2(1.83, 5.5), Vector2(2.08, -0.3)]
const RUBBER := [Color("0d1717"), Color("121a1d"), Color("293031"), Color("1e2728"),
		Color("646965"), Color("353f3d"), Color("4c5550"), Color("0d1516")]
const DOT := [Vector2(0, -0.3), Vector2(0.11, 0.9), Vector2(0.32, 1.4), Vector2(0.47, 3.3),
		Vector2(0.67, 3.8)]
const STUD := [Color("101518"), Color("293233"), Color("1e2423"), Color("656e67"), Color("8d958d")]

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()

static func build(aircraft: Node3D, stage: int = 3) -> void:
	if stage < 1:
		return
	var art := new()
	art._edges()
	if stage >= 2:
		art._rims()
	if stage >= 3:
		art._dots()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.50
	mat.metallic = 0.19
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = art._vertices
	arrays[Mesh.ARRAY_NORMAL] = art._normals
	arrays[Mesh.ARRAY_COLOR] = art._colors
	arrays[Mesh.ARRAY_INDEX] = art._indices
	var batch := ArrayMesh.new()
	batch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	batch.surface_set_material(0, mat)
	var relief := MeshInstance3D.new()
	relief.name = "Relief"
	relief.mesh = batch
	relief.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aircraft.add_child(relief)

func _edges() -> void:
	# Выемки и скосы по контуру исходных граней. Кромка лежит внутри каждой грани.
	_band(TOP_LEFT, [Vector2(237.5, 324.4), Vector2(277, 298), Vector2(281.5, 296.2),
		Vector2(284, 295.9), Vector2(316.2, 295.9), Vector2(316.2, 332), Vector2(237.5, 332)])
	_band(TOP_RIGHT, [Vector2(174.5, 99.5), Vector2(206.7, 99.5), Vector2(211.5, 100.6),
		Vector2(213.8, 101.7), Vector2(256.1, 130.1), Vector2(256.1, 135.8), Vector2(174.5, 135.8)])
	_band(CENTER, [Vector2(387.2, 165.5), Vector2(387.2, 257.5), Vector2(378, 257.8), Vector2(374.3, 258.5),
		Vector2(370.5, 260.2), Vector2(366.4, 263.3), Vector2(286.9, 263.3), Vector2(281, 260.2),
		Vector2(274.7, 257.6), Vector2(274.7, 165.5)], SEAM, ENAMEL, true)
	_band(LEFT, [Vector2(98.7, 241.2), Vector2(98.7, 175), Vector2(160.68, 174.5), Vector2(160.68, 266.5),
		Vector2(134, 267.4), Vector2(129.5, 267.9), Vector2(125.3, 269.1), Vector2(117.6, 273.2),
		Vector2(98, 274.8), Vector2(61.5, 274.8), Vector2(60.1, 273.5), Vector2(60.1, 259.3),
		Vector2(61.1, 248.1), Vector2(62.3, 242.8), Vector2(66, 232.1), Vector2(77.1, 232.1),
		Vector2(77.1, 241.2)], SEAM, ENAMEL, true)
	_band(RIGHT, [Vector2(79.3, 70.8), Vector2(144.9, 70.8), Vector2(144.9, 170.8),
		Vector2(112.6, 169.4), Vector2(105.6, 165.6), Vector2(101.5, 164.1), Vector2(97.4, 163.5),
		Vector2(79.3, 162.8)])

const RINGS := [
	[TOP_LEFT, Vector3(295.6, 312, 13.9)],
	[TOP_RIGHT, Vector3(208.5, 118.5, 13.9)],
	[LEFT, Vector3(83.2, 251.15, 9.95)],
	[CENTER, Vector3(295, 191.5, 13.6)],
	[CENTER, Vector3(294.7, 220.1, 13.5)],
	[CENTER, Vector3(292.1, 246, 10.6)],
	[CENTER, Vector3(331.5, 197.3, 17.8)],
	[CENTER, Vector3(365.9, 196.3, 13.9)],
	[CENTER, Vector3(367.7, 230.6, 15.2)],
	[RIGHT, Vector3(119.5, 121.6, 13.6)],
	[RIGHT, Vector3(95.7, 149, 10.5)],
	[RIGHT, Vector3(119, 149, 10.5)],
]

func _rims() -> void:
	for ring in RINGS:
		var c: Vector3 = ring[1]
		_band(ring[0], _circle(Vector2(c.x, c.y), c.z, 40), LIP, RUBBER)
	# Середины остаются открытыми. Вся графика по-прежнему на исходной поверхности.
	_band(LEFT, _box(104.7, 180.2, 49.9, 71.2, 2.6), LIP, RUBBER)
	_band(CENTER, _box(311, 216.4, 40.5, 40.2, 6), LIP, RUBBER)
	_band(RIGHT, _box(84.6, 78.2, 19.2, 49.7, 9.2, 10), LIP, RUBBER)
	_band(RIGHT, _box(108.1, 74.8, 23.5, 11.4, 1.9))
	_band(RIGHT, _box(107.9, 87.5, 24.2, 19.1, 1.9))
	# Узкие окантовки повторяют прямоугольные полосы на исходной текстуре.
	_band(LEFT, _box(65.0, 262.95, 25.7, 5.8, 1.45, 2))
	_band(CENTER, _box(352.0, 247.95, 30.95, 6.68, 1.45, 2))
	_band(RIGHT, _box(83.8, 129.75, 20.35, 5.65, 1.45, 2))
	_band(TOP_LEFT, _box(273.15, 302.65, 6.0, 11.8, 1.45, 2))
	_band(TOP_LEFT, _box(270.0, 316.9, 10.15, 5.35, 1.45, 2))
	_band(TOP_RIGHT, _box(181.75, 101.75, 9.55, 10.75, 1.45, 2))
	_band(TOP_LEFT, [Vector2(247.9, 319.45), Vector2(256.3, 313.85),
		Vector2(259.15, 318.15), Vector2(250.75, 323.75)])
	_band(TOP_RIGHT, [Vector2(232.8, 116.9), Vector2(242.2, 123.2),
		Vector2(239.0, 127.9), Vector2(229.6, 121.6)])
	# Тонкая фаска по восьми углам уже существующего проёма. Планки под крепежом открыты.
	_band(FRONT, [Vector2(10.69, 174.48), Vector2(61.75, 174.45), Vector2(64.68, 177.28),
		Vector2(64.74, 221.52), Vector2(61.82, 224.35), Vector2(10.76, 224.37),
		Vector2(7.92, 221.54), Vector2(7.86, 177.31)],
		[Vector2(0, -0.16), Vector2(0.06, 0.5), Vector2(0.18, 0.85), Vector2(0.36, 0.85),
			Vector2(0.5, 0.55), Vector2(0.56, -0.16)],
		[Color("121616"), Color("242a2b"), Color("474f4d"), Color("363d3d"),
			Color("282e30"), Color("121516")])

func _dots() -> void:
	# Передняя рамка уже объёмная. Повторяем только светлые метки на её боковых планках.
	for x in [6.15, 66.5]:
		for i in 5:
			_dot(FRONT, Vector2(x, 181.2 + 9.0 * i), 1.58, Color("818982"))
	for i in 8:
		_dot(LEFT, Vector2(101.8, 185.7 + 8.54 * i), 1.56, Color("606960"))
		_dot(LEFT, Vector2(158, 185.6 + 8.47 * i), 1.46, Color("606960"))
	for i in 5:
		_dot(LEFT, Vector2(113.7 + 8.24 * i, 177.4), 1.25, Color("48514e"))
	for x in [107.5, 152.8]:
		_dot(LEFT, Vector2(x, 256.6), 2.15, Color("71716b"))

func _dot(plane: Transform3D, at: Vector2, radius: float, color: Color) -> void:
	_band(plane, _circle(at, radius, 12), DOT, STUD, false, color)

func _circle(at: Vector2, radius: float, count: int) -> Array:
	var points := []
	for k in count:
		points.append(at + Vector2.from_angle(TAU * k / count) * radius)
	return points

func _box(x: float, y: float, w: float, h: float, r: float, steps := 4) -> Array:
	var points := []
	for i in 4:
		var pivot := Vector2(x + (w - r if i < 2 else r), y + (h - r if i in [1, 2] else r))
		for j in range(steps + 1):
			points.append(pivot + Vector2.from_angle(PI * 0.5 * (i - 1 + float(j) / steps)) * r)
	return points

# Контур по часовой стрелке в UV. На углах соседние полосы сходятся без щелей.
func _band(plane: Transform3D, points: Array, profile := SEAM, colors := ENAMEL,
		opened := false, cap := Color.TRANSPARENT) -> void:
	var count := points.size()
	var inward := PackedVector2Array()
	var across := PackedVector3Array()
	var stride := plane.basis.x.length()
	for i in count:
		var a: Vector2 = (points[i] - points[i - 1]).normalized()
		var b: Vector2 = (points[(i + 1) % count] - points[i]).normalized()
		if opened and i == 0:
			a = b
		if opened and i == count - 1:
			b = a
		var side := Vector2(-a.y - b.y, a.x + b.x) / (1.0 + a.dot(b))
		inward.append(side)
		across.append((plane.basis.x * side.x + plane.basis.y * side.y).normalized())
	# Общие вершины на скруглениях. Нормаль задают наклон профиля и направление кромки.
	for j in profile.size():
		var step: Vector2 = profile[j]
		var slope: Vector2 = profile[mini(j + 1, profile.size() - 1)] - profile[maxi(j - 1, 0)]
		var start := _vertices.size()
		var rise := plane.basis.z * (slope.x * stride)
		for i in count:
			var uv: Vector2 = points[i] + inward[i] * step.x
			var normal := rise - across[i] * slope.y
			_vertices.append((plane * Vector3(uv.x, uv.y, step.y)) * 0.001)
			_normals.append(normal.normalized())
			_colors.append(colors[j])
			if j == 0 or (opened and i == 0):
				continue
			var here := start + i
			var prev := start + (i + count - 1) % count
			_indices.append(prev - count)
			_indices.append(here - count)
			_indices.append(here)
			_indices.append(prev - count)
			_indices.append(here)
			_indices.append(prev)
	if cap.a > 0:
		var start := _vertices.size()
		for i in count:
			_vertices.append(_vertices[start - count + i])
			_normals.append(plane.basis.z)
			_colors.append(cap)
		for i in range(2, count):
			_indices.append(start)
			_indices.append(start + i - 1)
			_indices.append(start + i)
