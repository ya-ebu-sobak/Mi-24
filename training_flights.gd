extends VBoxContainer

# Расписание и положение вычисляются из одного времени. Ни в состояние мира,
# ни в файл кампании гражданские рейсы не записываются.
const FIELDS := ["Берег", "Лесной", "Озёрный"]
const SITES := [Vector2(-8750, 3290), Vector2(0, 4280), Vector2(8750, 3290)]
const PILOTS := ["Анна", "Борис"]
const COLORS := [Color("65e1d1"), Color("ffbf76")]
const ROUTES := [[0, 1, 2], [2, 1, 0]]
const FLIGHT := 600
const STOP := 300
const PERIOD := FLIGHT + STOP
var _second := -1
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
	frame.set_content_margin_all(14)
	frame.border_color = COLORS[i]
	frame.border_width_left = 3
	panel.add_theme_stylebox_override("panel", frame)
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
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
	return {"status": status, "route": route, "bar": bar, "remaining": remaining, "totals": totals}

static func flight_at(i: int, now: int) -> Dictionary:
	var elapsed := now - (i + 1) * STOP
	var completed := maxi(0, (elapsed + STOP) / PERIOD)
	var flown := elapsed - completed * PERIOD
	var route: Array = ROUTES[i]
	var start: int = route[completed % route.size()]
	var end: int = route[(completed + 1) % route.size()]
	var ratio := float(maxi(0, flown)) / FLIGHT
	return {"start": start, "end": end, "flying": flown >= 0, "remaining": FLIGHT - flown if flown >= 0 else -flown,
		"percent": maxi(0, flown) * 100 / FLIGHT, "position": SITES[start].lerp(SITES[end], ratio),
		"landings": completed, "minutes": (completed * FLIGHT + maxi(0, flown)) / 60}

func update_clock(seconds: float) -> void:
	# Та же погрешность на границе секунды, что и у часов кампании.
	var now := maxi(0, floori(seconds + 0.000001))
	var locale := TranslationServer.get_locale()
	if now == _second and locale == _locale:
		return
	_second = now
	_locale = locale
	flights.clear()
	_clock.text = "%02d:%02d" % [now / 3600 % 24, now / 60 % 60]
	var info := PackedStringArray([tr("Учебные рейсы")])
	var totals := PackedStringArray()
	for i in PILOTS.size():
		var flight := flight_at(i, now)
		flights.append(flight)
		var card := _cards[i]
		var pilot := tr(PILOTS[i])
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
	for flight in flights:
		var a := points[flight.start]
		var b := points[flight.end]
		chart.draw_line(a, b, Color(ink, 0.8), 3.0, true)
		chart.draw_dashed_line(a, b, Color("a5c7cb"), 1.2, 5.0)
	for i in flights.size():
		var flight := flights[i]
		var a := points[flight.start]
		var b := points[flight.end]
		var p: Vector2 = offset + Vector2(flight.position.x, -flight.position.y) * scale_px
		var direction := a.direction_to(b)
		var lane := Vector2(0, -6 if i == 0 else 6)
		if flight.flying:
			chart.draw_line(a + lane, p + lane, COLORS[i], 2.4, true)
			_plane(chart, p + lane, direction, COLORS[i])
		else:
			chart.draw_circle(a + Vector2(-10 if i == 0 else 10, 0), 5.0, ink, true, -1, true)
			chart.draw_circle(a + Vector2(-10 if i == 0 else 10, 0), 3.5, COLORS[i], true, -1, true)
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
