extends Control

# Схема работает в координатах общей карты. Точки и линии интерактивны
# только в редакторе. В поездке обновляется один маркер положения.
signal selected(stop: int)
signal road_pressed(edge: int)
const Terrain = preload("res://terrain.gd")
const Relief = preload("res://map_relief.gd")
const Atlas = preload("res://map.gd")
const Trip = preload("res://courier/trip.gd")
const INK := Color("142631")
const PAPER := Color("e5ede4")
const ROUTE := Color("68f1de")
const WARM := Color("ffcb7a")
const BLOCKED := Color("ff907e")

var trip: Trip
var small := false
var marker := Vector2.INF
var _stops := PackedVector2Array()
var _lines: Array[PackedVector2Array] = []
var _node := -1
var _edge := -1
var _relief: Relief
var _has_grid := false

func _ready() -> void:
	_relief = Relief.new(Relief.Style.PREVIEW if small else Relief.Style.ROAD)
	add_child(_relief)
	clip_contents = true
	resized.connect(_project)
	if small:
		mouse_filter = MOUSE_FILTER_IGNORE
	else:
		mouse_exited.connect(func(): _hover(-1, -1))
		accessibility_name = tr("Карта дорог")
	_project()

func _scale() -> float:
	return minf(size.x / 18300.0, size.y / 10100.0)

func at(p: Vector2) -> Vector2:
	return size * 0.5 + Vector2(p.x, -p.y) * _scale()

func _project() -> void:
	_has_grid = _relief.project(Rect2(Vector2.ZERO, size), _scale())
	_stops.clear()
	_lines.clear()
	for point: Vector2 in Terrain.ROAD_NODES:
		_stops.append(at(point))
	for road: PackedVector2Array in Terrain.roads():
		var line := PackedVector2Array()
		for point in road:
			line.append(at(point))
		_lines.append(line)
	queue_redraw()

func _hover(stop: int, edge: int) -> void:
	if stop == _node and edge == _edge:
		return
	_node = stop
	_edge = edge
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if stop >= 0 or edge >= 0 else CURSOR_ARROW
	queue_redraw()

func _pick(p: Vector2) -> void:
	var index := -1
	var best := 14.0
	for i in _stops.size():
		var dist := _stops[i].distance_to(p)
		if dist < best:
			index = i
			best = dist
	if index >= 0:
		_hover(index, -1)
		return
	best = 8.0
	for k in _lines.size():
		var line := _lines[k]
		for j in range(1, line.size()):
			var closest := Geometry2D.get_closest_point_to_segment(p, line[j - 1], line[j])
			var dist := closest.distance_to(p)
			if dist < best:
				best = dist
				index = k
	_hover(-1, index)

func _gui_input(event: InputEvent) -> void:
	if small or not event is InputEventMouse:
		return
	_pick(event.position)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _node >= 0:
			selected.emit(_node)
		elif _edge >= 0:
			road_pressed.emit(_edge)
		accept_event()

func _draw() -> void:
	if not trip or _stops.is_empty():
		return
	if not _has_grid:
		var half := Vector2(Atlas.EXT_X, Atlas.EXT_Y) * _scale()
		draw_rect(Rect2(Vector2.ZERO, size), INK)
		draw_texture_rect(Atlas.terrain_texture(), Rect2(size * 0.5 - half, half * 2), false, Color("a2c9cd"))
		draw_rect(Rect2(Vector2.ZERO, size), Color("1131475c"))
	draw_rect(Rect2(Vector2.ZERO, size), Color("b3d3d43a"), false, 2.0)
	if not small:
		for i in range(-5, 6):
			var p := at(Vector2(i * 2000.0, i * 2000.0))
			draw_line(Vector2(p.x, 0), Vector2(p.x, size.y), Color("e3fff113"))
			draw_line(Vector2(0, p.y), Vector2(size.x, p.y), Color("e3fff113"))
	for k in _lines.size():
		var width := 2.8 if small else 5.0
		if k in trip.route.edges or k in trip.closed:
			width = 4.5 if small else 7.3
		draw_polyline(_lines[k], INK, width, true)
		if not small and trip.steep(k):
			var strip := _lines[k]
			for i in range(1, strip.size()):
				var mid := strip[i - 1].lerp(strip[i], 0.60)
				draw_line(strip[i - 1], mid, Color("aebac1"), 1.8, true)
		else:
			draw_polyline(_lines[k], Color("aec6c2"), 1.0 if small else 1.8, true)
	for k in trip.route.edges:
		draw_polyline(_lines[k], ROUTE, 2.5 if small else 4.5, true)
	if _edge >= 0:
		draw_polyline(_lines[_edge], WARM, 5.0 if _edge in trip.closed else 4.0, true)
	for k in trip.closed:
		var line := _lines[k]
		draw_polyline(line, BLOCKED, 2.0 if small else 3.0, true)
		var mid := line[line.size() / 2]
		var d := Vector2.ONE * (2.0 if small else 4.0)
		draw_circle(mid, d.x + 3.0, INK, true, -1, true)
		for sign_x in [-1, 1]:
			d.x = d.y * sign_x
			draw_line(mid + d, mid - d, BLOCKED, 2.0, true)
	for i in _stops.size():
		var p := _stops[i]
		var chosen := i == trip.start or i == trip.end
		var tint := WARM if i == trip.end else ROUTE if chosen else PAPER
		var radius := (4.5 if chosen else 1.8) if small else (11.0 if chosen else 5.0)
		draw_circle(p, radius + 1.8, INK, true, -1, true)
		draw_circle(p, radius, tint, true, -1, true)
		if i == _node:
			draw_arc(p, radius + 2.6, 0.0, TAU, 32, WARM, 1.3, true)
		if chosen and not small:
			var caption := "A" if i == trip.start else "B"
			draw_string(ThemeDB.fallback_font, p + Vector2(-10, 5), caption, HORIZONTAL_ALIGNMENT_CENTER, 20, 14, INK)
	if marker.is_finite():
		draw_circle(at(marker), 6.0, INK, true, -1, true)
		draw_circle(at(marker), 4.5, Color.WHITE, true, -1, true)
	if _node >= 0:
		_tag(_stops[_node], tr(Trip.STOPS[_node]))
	elif _edge >= 0:
		var road := _lines[_edge]
		var grade := ceili(100.0 * trip.route.road_grade(_edge))
		var label := tr("Участок %d") % (_edge + 1) + "   ·   " + tr("Уклон %d%%") % grade
		_tag(road[road.size() / 2], label)

func _tag(p: Vector2, title: String) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 18.0
	var top := p.y - 45.0 if p.y > 45 else p.y + 15.0
	var origin := Vector2(clampf(p.x - w * 0.5, 4.0, size.x - w - 4.0), top)
	draw_rect(Rect2(origin, Vector2(w, 29)), INK)
	draw_rect(Rect2(origin, Vector2(2, 29)), WARM)
	draw_string(font, origin + Vector2(0, 20), title, HORIZONTAL_ALIGNMENT_CENTER, w, 15, WARM)
