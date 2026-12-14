extends Control

# Географическая карта без границ. Долгота идёт вправо, широта — вверх.
signal picked(lonlat: Vector2)
signal resume

const IMAGE_PATH := "res://balkans/data/overview.png"
var _background: Texture2D
var _requested := false
var _failed := false
const Journey = preload("res://balkans/journey.gd")
const BOUNDS := preload("res://balkans/relief.gd").BOUNDS
const ASPECT := 20.0 * cos(deg_to_rad(42.0)) / 15.0
const INK := Color("122f3b")
const PAPER := Color("fff6e5")
var _layout := preload("res://balkans/labels.gd").new()
# Долгота, широта и угол подписи на карте.
const SEAS := {
	"Адриатика": Vector3(15.74, 42.76, 32),
	"Чёрное море": Vector3(30.32, 43.44, -40),
	"Ионическое море": Vector3(18.25, 37.16, -10),
	"Эгейское море": Vector3(25.67, 38.47, -55),
	"Средиземное море": Vector3(20.23, 34.67, 0),
}
const RANGES := {
	"Альпы": Vector3(13.48, 47.24, -9),
	"Карпаты": Vector3(25.33, 46.72, 50),
}
var _location := BOUNDS.get_center()
var _heading := 0.0
var _marker: Node2D
var prefer_pin := false
var cursor := preload("res://balkans/pin.gd").new()

func _ready() -> void:
	focus_mode = FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(func():
		cursor.reset(_location)
		queue_redraw())
	mouse_default_cursor_shape = CURSOR_CROSS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_marker = Node2D.new()
	_marker.hide()
	add_child(_marker)
	_marker.draw.connect(_draw_marker)
	add_child(cursor)
	cursor.visibility_changed.connect(_pin_changed)
	cursor.reset(_location)
	resized.connect(_place_marker)
	_place_marker()
	visibility_changed.connect(_request)
	_request.call_deferred()

func _request() -> void:
	if not _requested and is_visible_in_tree():
		_requested = true
		_load_image(get_tree(), weakref(self))

# Запрос запускается только при открытии карты. Если окно уже закрыто,
# забираем результат и сразу отпускаем ресурс.
static func _load_image(tree: SceneTree, chart_ref: WeakRef) -> void:
	var requested := ResourceLoader.load_threaded_request(IMAGE_PATH) == OK
	if requested:
		# При выходе из игры следующего кадра уже не будет.
		var finish := func(): ResourceLoader.load_threaded_get(IMAGE_PATH)
		tree.root.tree_exiting.connect(finish, CONNECT_ONE_SHOT)
		while ResourceLoader.load_threaded_get_status(IMAGE_PATH) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await tree.process_frame
		tree.root.tree_exiting.disconnect(finish)
	var texture := ResourceLoader.load_threaded_get(IMAGE_PATH) if requested else load(IMAGE_PATH)
	var chart = chart_ref.get_ref()
	if chart:
		chart._background = texture
		chart._failed = texture == null
		chart._marker.visible = texture != null and not (chart.prefer_pin and chart.cursor.visible)
		chart.queue_redraw()

func set_view(lonlat: Vector2, heading_degrees: float) -> void:
	var next := lonlat.clamp(BOUNDS.position, BOUNDS.end)
	if next != _location:
		_location = next
		_layout.select_near(next)
	_heading = heading_degrees
	cursor.reset(_location)
	_place_marker()

func map_rect() -> Rect2:
	var width := minf(size.x, size.y * ASPECT)
	var extent := Vector2(width, width / ASPECT)
	return Rect2((size - extent) * 0.5, extent)

func point_for(lonlat: Vector2) -> Vector2:
	var rect := map_rect()
	return rect.position + rect.size * Vector2(lonlat.x - BOUNDS.position.x, BOUNDS.end.y - lonlat.y) / BOUNDS.size

func location_at(point: Vector2) -> Vector2:
	var rect := map_rect()
	if not rect.has_area():
		return _location
	var uv := ((point - rect.position) / rect.size).clamp(Vector2.ZERO, Vector2.ONE)
	return BOUNDS.position + Vector2(uv.x, 1.0 - uv.y) * BOUNDS.size

func _has_point(point: Vector2) -> bool:
	var rect := map_rect()
	return rect.has_area() and point == point.clamp(rect.position, rect.end)

func _gui_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey and event.pressed and has_focus():
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		# До появления карты нельзя выбирать точку и стрелками.
		if not _background and cursor.STEPS.has(key):
			accept_event()
			return
		if cursor.move_key(event, BOUNDS):
			_place_cursor()
		elif key == KEY_HOME:
			cursor.reset(_location)
		elif key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and not event.echo:
			if cursor.visible:
				picked.emit(cursor.point)
			else:
				resume.emit()
		else:
			return
		accept_event()
		return
	var point: Vector2
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		point = event.position
	elif event is InputEventScreenTouch and event.pressed:
		point = event.position
	else:
		return
	# Не выбираем точку случайным щелчком по заглушке во время загрузки.
	if _background and _has_point(point):
		# Координаты края карты нужны для сетки. Ограничиваем только выбор,
		# чтобы метка совпадала с камерой и с указателем клавиатуры.
		var target := location_at(point)
		target.y = Journey.latitude(target.y, BOUNDS)
		target.x = Journey.longitude(target.x, target.y, BOUNDS)
		set_view(target, _heading)
		picked.emit(_location)
		accept_event()

func show_pin(point: Vector2) -> void:
	cursor.point = point
	cursor.show()
	_place_cursor()

func _place_cursor() -> void:
	cursor.position = point_for(cursor.point)
	cursor.queue_redraw()
	_pin_changed()

func _pin_changed() -> void:
	# В справочнике булавка обозначает само место, поэтому второй знак не нужен.
	if prefer_pin:
		_marker.visible = _background != null and not cursor.visible
	if _layout.cover(cursor.obstacles()):
		queue_redraw()

func _place_marker() -> void:
	if not _marker:
		return
	if cursor.visible:
		_place_cursor()
	_marker.position = point_for(_location)
	_marker.rotation_degrees = _heading
	_marker.scale = Vector2.ONE * clampf(map_rect().size.x / 720.0, 0.84, 1.26)
	# Поворот стрелки не требует перерисовки подписей.
	if not _layout.frame.has_area() or _layout.arrow.get_center().distance_squared_to(_marker.position) > 9:
		queue_redraw()

func _draw_marker() -> void:
	_marker.draw_circle(Vector2.ZERO, 14, Color("0e25379e"), true, -1, true)
	_marker.draw_circle(Vector2.ZERO, 12, PAPER, false, 1.6, true)
	var arrow := PackedVector2Array([Vector2(0, -19), Vector2(9, 8), Vector2(0, 4), Vector2(-9, 8)])
	_marker.draw_colored_polygon(arrow, Color("ffb44d"))
	arrow.append(arrow[0])
	_marker.draw_polyline(arrow, INK, 2.0, true)

func _draw() -> void:
	var rect := map_rect()
	if not rect.has_area():
		return
	if not _background:
		draw_rect(rect, INK)
		var status := "Не удалось загрузить рельеф" if _failed else "Открываем рельеф…"
		_label(tr(status), rect.get_center(), 17, PAPER, INK)
		return
	draw_texture_rect(_background, rect, false)
	if has_focus():
		draw_rect(rect.grow(3.0), Color("8fe5de"), false, 2.0)
	_grid(rect)
	_ensure_layout(rect)
	for item in _layout.items:
		if item.hidden:
			continue
		if item.radius > 0.0:
			var dot: Vector2 = item.dot.get_center()
			draw_circle(dot, item.radius + 1.4, PAPER, true, -1, true)
			draw_circle(dot, item.radius, item.face, true, -1, true)
		if item.index >= 0 and item.selected:
			var plate: Rect2 = item.areas[0]
			draw_rect(plate, INK)
			draw_rect(plate.grow(-1.0), Color("ffd98e"))
			_label(item.text, item.center, item.pt, INK, Color("ffd98e"), 0.0, 1)
		else:
			_label(item.text, item.center, item.pt, item.face, item.edge, item.angle, 4 if item.index >= 0 else 3)

func _grid(rect: Rect2) -> void:
	var color := Color("123e5430")
	for lon in range(15, 31, 5):
		var p := point_for(Vector2(lon, 49))
		draw_line(p, p + Vector2.DOWN * rect.size.y, color, 1.0, true)
	for lat in range(35, 46, 5):
		var p := point_for(Vector2(12, lat))
		draw_line(p, p + Vector2.RIGHT * rect.size.x, color, 1.0, true)

func _ensure_layout(rect: Rect2) -> void:
	if _layout.frame == rect and _layout.language == TranslationServer.get_locale() \
			and _layout.font == get_theme_default_font() and _layout.arrow.get_center().distance_squared_to(_marker.position) <= 9:
		return
	_layout.begin(rect, get_theme_default_font(), _marker)
	var pt := clampi(roundi(rect.size.x * 0.020), 13, 19)
	var small := maxi(10, pt - 4)
	var halo := Color("fff9e0d0")
	for lon in range(15, 31, 5):
		_layout.feature("%d°" % lon, point_for(Vector2(lon, 49)) + Vector2(0, small), small, INK, halo)
	for lat in range(35, 46, 5):
		_layout.feature("%d°" % lat, point_for(Vector2(12, lat)) + Vector2(small * 1.5, 0), small, INK, halo)
	_names(SEAS, pt - 2, Color("e6fcf6"), Color("1039529e"))
	_names(RANGES, pt - 1, Color("4e4d34"), Color("fff4dab3"))
	_layout.cities(self, pt)
	_layout.cover(cursor.obstacles())

func _names(names: Dictionary, pt: int, face: Color, edge: Color) -> void:
	for name_ru: String in names:
		var coord: Vector3 = names[name_ru]
		var line := "\u200a".join(tr(name_ru).to_upper().split(""))
		_layout.feature(line, point_for(Vector2(coord.x, coord.y)), pt, face, edge, coord.z)

func _width(line: String, pt: int) -> float:
	return get_theme_default_font().get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, pt).x

func _label(line: String, p: Vector2, pt: int, face: Color, edge: Color, angle := 0.0, outline := 3) -> void:
	var font := get_theme_default_font()
	var base := Vector2(-_width(line, pt) * 0.5, (font.get_ascent(pt) - font.get_descent(pt)) * 0.5).round()
	draw_set_transform(p.round(), deg_to_rad(angle))
	draw_string_outline(font, base, line, HORIZONTAL_ALIGNMENT_LEFT, -1, pt, outline, edge)
	draw_string(font, base, line, HORIZONTAL_ALIGNMENT_LEFT, -1, pt, face)
	draw_set_transform(Vector2.ZERO)
