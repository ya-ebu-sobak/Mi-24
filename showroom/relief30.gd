extends RefCounted

## Неподвижный рельеф по рисунку исходной текстуры. Центральные части всех
## ободков открыты, сквозь них виден оригинал. По одному мешу на место.
const BLACK := Color("151a1e")
const GRAPHITE := Color("282e33")
const EDGE := Color("3b444c")
const RIM := Color("525c64")
const BLUE := Color("49616d")
const LIGHT := Color("66828e")


## X и Y центра и наружный радиус в пикселях развёртки.
const FRONT_RINGS := [
	Vector3(48, 21.9, 6.9), Vector3(69.8, 43.2, 11.3), Vector3(97.1, 44.5, 12.9),
	Vector3(69.3, 67.2, 10.8), Vector3(71.6, 89.6, 8.4), Vector3(15.3, 78.5, 9.6),
	Vector3(32.1, 78.7, 6.2), Vector3(47.7, 79.1, 9), Vector3(119.6, 75, 6.8),
	Vector3(134.9, 75.5, 6.8), Vector3(153, 76, 10.2)
]
const REAR_RINGS := [
	Vector3(52.5, 57.5, 16.6), Vector3(20.8, 69.3, 7.5), Vector3(25.5, 87, 7.4),
	Vector3(53.2, 85.1, 9.6), Vector3(25.5, 106.6, 9.5), Vector3(53.5, 106.3, 9.4),
	Vector3(75.7, 108.4, 7.6), Vector3(109.6, 108.3, 7.6), Vector3(155.7, 75.6, 12.6),
	Vector3(150.1, 104.6, 7.7), Vector3(168.1, 104.7, 7.7)
]


const LEFT_GLASS := Rect2(19.7, 35.5, 33.6, 23.8)
const RIGHT_GLASS := Rect2(8.3, 14.2, 23.6, 23.8)
const UPPER_GLASS := Rect2(72.3, 11.6, 37.7, 36.3)
const LOWER_GLASS := Rect2(72.3, 56.3, 37.7, 37.3)

var _plane: Transform3D
var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()


## Переход от развёртки в пикселях к местным координатам Aircraft.
## Ось X идёт вправо по детали, Y вниз, Z к зрителю.
static func _plane_from(origin: Vector3, x: Vector3, y: Vector3) -> Transform3D:
	return Transform3D(Basis(x, y, y.cross(x).normalized() * 0.00485), origin)


static func front_plane() -> Transform3D:
	return _plane_from(Vector3(-0.412135, 3.217016, -5.825338),
			Vector3(0.004847, -0.00003066, 0.000005326),
			Vector3(-0.0000314, -0.00477516, 0.00083708))


static func right_plane() -> Transform3D:
	return _plane_from(Vector3(0.1139712, 3.19495, -5.761237),
			Vector3(0.00492911, 0.00001806, 0.00004453),
			Vector3(0.00005947, -0.00479033, 0.00102356))


static func rear_plane() -> Transform3D:
	return _plane_from(Vector3(-0.447597, 3.75001, -4.053619),
			Vector3(0.004849285, 0, 0), Vector3(0.000000404, -0.004848325, 0))


static func build(aircraft: Node3D, stage: int = 3) -> void:
	if stage < 1:
		return
	var holder := Node3D.new()
	holder.name = "Relief"
	aircraft.add_child(holder)
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.metallic = 0.12
	finish.metallic_specular = 0.32
	finish.roughness = 0.58
	var front := new()
	front._front(stage)
	front._attach(holder, "Front", finish)
	var rear := new()
	rear._rear(stage)
	rear._attach(holder, "Rear", finish)


func _attach(parent: Node3D, title: String, finish: Material) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, finish)
	var item := MeshInstance3D.new()
	item.name = title
	item.mesh = mesh
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)


func _front(stage: int) -> void:
	# 4096 × 4096, x = 2290 − v, y = u − 238. Края слегка загнуты в глубину.
	_plane = front_plane()
	_edge([
		Vector3(145.9, 14.5, 0), Vector3(157.5, 23.2, 0.09), Vector3(159.4, 27.1, 0.02),
		Vector3(158.5, 57.8, 0), Vector3(165.6, 59.5, 0), Vector3(166.4, 102.6, -0.64),
		Vector3(146.3, 120.9, -1.74), Vector3(135.8, 95.3, -0.05), Vector3(131.1, 91.7, -0.06),
		Vector3(114.4, 91.6, 0), Vector3(108, 96.1, 0), Vector3(104.9, 112.1, 0),
		Vector3(65.8, 112.4, 0), Vector3(62.2, 96.5, 0), Vector3(56.4, 92.3, 0),
		Vector3(39.3, 92.3, -0.06), Vector3(35, 95.7, -0.07), Vector3(24.8, 123.2, -2.01),
		Vector3(4.8, 104.8, -1.38), Vector3(4.7, 54.4, 0), Vector3(11.5, 51.2, 0.54),
		Vector3(11.4, 36.6, -0.32), Vector3(13.4, 32.8, 0), Vector3(42.5, 9.7, 0.6),
		Vector3(47.1, 7.9, 0.88), Vector3(56, 7.8, 0.89)
	], false)
	# Нижние швы с карты нормалей. Слева обрываем контур перед изгибом модели.
	_edge([Vector3(7.45, 100.7, -2.48), Vector3(7.45, 99.88, -1.15),
		Vector3(7.45, 91.3, -0.87), Vector3(30.64, 91.3, -0.07),
		Vector3(30.64, 103.77, -0.68), Vector3(22.3, 115.2, -1.60),
		Vector3(20.12, 113.71, -1.58), Vector3(19.4, 113.22, -2.90)], false)
	_edge([Vector3(142.25, 94.88, -0.14), Vector3(159.94, 94.88, -0.43),
		Vector3(159.94, 104.23, -0.73), Vector3(142.25, 104.23, -0.66)])
	if stage >= 2:
		_border(_rect(15.2, 32, 57, 65, 2.3, 0.2))
		_recess(LEFT_GLASS, 1.9, 0.2)
		_border(_rect(82, 61, 111, 88.5, 4.5))
		_border(_circle(96.6, 74.7, 10.4))
		_rings(FRONT_RINGS)
	if stage >= 3:
		_badge(_rect(30, 21, 37.4, 28.4, 1.3, 0.73), Color("896b1e"), Color("ad934c"))
		_badge(_circle(24, 100.5, 3.1, -0.63), Color("851f24"), Color("a44544"))
		_badge(_circle(101, 104.2, 3.65), Color("851f24"), Color("a44544"))
		for x in [78, 90]:
			_edge(_circle(x, 104, 3.1))
		# Небольшие квадраты видны на исходной карте нормалей.
		for x in [17.9, 54.7]:
			for y in [36.3, 40.5, 44.9, 49.3, 53.6, 57.8, 62.2]:
				_tab(x, y, 0.96, 0.2)
		for x in [25.5, 29.8, 34.4, 38.5, 43.1, 47.5]:
			_tab(x, 34.1, 0.78, 0.2)
		for x in [24.5, 28.8, 44.5, 48.9]:
			_tab(x, 62.5, 0.98, 0.2)

	# Отдельная наклонная плоскость справа, x = 3404 − v, y = u − 2408.
	_plane = right_plane()
	_border([Vector3(3.53, 9.34, 0), Vector3(23.25, 9.33, 0), Vector3(36.11, 14.8, 0),
			Vector3(36.11, 42.6, 0), Vector3(3.53, 42.57, 0)])
	if stage >= 2:
		_recess(RIGHT_GLASS, 1.9)
	if stage >= 3:
		for x in [5.8, 33.8]:
			for y in [17.6, 22, 26.4, 30.6, 34.8, 40.3]:
				_tab(x, y, 0.94)
		for x in [11, 15.4, 19.7, 24.1, 28.5]:
			_tab(x, 40.3, 0.94)
		for x in [5.9, 11, 15.4, 19.7]:
			_tab(x, 11.4, 0.94)
		_front_seam()


func _rear(stage: int) -> void:
	# x = 3404 − v, y = u − 2270.
	_plane = rear_plane()
	_edge([
		Vector3(62.52, 6.14, 0), Vector3(122.12, 6.15, 0), Vector3(134.87, 39.36, 0),
		Vector3(170.13, 55.81, 0), Vector3(181.01, 81.12, 0), Vector3(181.01, 118.39, 0),
		Vector3(131.73, 118.42, 0), Vector3(118.86, 171.4, 0), Vector3(65.74, 171.42, 0),
		Vector3(52.92, 118.41, 0), Vector3(3.52, 118.41, 0), Vector3(3.55, 81.11, 0),
		Vector3(14.52, 55.81, 0), Vector3(49.68, 39.35, 0)
	])
	_edge(_rect(26.4, 51.4, 33.7, 60.7, 1.9))
	_edge(_rect(74, 132, 118, 151.1, 1.6))
	_edge(_rect(67, 122, 118, 128.1, 1.5))
	_edge(_rect(63.7, 138, 72.3, 156.2, 1.6))
	_edge(_rect(123.7, 76.4, 133.2, 112.2, 4.0))
	_edge(_rect(137.1, 91.2, 178.1, 95.8, 1.5))
	_edge(_rect(136.4, 46.6, 145.4, 64, 1.8))
	_edge(_rect(148.2, 49.8, 154.2, 62.2, 1.8))
	if stage >= 2:
		# У левого края прорезь под большой круг исходного рисунка.
		var frame := _rect(65.8, 8.3, 117.9, 101, 3)
		var open := PackedVector3Array([Vector3(65.8, 48, 0)])
		open.append_array(frame.slice(-4))
		open.append_array(frame.slice(0, -4))
		open.append(Vector3(65.8, 67, 0))
		_border(open, false)
		_recess(UPPER_GLASS, 2.3)
		_recess(LOWER_GLASS, 2.3)
		_border(_rect(118.2, 23.9, 126.8, 30, 1.4))
		_border(_rect(118.2, 30.1, 130.8, 38.8, 1.5))
		var arch := _rect(118.2, 41, 134.8, 74, 7)
		var bottom := PackedVector3Array([Vector3(134.8, 74, 0), Vector3(118.2, 74, 0)])
		_border(arch.slice(0, 4) + bottom + arch.slice(-4))
		_rings(REAR_RINGS)
	if stage >= 3:
		for x in [69.3, 114.7]:
			for y in [11.9, 17.6, 23.5, 29.6, 35.7, 41.8, 73.5, 79.7, 85.9, 92]:
				_tab(x, y, 1.43)
		_tab(114.7, 67.5, 1.43)
		for x in [73.5, 80.7, 88, 95.2, 102.5, 109.8]:
			_tab(x, 51.6, 1.6)
			_tab(x, 97.3, 1.45)
		_rear_seam()


# Центры взяты с двух рядов одинаковых круглых отметок на картах цвета и нормалей.
# На дуге у каждой точки своя нормаль, по соседним граням исходной развёртки.
func _stud(center: Vector3, normal: Vector3, paint: Color) -> void:
	var axis := Vector3.BACK.cross(normal).normalized()
	_plane = _plane_from(center, axis * 0.00485, axis.cross(normal).normalized() * 0.00485)
	var path := PackedVector3Array()
	for i in 10:
		var v := Vector2.from_angle(TAU * i / 10.0) * 1.42
		path.append(Vector3(v.x, v.y, 0))
	_sweep(path, [Vector2(0, -0.18), Vector2(0.35, 0.11)], [EDGE, paint], true, true)


func _front_seam() -> void:
	# Ряд по u = 2674,5 от v = 822 до v = 1108.
	_stud(Vector3(-0.42139, 3.01164, -5.74899), Vector3(0.9790, 0.2029, 0.0192), BLUE)
	_stud(Vector3(-0.42810, 3.08704, -5.78625), Vector3(0.9911, -0.0758, 0.1098), BLUE)
	_stud(Vector3(-0.41318, 3.16081, -5.82326), Vector3(0.9521, -0.2344, 0.1963), BLUE)
	_stud(Vector3(-0.38218, 3.23075, -5.85840), Vector3(0.8937, -0.3747, 0.2467), BLUE)
	_stud(Vector3(-0.33609, 3.29468, -5.89090), Vector3(0.7485, -0.5768, 0.3273), BLUE)
	_stud(Vector3(-0.27498, 3.34838, -5.91833), Vector3(0.6479, -0.6705, 0.3615), BLUE)
	_stud(Vector3(-0.20347, 3.39044, -5.93984), Vector3(0.4281, -0.8027, 0.4151), BLUE)
	_stud(Vector3(-0.12360, 3.41897, -5.95424), Vector3(0.3104, -0.8470, 0.4315), BLUE)
	_stud(Vector3(-0.03882, 3.43317, -5.96132), Vector3(0.0638, -0.8912, 0.4492), BLUE)
	_stud(Vector3(0.04748, 3.43262, -5.96119), Vector3(-0.0644, -0.8911, 0.4492), BLUE)
	_stud(Vector3(0.13142, 3.41667, -5.95310), Vector3(-0.3111, -0.8468, 0.4314), BLUE)
	_stud(Vector3(0.21161, 3.38711, -5.93794), Vector3(-0.4619, -0.7870, 0.4089), BLUE)
	_stud(Vector3(0.28184, 3.34324, -5.91575), Vector3(-0.6474, -0.6703, 0.3627), BLUE)
	_stud(Vector3(0.34214, 3.28811, -5.88766), Vector3(-0.8054, -0.5112, 0.2999), BLUE)
	_stud(Vector3(0.38633, 3.22334, -5.85478), Vector3(-0.8927, -0.3755, 0.2494), BLUE)
	_stud(Vector3(0.41564, 3.15260, -5.81912), Vector3(-0.9739, -0.1587, 0.1623), BLUE)
	_stud(Vector3(0.42926, 3.07856, -5.78201), Vector3(-0.9941, -0.0443, 0.0995), BLUE)
	_stud(Vector3(0.42120, 3.01053, -5.74845), Vector3(-0.9794, 0.2013, 0.0181), BLUE)


func _rear_seam() -> void:
	# Ряд по u = 3213,5 от v = 1070 до v = 1395.
	_stud(Vector3(-0.47707, 3.44283, -4.21052), Vector3(0.9983, 0.0578, -0.0101), LIGHT)
	_stud(Vector3(-0.47534, 3.52214, -4.23525), Vector3(0.9975, -0.0702, -0.0025), LIGHT)
	_stud(Vector3(-0.45918, 3.59965, -4.25922), Vector3(0.9473, -0.3191, 0.0294), LIGHT)
	_stud(Vector3(-0.42924, 3.67358, -4.28217), Vector3(0.8967, -0.4404, 0.0448), LIGHT)
	_stud(Vector3(-0.38734, 3.74144, -4.30321), Vector3(0.8295, -0.5554, 0.0591), LIGHT)
	_stud(Vector3(-0.33354, 3.80159, -4.32182), Vector3(0.6591, -0.7474, 0.0838), LIGHT)
	_stud(Vector3(-0.26926, 3.85161, -4.33729), Vector3(0.5547, -0.8268, 0.0938), LIGHT)
	_stud(Vector3(-0.19803, 3.89049, -4.34936), Vector3(0.4391, -0.8926, 0.1021), LIGHT)
	_stud(Vector3(-0.12001, 3.91756, -4.35770), Vector3(0.2177, -0.9696, 0.1118), LIGHT)
	_stud(Vector3(-0.03891, 3.93017, -4.36163), Vector3(0.0665, -0.9912, 0.1147), LIGHT)
	_stud(Vector3(0.04415, 3.92984, -4.36152), Vector3(-0.0665, -0.9912, 0.1147), LIGHT)
	_stud(Vector3(0.12454, 3.91666, -4.35743), Vector3(-0.2614, -0.9590, 0.1099), LIGHT)
	_stud(Vector3(0.20165, 3.88880, -4.34879), Vector3(-0.4391, -0.8926, 0.1021), LIGHT)
	_stud(Vector3(0.27321, 3.84907, -4.33651), Vector3(-0.5546, -0.8268, 0.0938), LIGHT)
	_stud(Vector3(0.33711, 3.79859, -4.32089), Vector3(-0.6852, -0.7239, 0.0804), LIGHT)
	_stud(Vector3(0.39001, 3.73765, -4.30200), Vector3(-0.8294, -0.5554, 0.0591), LIGHT)
	_stud(Vector3(0.43152, 3.66917, -4.28074), Vector3(-0.8966, -0.4405, 0.0450), LIGHT)
	_stud(Vector3(0.46085, 3.59494, -4.25772), Vector3(-0.9498, -0.3116, 0.0285), LIGHT)
	_stud(Vector3(0.47574, 3.51675, -4.23346), Vector3(-0.9978, -0.0661, -0.0030), LIGHT)
	_stud(Vector3(0.47687, 3.43828, -4.20893), Vector3(-0.9985, 0.0540, -0.0052), LIGHT)


func _rings(centers: PackedVector3Array) -> void:
	for c in centers:
		var w := clampf(c.z * 0.14, 0.98, 1.45)
		_sweep(_circle(c.x, c.y, c.z), [
			Vector2(-0.22, -0.85), Vector2(-0.12, 0.55), Vector2(0, 1.47),
			Vector2(0.28 * w, 1.79), Vector2(0.76 * w, 1.79),
			Vector2(w, 1.52), Vector2(1.13 * w, -0.85)
		], [BLACK, GRAPHITE, EDGE, GRAPHITE, RIM, BLACK])


func _edge(path: PackedVector3Array, closed := true) -> void:
	_sweep(path, [
		Vector2(0.12, -0.58), Vector2(0.18, 0.78), Vector2(0.48, 1.08),
		Vector2(0.97, 1.08), Vector2(1.22, 0.86), Vector2(1.32, -0.58)
	], [GRAPHITE, LIGHT, BLUE, LIGHT, GRAPHITE], closed)


func _border(path: PackedVector3Array, closed := true) -> void:
	_sweep(path, [
		Vector2(0, -0.55), Vector2(0.08, 0.76), Vector2(0.42, 1.11),
		Vector2(0.88, 1.11), Vector2(1.16, 0.8), Vector2(1.27, -0.55)
	], [BLACK, EDGE, GRAPHITE, EDGE, BLACK], closed)


func _recess(box: Rect2, radius: float, z := 0.0) -> void:
	var path := _rect(box.position.x, box.position.y, box.end.x, box.end.y, radius, z)
	_sweep(path, [
		Vector2(-0.08, -0.6), Vector2(0, 1.31), Vector2(0.32, 1.71),
		Vector2(0.99, 1.71), Vector2(1.33, 1.4), Vector2(1.63, -0.6)
	], [BLACK, EDGE, GRAPHITE, RIM, BLACK])


func _tab(x: float, y: float, half: float, z := 0.0) -> void:
	var path := _rect(x - half, y - half, x + half, y + half, half * 0.37, z, 1)
	_sweep(path, [Vector2(0, -0.45), Vector2(0, 0.82), Vector2(0.26, 1.1)],
			[BLACK, EDGE, GRAPHITE], true, true)


func _badge(path: PackedVector3Array, paint: Color, shine: Color) -> void:
	_sweep(path, [
		Vector2(0, -0.52), Vector2(0, 0.71), Vector2(0.4, 1.12),
		Vector2(0.61, 1.16), Vector2(0.87, 1.51)
	], [BLACK, GRAPHITE, shine, paint, paint], true, true)


func _circle(x: float, y: float, radius: float, z := 0.0) -> PackedVector3Array:
	var line := PackedVector3Array()
	var sides := clampi(roundi(radius * 3.25), 22, 48)
	for i in sides:
		var point := Vector2.from_angle(TAU * i / sides) * radius
		line.append(Vector3(x + point.x, y + point.y, z))
	return line


func _rect(x0: float, y0: float, x1: float, y1: float, radius: float,
		z := 0.0, steps := 3) -> PackedVector3Array:
	var line := PackedVector3Array()
	var centers := [Vector2(x1 - radius, y0 + radius), Vector2(x1 - radius, y1 - radius),
			Vector2(x0 + radius, y1 - radius), Vector2(x0 + radius, y0 + radius)]
	for i in 4:
		for j in steps + 1:
			var theta := (i - 1 + float(j) / steps) * PI * 0.5
			var point: Vector2 = centers[i] + Vector2.from_angle(theta) * radius
			line.append(Vector3(point.x, point.y, z))
	return line


## Путь по часовой стрелке. Профиль задаёт отступ внутрь и высоту каждой
## кромки. В углах сдвигаем вершину вдоль биссектрисы до стыка соседних граней.
func _sweep(path: PackedVector3Array, profile: PackedVector2Array, shades: Array,
		closed := true, fill := false) -> void:
	var count := path.size()
	var inward := PackedVector3Array()
	for i in count:
		var prev := path[i] - path[i - 1]
		var next := path[(i + 1) % count] - path[i]
		var a := Vector2(-prev.y, prev.x).normalized()
		var b := Vector2(-next.y, next.x).normalized()
		if not closed and i == 0:
			a = b
		if not closed and i == count - 1:
			b = a
		var shift := (a + b) / maxf(0.35, 1.0 + a.dot(b))
		inward.append(Vector3(shift.x, shift.y, 0))

	var last := PackedVector3Array()
	for j in profile.size():
		var row := PackedVector3Array()
		for i in count:
			row.append(_plane * (path[i] + inward[i] * profile[j].x + Vector3.BACK * profile[j].y))
		if j > 0:
			for i in range(0 if closed else 1, count):
				_face(last[i - 1], last[i], row[i], shades[j - 1], row[i - 1])
		last = row
	if fill:
		for i in range(2, count):
			_face(last[0], last[i - 1], last[i], shades[-1])


func _face(a: Vector3, b: Vector3, c: Vector3, color: Color, d := Vector3.INF) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var start := _points.size()
	_points.append(a)
	_points.append(b)
	_points.append(c)
	_indices.append(start)
	_indices.append(start + 1)
	_indices.append(start + 2)
	if d != Vector3.INF:
		_points.append(d)
		_indices.append(start)
		_indices.append(start + 2)
		_indices.append(start + 3)
	for i in (_points.size() - start):
		_normals.append(normal)
		_colors.append(color)
