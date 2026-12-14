extends VBoxContainer

signal preview_requested(pilot: int)
signal road_requested
var road := Button.new()

const Route = preload("res://training_route.gd")
const FIELDS := Route.FIELDS
const SITES := Route.SITES
const PILOTS := Route.PILOTS
const COLORS := [Color("65e1d1"), Color("ffbf76")]
const STEPS := 96

var _second := -1
var _sample := -1.0
var _locale := ""
var text := ""
var flights: Array[Dictionary] = []
var _cards: Array[Dictionary] = []
var _clock: Label

func _ready() -> void:
	custom_minimum_size.x = 260
	add_theme_constant_override("separation", 10)
	var header := HBoxContainer.new()
	add_child(header)
	_label(header, "Расписание", 16, Color("e0eae8")).size_flags_horizontal = SIZE_EXPAND_FILL
	_clock = _label(header, "", 16, Color("b1c7c9"))
	for i in PILOTS.size():
		_cards.append(_card(i))
	road.text = "Маршрут по дорогам"
	road.tooltip_text = "Выбрать маршрут и посмотреть поездку в 3D"
	road.custom_minimum_size.y = 34
	road.add_theme_font_size_override("font_size", 15)
	road.pressed.connect(road_requested.emit)
	add_child(road)
	update_clock(0.0)

func _label(parent: Node, value: String, points: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label

func _card(i: int) -> Dictionary:
	var panel := PanelContainer.new()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("202c30")
	frame.set_corner_radius_all(6)
	frame.set_content_margin_all(11)
	frame.border_color = COLORS[i]
	frame.border_width_left = 3
	panel.add_theme_stylebox_override("panel", frame)
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.alignment = ALIGNMENT_CENTER
	panel.add_child(box)
	var title := HBoxContainer.new()
	box.add_child(title)
	_label(title, PILOTS[i], 19, COLORS[i]).size_flags_horizontal = SIZE_EXPAND_FILL
	var status := _label(title, "", 14, COLORS[i])
	var route := _label(box, "", 16, Color("f0f6f6"))
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 6
	for key in ["background", "fill"]:
		var strip := StyleBoxFlat.new()
		strip.bg_color = COLORS[i] if key == "fill" else Color("111a1e")
		strip.set_corner_radius_all(3)
		bar.add_theme_stylebox_override(key, strip)
	box.add_child(bar)
	var remaining := _label(box, "", 14, Color("c7d8dc"))
	var totals := _label(box, "", 13, Color("b1c7c9"))
	var show_flight := Button.new()
	show_flight.name = "Watch%d" % i
	show_flight.text = "Посмотреть в 3D"
	show_flight.tooltip_text = "Просмотр рейса без изменения времени кампании"
	show_flight.accessibility_name = tr("Посмотреть в 3D") + " · " + tr(PILOTS[i])
	show_flight.custom_minimum_size.y = 28
	show_flight.add_theme_font_size_override("font_size", 14)
	show_flight.add_theme_color_override("font_color", COLORS[i])
	show_flight.pressed.connect(func(): preview_requested.emit(i))
	box.add_child(show_flight)
	return {"status": status, "route": route, "bar": bar, "remaining": remaining, "totals": totals, "watch": show_flight}

func update_clock(seconds: float) -> void:
	# Та же погрешность на границе секунды, что и у часов кампании.
	var now := maxi(0, floori(seconds + 0.000001))
	var locale := TranslationServer.get_locale()
	if seconds == _sample and locale == _locale:
		return
	_second = now
	_sample = seconds
	_locale = locale
	flights.clear()
	_clock.text = "%02d:%02d" % [now / 3600 % 24, now / 60 % 60]
	var info := PackedStringArray([tr("Учебные рейсы")])
	var totals := PackedStringArray()
	for i in PILOTS.size():
		var flight := Route.flight_at(i, seconds)
		flights.append(flight)
		var card := _cards[i]
		var pilot := tr(PILOTS[i])
		card.watch.accessibility_name = tr("Посмотреть в 3D") + " · " + pilot
		var field := tr(FIELDS[flight.start])
		var dest := tr(FIELDS[flight.end])
		card.route.text = "%s  →  %s" % [field, dest]
		card.bar.value = flight.percent
		card.status.text = "%d%%" % flight.percent if flight.flying else tr("Стоянка")
		var duration := "%02d:%02d" % [flight.remaining / 60, flight.remaining % 60]
		card.remaining.text = (tr("До посадки  %s") if flight.flying else tr("До вылета  %s")) % duration
		card.totals.text = tr("Налёт %d мин · Посадок %d") % [flight.minutes, flight.landings]
		if flight.flying:
			info.append("%s → %s %d%%" % [pilot, dest, flight.percent])
		else:
			info.append("%s · %s" % [pilot, field])
		totals.append(tr("%s · посадок %d · налёт %d мин") % [pilot, flight.landings, flight.minutes])
	text = "    |    ".join(info)
	tooltip_text = "\n".join(totals)
	accessibility_name = text
	accessibility_description = tooltip_text

# Слой рисует карта, поэтому её масштаб, отступы и обработка мыши остаются общими.
func draw_routes(chart: Control, scale_px: float, offset: Vector2) -> void:
	var font := ThemeDB.fallback_font
	var ink := Color("102027")
	var points := PackedVector2Array()
	for pos in SITES:
		points.append(offset + Vector2(pos.x, -pos.y) * scale_px)
	for i in flights.size():
		var flight := flights[i]
		var path := PackedVector2Array()
		var scale := Vector2(scale_px, -scale_px)
		for k in STEPS + 1:
			path.append(offset + Route.point(flight.start, flight.end, float(k) / STEPS) * scale)
		chart.draw_polyline(path, Color(ink, 0.85), 3.0, true)
		chart.draw_polyline(path, Color("a5c7cb"), 1.0, true)
		if flight.flying:
			var p: Vector2 = offset + flight.position * scale
			var t: float = flight.seconds / Route.FLIGHT
			var trail := path.slice(0, floori(t * STEPS) + 1)
			if trail[-1] != p:
				trail.append(p)
			if trail.size() > 1:
				chart.draw_polyline(trail, COLORS[i], 2.5, true)
	# Значки поверх обеих линий. Места на стоянке разнесены по краям точки.
	for i in flights.size():
		var flight := flights[i]
		var p: Vector2 = offset + Vector2(flight.position.x, -flight.position.y) * scale_px
		if flight.flying:
			var t: float = flight.seconds / Route.FLIGHT
			var before := Route.point(flight.start, flight.end, t - 0.001)
			var after := Route.point(flight.start, flight.end, t + 0.001)
			var other := flights[1 - i]
			if other.flying and flight.position.distance_to(other.position) * scale_px < 18.0:
				p.y += -9.0 if i == 0 else 9.0
			_plane(chart, p, before.direction_to(after) * Vector2(1, -1), COLORS[i])
		else:
			p += Vector2(-10 if i == 0 else 10, 0)
			chart.draw_circle(p, 5.0, ink, true, -1, true)
			chart.draw_circle(p, 3.5, COLORS[i], true, -1, true)
	for i in points.size():
		var p := points[i]
		chart.draw_circle(p, 4.0, ink, true, -1, true)
		chart.draw_circle(p, 2.5, Color.WHITE, true, -1, true)
		var title := tr(FIELDS[i])
		var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var label := p - Vector2(w * 0.5, 15)
		chart.draw_rect(Rect2(label - Vector2(5, 14), Vector2(w + 10, 19)), ink)
		chart.draw_string(font, label, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

func _plane(chart: Control, p: Vector2, heading: Vector2, color: Color) -> void:
	var shape := PackedVector2Array([Vector2(10, 0), Vector2(3, 2), Vector2(0, 8), Vector2(-2, 8),
		Vector2(-2, 2), Vector2(-7, 1), Vector2(-9, 4), Vector2(-9, -4), Vector2(-7, -1),
		Vector2(-2, -2), Vector2(-2, -8), Vector2(0, -8), Vector2(3, -2)])
	for j in shape.size():
		shape[j] = p + shape[j].rotated(heading.angle())
	chart.draw_colored_polygon(shape, color)
	shape.append(shape[0])
	chart.draw_polyline(shape, Color("102027"), 1.4, true)
