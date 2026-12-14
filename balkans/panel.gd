extends Control

# Интерфейс рисуется в разрешении окна, независимо от качества 3D.
signal visit(number: int)
signal picked(point: Vector2)
signal travel
signal quality
signal back
signal atlas

const Journey = preload("res://balkans/journey.gd")
const Places = preload("res://balkans/places.gd")
const Overview = preload("res://balkans/overview.gd")
const NIGHT := Color("0c1f2cf2")
const SEA := Color("1d3946")
const TEAL := Color("8fe5de")
const PAPER := Color("f4f7f5")
const MUTED := Color("b9ced2")
const SUN := Color("ffd78b")
var planning := false
var chrome := Control.new()
var sheet := ColorRect.new()
var chart := Overview.new()
var title := Label.new()
var position_text := Label.new()
var summary := Label.new()
var cruise := Button.new()
var detail := Button.new()
var locations: Array[Button] = []
var shortcut := Button.new()
var page_back := Button.new()
var find_city := Button.new()
var finder := preload("res://balkans/city_search.gd").new()
var _side := VBoxContainer.new()
var _return_focus: Control
var _origin := Vector2.ZERO
var _bearing := 0.0
var _pin := Vector2.INF
var _city := -1
var home := Button.new()
var _status := Label.new()
var _bar := ProgressBar.new()
var _wait := ColorRect.new()
var _last := -2
var _was_flying := false

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	chrome.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(chrome)
	chrome.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_top()
	_build_base()
	_build_atlas()
	_build_wait()

static func _box(color: Color, radius: int, mx := 12, my := 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = mx
	style.content_margin_right = mx
	style.content_margin_top = my
	style.content_margin_bottom = my
	return style

func _card(parent: Control, anchor: Vector2, offset: Vector2, body: Control) -> void:
	var frame := PanelContainer.new()
	parent.add_child(frame)
	frame.add_theme_stylebox_override("panel", _box(NIGHT, 10, 9, 8))
	for edge in [SIDE_RIGHT, SIDE_LEFT]:
		frame.set_anchor_and_offset(edge, anchor.x, offset.x)
	for edge in [SIDE_BOTTOM, SIDE_TOP]:
		frame.set_anchor_and_offset(edge, anchor.y, offset.y)
	frame.grow_horizontal = GROW_DIRECTION_BEGIN if anchor.x == 1 else (GROW_DIRECTION_BOTH if anchor.x == 0.5 else GROW_DIRECTION_END)
	frame.grow_vertical = GROW_DIRECTION_BEGIN if anchor.y == 1 else GROW_DIRECTION_END
	frame.add_child(body)
	frame.mouse_filter = MOUSE_FILTER_IGNORE

func _font(label: Label, px: int, tone: Color) -> Label:
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", tone)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	return label

func _label(caption: String, px: int, tone := PAPER) -> Label:
	var label := _font(Label.new(), px, tone)
	label.text = caption
	return label

func _button(button: Button, caption: String, action: Callable, accent := false) -> Button:
	button.text = caption
	button.focus_mode = FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.custom_minimum_size = Vector2(48, 40)
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_stylebox_override("normal", _box(SUN if accent else SEA, 6))
	button.add_theme_stylebox_override("hover", _box(Color("ffe6b3") if accent else Color("305764"), 6))
	for key in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(key, _box(TEAL, 6))
		button.add_theme_color_override("font_" + key + "_color", NIGHT)
	button.add_theme_color_override("font_color", NIGHT if accent else PAPER)
	button.add_theme_color_override("font_hover_color", NIGHT if accent else Color.WHITE)
	if accent:
		button.add_theme_color_override("font_focus_color", NIGHT)
	button.pressed.connect(action)
	return button

func _build_top() -> void:
	var caption := HBoxContainer.new()
	caption.add_theme_constant_override("separation", 14)
	_card(chrome, Vector2.ZERO, Vector2(22, 20), caption)
	var line := ColorRect.new()
	line.color = TEAL
	line.custom_minimum_size.x = 4
	caption.add_child(line)
	var captions := VBoxContainer.new()
	captions.add_theme_constant_override("separation", 1)
	caption.add_child(captions)
	captions.add_child(_font(title, 23, PAPER))
	captions.add_child(_font(position_text, 14, MUTED))
	position_text.custom_minimum_size.x = 345
	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	_card(chrome, Vector2(1, 0), Vector2(-22, 20), right)
	right.add_child(_button(shortcut, "Карта  [M]", atlas.emit, true))
	right.add_child(_button(home, "В меню  [Esc]", back.emit))
	if planning:
		shortcut.text = "К карте  [M / Esc]"
		home.hide()

func _build_base() -> void:
	var dock := VBoxContainer.new()
	dock.add_theme_constant_override("separation", 7)
	_card(chrome, Vector2(0.5, 1), Vector2(0, -18), dock)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 7)
	dock.add_child(row)
	row.add_child(_button(Button.new(), "‹", _step.bind(-1)))
	row.add_child(_button(cruise, "Пролёт  [Пробел]", travel.emit, true))
	cruise.custom_minimum_size.x = 202
	row.add_child(_button(Button.new(), "›", _step.bind(1)))
	row.add_child(_font(summary, 15, TEAL))
	summary.custom_minimum_size.x = 292
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var guide := _label("Мышь или стрелки · обзор     WASD · движение     Колесо · высота     Shift · быстрее     H · скрыть", 14, MUTED)
	guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dock.add_child(guide)

func _step(direction: int) -> void:
	var to := _last + direction
	if _last < 0:
		to = -1 if direction < 0 else 0
	visit.emit(posmod(to, Journey.STOPS.size()))

func _build_atlas() -> void:
	add_child(sheet)
	sheet.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	sheet.color = Color("081924f1")
	var center := CenterContainer.new()
	sheet.add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var frame := PanelContainer.new()
	center.add_child(frame)
	frame.add_theme_stylebox_override("panel", _box(NIGHT, 12, 16, 16))
	var row := HBoxContainer.new()
	frame.add_child(row)
	row.add_theme_constant_override("separation", 25)
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.set_border_width_all(2)
	outline.set_expand_margin_all(3)
	outline.set_corner_radius_all(8)
	outline.border_color = SUN
	chart.prefer_pin = planning
	chart.custom_minimum_size = Vector2(618, 624)
	chart.picked.connect(_pick_point)
	chart.resume.connect(_resume)
	row.add_child(chart)
	var side := _side
	row.add_child(side)
	side.custom_minimum_size.x = 364
	side.add_theme_constant_override("separation", 4)
	side.add_child(_label("Балканы", 30))
	var hint := "Выберите место для просмотра в 3D" if planning else "Выберите точку на карте или один из видов"
	side.add_child(_label(hint, 15, MUTED))
	side.add_child(_label("Стрелки и Enter · Tab к списку", 14, TEAL))
	side.add_spacer(false)
	for i in Journey.STOPS.size():
		var choice := Button.new()
		_button(choice, "%02d      %s" % [i + 1, tr(Journey.STOPS[i][0])], visit.emit.bind(i))
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.toggle_mode = true
		choice.custom_minimum_size.y = 38
		side.add_child(choice)
		locations.append(choice)
	side.add_child(_button(find_city, "Найти город   [Ctrl+F]", open_search))
	find_city.add_theme_color_override("font_color", TEAL)
	side.add_spacer(false)
	side.add_child(_label("Высоты и глубины · NOAA ETOPO 2022", 13, MUTED))
	side.add_child(_label("Камера останавливается в 37,5 км от края карты", 13, MUTED))
	side.add_spacer(false)
	side.add_child(_button(detail, "", quality.emit))
	side.add_child(_button(page_back, "К планированию  [Esc]" if planning else "К пейзажу  [Esc]", atlas.emit, true))
	for button: Button in locations + [find_city, detail, page_back, shortcut]:
		button.focus_mode = FOCUS_ALL
		button.add_theme_stylebox_override("focus", outline)
	row.add_child(finder)
	finder.build(self, outline)
	finder.preview.connect(_preview)
	finder.chosen.connect(_pick_city)
	finder.canceled.connect(_cancel_search)
	sheet.hide()

func open_search() -> void:
	if not sheet.visible:
		return
	if not finder.visible:
		_pin = chart.cursor.point if chart.cursor.visible else Vector2.INF
		_return_focus = get_viewport().gui_get_focus_owner()
		chart.focus_mode = FOCUS_NONE
		_side.hide()
	finder.start()

func _preview(index: int) -> void:
	chart.set_view(Places.point(index) if index >= 0 else _origin, _bearing)

func _end_search() -> void:
	finder.hide()
	_side.show()
	chart.focus_mode = FOCUS_ALL

func _cancel_search() -> void:
	_end_search()
	chart.set_view(_origin, _bearing)
	if is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	else:
		chart.grab_focus()
	if _pin.is_finite() and chart.has_focus():
		chart.show_pin(_pin)

func _pick_point(point: Vector2) -> void:
	if finder.visible:
		_end_search()
	if not planning or point != _origin:
		_city = -1
	_last = -2
	picked.emit(point)

func _pick_city(index: int) -> void:
	_end_search()
	_city = index
	_last = -2
	picked.emit(Places.point(index))

func _build_wait() -> void:
	add_child(_wait)
	_wait.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_wait.color = Color("0c1f2c")
	var center := CenterContainer.new()
	_wait.add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.custom_minimum_size.x = 400
	center.add_child(column)
	var label := _label("Балканы", 34)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(label)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_font(_status, 17, MUTED))
	column.add_child(_bar)
	_bar.max_value = 1.0
	_bar.custom_minimum_size.y = 5
	_bar.show_percentage = false
	_bar.add_theme_stylebox_override("fill", _box(TEAL, 2, 0, 0))
	_bar.add_theme_stylebox_override("background", _box(SEA, 2, 0, 0))
	column.add_child(_button(Button.new(), "К карте  [Esc]" if planning else "В меню  [Esc]", back.emit))

func wait_for(caption: String, fraction: float) -> void:
	chrome.hide()
	sheet.hide()
	_wait.show()
	_status.text = caption
	_bar.visible = fraction >= 0
	_bar.value = fraction

func show_view() -> void:
	_wait.hide()
	sheet.hide()
	chrome.show()

func _resume() -> void:
	if planning:
		picked.emit(_origin)
	else:
		atlas.emit()

func show_map(path: Journey, low: bool) -> void:
	show_chart(path.location(), path.heading, path.index, low)

func current_city() -> int:
	return _city

func show_places(point: Vector2, heading: float, index: int, city: int, low: bool) -> void:
	_city = city
	_last = -2
	show_chart(point, heading, index, low)
	if index < 0:
		chart.show_pin(point)

func show_chart(point: Vector2, heading: float, index: int, low: bool) -> void:
	chrome.hide()
	_wait.hide()
	sheet.show()
	_origin = point
	_bearing = heading
	chart.set_view(_origin, _bearing)
	chart.grab_focus()
	for i in locations.size():
		locations[i].set_pressed_no_signal(index == i)
	set_quality(low)

func set_quality(low: bool) -> void:
	detail.text = "Детали рельефа · низкие" if low else "Детали рельефа · обычные"

func update_view(path: Journey, flying: bool, clearance: float) -> void:
	# Как и у готовых видов, после 20 км пути показываем свободный обзор.
	if _city >= 0 and (path.index >= 0 or path.distance > 20000.0):
		_city = -1
		_last = -2
	if _last != path.index:
		_last = path.index
		title.text = Places.label(_city) if _city >= 0 else tr(path.title())
	if _was_flying != flying:
		_was_flying = flying
		cruise.text = "Пауза  [Пробел]" if flying else "Пролёт  [Пробел]"
	position_text.text = tr("%.3f° с. ш.    %.3f° в. д.    ·    %03d°") % [path.lat, path.lon, roundi(path.heading) % 360]
	summary.text = tr("%.0f м над землёй    ·    %.1f км пути") % [clearance, path.distance / 1000.0]
