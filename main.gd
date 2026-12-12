extends Control

const Schedule = preload("res://schedule.gd")
const PALETTE := [Color("72dec6"), Color("ffb877")]
const INK := Color("e6eff3")
const MUTED := Color("9db3c1")
const START := 3430.0
var clock := START
var paused := false

func _process(delta: float) -> void:
	if paused:
		return
	var prev := floori(clock)
	clock += 8.0 * delta
	if floori(clock) != prev:
		queue_redraw()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_SPACE: paused = not paused
		KEY_LEFT: clock = maxf(0.0, clock - 600)
		KEY_RIGHT: clock += 600
		KEY_HOME: clock = 0.0
	queue_redraw()

func _time(t: int) -> String:
	return "%02d:%02d:%02d" % [t / 3600, t / 60 % 60, t % 60]

func _point(p: Vector2) -> Vector2:
	return Vector2(315, 350) + p * 0.0115

func _label(at: Vector2, value: String, px := 16, color := INK) -> void:
	draw_string(ThemeDB.fallback_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

func _route(leg: Dictionary) -> String:
	return Schedule.FIELDS[leg.from] + "  →  " + Schedule.FIELDS[leg.to]

func _draw() -> void:
	var state := Schedule.snapshot(clock)
	draw_rect(Rect2(0, 0, 1120, 640), Color("101924"))
	_label(Vector2(38, 49), "Учебные рейсы", 28)
	_label(Vector2(38, 77), "Гражданская авиация   /   Схема маршрутов   /   48 × 48 км", 15, MUTED)
	_label(Vector2(830, 51), "ПАУЗА" if paused else "ВРЕМЯ   ×8", 16, MUTED)
	_label(Vector2(954, 52), _time(state.time), 25)
	draw_rect(Rect2(38, 104, 554, 456), Color("182633"))
	for x in range(39, 592, 46):
		draw_line(Vector2(x, 104), Vector2(x, 560), Color("223442"))
	for y in range(120, 560, 46):
		draw_line(Vector2(38, y), Vector2(592, y), Color("223442"))
	for i in 3:
		var pos := _point(Schedule.POINTS[i])
		var next := _point(Schedule.POINTS[(i + 1) % 3])
		draw_dashed_line(pos, next, Color("5e7689"), 2, 8)
		draw_circle(pos, 9, INK, false, 2, true)
		_label(pos + Vector2(-34, -21 if i == 1 else 34), Schedule.FIELDS[i], 17)
	for p in state.pilots:
		var crew: int = p.leg.crew
		var color: Color = PALETTE[crew]
		var pos := _point(p.position)
		if p.airborne:
			draw_line(_point(Schedule.POINTS[p.leg.from]), pos, color, 3, true)
		draw_circle(pos, 14, Color(color, .18), true, -1, true)
		draw_circle(pos, 6, color, true, -1, true)
		var y := 127 + crew * 108
		_label(Vector2(630, y), Schedule.CREWS[crew], 21, color)
		_label(Vector2(749, y), _route(p.leg), 18)
		var status := "В пути   %d%%" % floori(p.progress * 100) if p.airborne else "Вылет в " + _time(p.leg.departure)
		_label(Vector2(630, y + 31), status, 15)
		_label(Vector2(830, y + 31), "Рейсов %d   ·   Налёт %d мин" % [p.completed, p.air_seconds / 60], 15, MUTED)
		draw_rect(Rect2(630, y + 47, 452, 4), Color("304659"))
		draw_rect(Rect2(630, y + 47, 452 * p.progress, 4), color)
	_label(Vector2(630, 335), "Последние посадки", 20)
	if state.history.is_empty():
		_label(Vector2(630, 373), "Рейсы ещё не завершены", 16, MUTED)
	for i in state.history.size():
		var leg = state.history[i]
		var y: int = 372 + 34 * i
		_label(Vector2(630, y), _time(leg.arrival), 16, MUTED)
		_label(Vector2(733, y), Schedule.CREWS[leg.crew], 16, PALETTE[leg.crew])
		_label(Vector2(820, y), _route(leg), 16)
	_label(Vector2(38, 607), "Пробел   Пауза          ←  /  →   10 минут назад или вперёд          Home   К началу дня", 16, MUTED)
