extends RefCounted

# Раскладка подписей в пикселях карты. Рассчитывается при смене точки, языка или размера.
const Places = preload("res://balkans/places.gd")
const INK := Color("122f3b")
const PAPER := Color("fff6e5ea")
# Сначала обычные места справа, слева, сверху и снизу. Дополнительные
# положения около края карты нужны лишь для исходных и выбранной точек.
const ANCHORS := [
	Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN,
	Vector2(1, -1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1),
	Vector2(-1, -0.5), Vector2(-0.5, -1), Vector2(-0.33, -1), Vector2(-0.5, -1.5),
	Vector2(-1, 0.5), Vector2(-0.5, 1), Vector2(-0.33, 1), Vector2(-0.5, 1.5),
	Vector2(1, -0.5), Vector2(0.5, -1), Vector2(0.33, -1), Vector2(0.5, -1.5),
	Vector2(1, 0.5), Vector2(0.5, 1), Vector2(0.33, 1), Vector2(0.5, 1.5),
]
var items: Array[Dictionary] = []
var frame := Rect2()
var arrow := Rect2()
var language := ""
var font: Font
var _focus := -1
var _used: Array[Rect2] = []
var _points := PackedVector2Array()

# Город можно выбрать и в паре километров от прежней точки.
# На карте это меньше пикселя, но рядом со стрелкой нужна новая подпись.
func select_near(point: Vector2) -> void:
	var selected := Places.nearest(point, 0.15)
	if selected != _focus:
		_focus = selected
		frame = Rect2()

func begin(rect: Rect2, face: Font, marker: Node2D) -> void:
	items.clear()
	_used.clear()
	_points.clear()
	frame = rect
	font = face
	language = TranslationServer.get_locale()
	# Стрелка поворачивается без новой раскладки и может сместиться на три пикселя.
	var radius := marker.scale.x * 20.0 + 3.5
	arrow = Rect2(marker.position, Vector2.ZERO).grow(radius)

func _size(line: String, pt: int) -> Vector2:
	return font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, pt)

func feature(line: String, center: Vector2, pt: int, face: Color, edge: Color, angle := 0.0) -> void:
	var extent := _size(line, pt)
	# Длинные наклонные названия занимают узкую полосу. Не перекрываем
	# прямоугольником весь угол моря со стоящими на берегу городами.
	var segments := 1 if angle == 0.0 else 4
	extent.x /= segments
	var axis := Vector2.from_angle(deg_to_rad(angle))
	var box := extent * absf(axis.x) + Vector2(extent.y, extent.x) * absf(axis.y)
	var areas: Array[Rect2] = []
	for i in segments:
		var offset := axis * ((i - (segments - 1) * 0.5) * extent.x)
		var area := Rect2(center.round() + offset - box * 0.5, box).grow(2.0)
		if arrow.intersects(area):
			return
		areas.append(area)
	_used.append_array(areas)
	items.append({"text": line, "center": center, "pt": pt, "face": face, "edge": edge,
		"angle": angle, "areas": areas, "dot": Rect2(), "radius": 0.0, "index": -1, "hidden": false})

func _clear(area: Rect2) -> bool:
	if not frame.grow(-3.0).encloses(area) or area.intersects(arrow):
		return false
	for other in _used:
		if area.intersects(other):
			return false
	return true

func _near(point: Vector2, minimum: float) -> bool:
	for other in _points:
		if point.distance_squared_to(other) < minimum * minimum:
			return true
	return false

func cities(chart: Control, pt: int) -> void:
	# Сначала исходные ориентиры и выбранный город. Остальные размещаем по рангу.
	var keep := _used.size()
	for i in Places.PRIMARY:
		_used.append(Rect2(chart.point_for(Places.point(i)), Vector2.ZERO).grow(pt * 0.18 + 2.0))
	for i in Places.PRIMARY:
		_used.remove_at(keep)
		_city(i, chart.point_for(Places.point(i)), pt, true)
	if _focus >= Places.PRIMARY:
		_city(_focus, chart.point_for(Places.point(_focus)), pt, true)
	var limit := clampi(int(frame.get_area() / 15700.0), 20, 32)
	for i in range(Places.PRIMARY, Places.COUNT):
		if _points.size() >= limit:
			break
		if i != _focus:
			_city(i, chart.point_for(Places.point(i)), pt, false)

func _city(index: int, p: Vector2, pt: int, main: bool) -> void:
	var radius := pt * (0.18 if main else 0.125)
	var dot := Rect2(p, Vector2.ZERO).grow(radius + 1.5)
	if not main:
		var distance := pt * (4.8 if Places.rank(index) <= 4 else 5.2)
		if _near(p, distance) or not _clear(dot.grow(4.0)):
			return
	var px := pt if main else pt - 1
	var text := Places.label(index, language)
	var extent := _size(text, px)
	# Сплит и Афины удобнее подписывать слева, как и на исходной карте.
	var sign := -1 if index in [6, 10] else 1
	var gap := Vector2.ONE * (radius + 4.5)
	if dot.intersects(arrow):
		# Под стрелкой скрываем только точку. Название остаётся рядом с городом.
		dot = Rect2()
		radius = 0.0
		var delta := p - arrow.get_center()
		gap = gap.max(arrow.size * 0.5 - delta.abs() + Vector2(4, 4))
		if absf(delta.x) > 2.0:
			sign = -1 if delta.x < 0 else 1
	var x := sign * (extent.x * 0.5 + gap.x)
	var y := extent.y * 0.5 + gap.y
	for i in range(ANCHORS.size() if main else 8):
		var delta: Vector2 = ANCHORS[i] * Vector2(x, y)
		if index == 6 and i == 0:
			delta.y = -pt * 0.92
		var center := (p + delta).round()
		var area := Rect2(center - extent * 0.5, extent).grow(2.0)
		if not _clear(area.grow(1.0 if main else 4.0)):
			continue
		var areas: Array[Rect2] = [area]
		if dot.has_area():
			areas.append(dot)
		items.append({"text": text, "center": center, "pt": px, "face": INK,
			"edge": PAPER if main else Color("fff6e5"), "angle": 0.0, "areas": areas,
			"dot": dot, "radius": radius, "index": index, "selected": index == _focus, "hidden": false})
		_points.append(p)
		_used.append_array(areas)
		return

# При движении булавки сохраняем места подписей. Меняется только видимость перекрытых.
func cover(obstacles: Array[Rect2]) -> bool:
	var changed := false
	for item in items:
		var blocked := false
		for box in obstacles:
			for area: Rect2 in item.areas:
				if area.intersects(box):
					blocked = true
					break
			if blocked:
				break
		if item.hidden != blocked:
			item.hidden = blocked
			changed = true
	return changed
