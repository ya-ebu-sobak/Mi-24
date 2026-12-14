extends Control

const Flight = preload("res://arena/flight.gd")
const Stage = preload("res://arena/stage.gd")
const NAVY := Color("121c25e6")
const BLUE := Color("83c9ec")
const GOLD := Color("ffc375")
const WHITE := Color("f6fbff")
const COOL := Color("cee2eb")

var status := ""
var host_pause := false
var game: Flight
var stage: Stage
var watching := 0
var remaining := 3.0
var pace := 1
var pad := false
var details := true
var feedback := 0.0
var scored := false
var stick := Vector2.ZERO
var held := false
var drag := Vector2.ZERO
var font := ThemeDB.fallback_font

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _label(center: Vector2, text: String, pixels := 16, color := WHITE, outline := false) -> void:
	var pos := (center + Vector2(-font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x * 0.5,
			(font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5)).round()
	if outline:
		draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 4, NAVY)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)

func _band(center: Vector2, width: float, height: float, slope := 8.0, colour := NAVY) -> void:
	var a := center - Vector2(width, height) * 0.5
	var b := center + Vector2(width, height) * 0.5
	draw_colored_polygon(PackedVector2Array([a + Vector2(slope, 0), Vector2(b.x, a.y),
			b - Vector2(slope, 0), Vector2(a.x, b.y)]), colour)

func _score(cx: float) -> void:
	var seconds := floori(game.elapsed)
	var time := "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	var width := maxf(126.0, font.get_string_size(time, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 36)
	_band(Vector2(cx, 36), width + 310, 46, 10)
	_label(Vector2(cx, 36), time, 22)
	for k in 2:
		var sign_x := -1 if k == 0 else 1
		var tint: Color = Stage.TEAMS[k]
		var bar := Vector2(cx + sign_x * (width * 0.5 + 74), 36)
		_label(bar, "%02d" % game.scores[k], 24, tint)
		_label(bar + Vector2(52 * sign_x, 1), "◆" if k == 0 else "●", 15, tint)
		draw_line(bar + Vector2(-59, 21), bar + Vector2(59, 21), tint, 3)

func _racers() -> void:
	var camera := stage.camera
	for i in game.active:
		var r := game.players[i]
		if i == watching or r.restart > 0.0 or camera.is_position_behind(r.position):
			continue
		var point := (camera.unproject_position(r.position) / Vector2(stage.get_viewport().size) * size).round()
		if not Rect2(Vector2(16, 18), size - Vector2(32, 56)).has_point(point):
			continue
		var tint := BLUE if i < 4 else GOLD
		if watching == -1:
			var arrow := Vector2(sin(r.heading), -cos(r.heading))
			var side := arrow.orthogonal()
			draw_circle(point, 11, NAVY, true, -1, true)
			draw_colored_polygon(PackedVector2Array([point + arrow * 9, point - arrow * 6 - side * 6,
					point - arrow * 3, point - arrow * 6 + side * 6]), tint)
		else:
			var p := point - Vector2(0, clampf(2600.0 / maxf(1.0, camera.global_position.distance_to(r.position)), 16, 90))
			draw_rect(Rect2(p - Vector2(14, 3), Vector2(28, 6)), NAVY)
			for k in r.hearts:
				draw_rect(Rect2(p + Vector2(k * 9 - 13, -2), Vector2(8, 4)), tint if r.hit <= 0.0 else WHITE)
			draw_circle(p - Vector2(0, 9), 4.5, NAVY, true, -1, true)
			draw_circle(p - Vector2(0, 9), 3, tint, true, -1, true)

# Оба состава видны только наблюдателю. Полосы показывают остаток прочности,
# вторая колонка — текущую часть маршрута. Отдельной симуляции для таблицы нет.
func _roster() -> void:
	var x := 25.0
	var y := 94.0
	var area := Rect2(x - 8, y - 20, 299, 43 + game.active.size() * 32)
	draw_rect(area, NAVY)
	_label(Vector2(x + 34, y), tr("Пилот"), 14, COOL)
	_label(Vector2(x + 118, y), tr("Манёвр"), 14, COOL)
	_label(Vector2(x + 202, y), tr("Запас"), 14, COOL)
	_label(Vector2(x + 258, y), tr("Очки"), 14, COOL)
	for slot in game.active:
		y += 32
		var r := game.players[slot]
		var tint := BLUE if slot < 4 else GOLD
		if slot == watching:
			draw_rect(Rect2(x - 8, y - 15, 299, 30), Color(tint, 0.18))
			draw_rect(Rect2(x - 8, y - 15, 3, 30), tint)
		var number := ("◆" if slot < 4 else "●") + "  %02d" % (slot % 4 + 1)
		_label(Vector2(x + 34, y - 3), number, 15, tint)
		for i in Flight.HEARTS:
			var filled := r.restart <= 0.0 and r.hearts > i
			draw_rect(Rect2(x + 13 + i * 15, y + 9, 12, 3), tint if filled else Color("385262"))
		var status := tr("К центру") if r.passes % 2 == 0 else tr("По дуге")
		if r.restart > 0.0:
			status = tr("Возврат") + " %d" % ceili(r.restart)
		elif r.boost:
			status = tr("Ускорение")
		elif r.turning_back or absf(r.bank) > 0.65:
			status = tr("Поворот")
		_label(Vector2(x + 118, y), status, 14)
		_label(Vector2(x + 202, y), "%d%%" % roundi(r.energy * 100) if r.restart <= 0.0 else "—", 14)
		_label(Vector2(x + 258, y), str(r.points), 16, tint)

func _draw() -> void:
	if game == null or not stage or game.active.is_empty():
		return
	var cx := size.x * 0.5
	var cy := size.y * 0.5
	_score(cx)
	if not status.is_empty():
		var color := GOLD if watching == 4 else BLUE
		_band(Vector2(159, 36), 284, 38)
		_label(Vector2(159, 36), status, 15, color)
	if remaining <= 0.0:
		_racers()
	if game.spectator:
		if details:
			_roster()
		var title := tr("Общий вид")
		if watching >= 0:
			title = (tr("Синие") if watching < 4 else tr("Янтарные")) + "   %02d" % (watching % 4 + 1)
		_band(Vector2(cx, size.y - 62), 300, 40)
		_label(Vector2(cx, size.y - 62), title + "     ×%d" % pace, 18)
		var tip := tr("A  Камера     X  Скорость     Y  Состав     B  Меню") if pad else tr("Tab  Камера     R  Скорость     I  Состав     Esc  Меню")
		_label(Vector2(cx, size.y - 21), tip, 15, WHITE, true)
	else:
		var runner := game.players[watching]
		var pos := Vector2(140, size.y - 65)
		_band(pos, 236, 55)
		var color := BLUE if watching < 4 else GOLD
		var meter: Color = WHITE if runner.resting else color
		var right := Vector2(size.x - 140, pos.y)
		_band(right, 236, 55)
		var pulse := tr("Импульс")
		if runner.cooldown > 0.01:
			pulse += "   %.1f" % runner.cooldown
		_label(right + Vector2(0, -8), pulse, 16)
		if runner.pulse > 0.0:
			draw_rect(Rect2(right - Vector2(111, 25), Vector2(222, 50)), Color(color, runner.pulse * 0.26))
		var start := right + Vector2(-94, 12)
		draw_line(start, start + Vector2(185, 0), Color("395466"), 5)
		draw_line(start, start + Vector2(185 * (1.0 - runner.cooldown / Flight.REST), 0), color, 5)
		var at := Vector2(cx, pos.y)
		_band(at, 152, 33)
		if game.invulnerable:
			_label(at, tr("Неуязвимость"), 16, color)
		else:
			for k in Flight.HEARTS:
				var tone := (WHITE if runner.hit > 0.0 else color) if runner.hearts > k else Color("365363")
				_band(at + Vector2(39 * (k - 1), 0), 39, 10, 3, tone)
		if runner.hit > 0.0:
			for edge in 6:
				draw_rect(Rect2(Vector2.ZERO, size).grow(-edge * 8.0), Color(1.0, 0.58, 0.35, runner.hit * (0.6 - 0.1 * edge)), false, 8)
		_label(pos + Vector2(0, -8), tr("Ускорение") + "   %d%%" % roundi(runner.energy * 100), 16, WHITE)
		var base := pos + Vector2(-94, 12)
		draw_line(base, base + Vector2(185, 0), Color("395466"), 5)
		draw_line(base, base + Vector2(185 * runner.energy, 0), meter, 5)
		var tip := tr("Стик  Полёт     A  Импульс     X  Ускорение     Y  Тормоз     B  Меню") if pad else tr("WASD  Полёт     Пробел  Импульс     Shift  Ускорение     Ctrl  Тормоз     Esc  Меню")
		_label(Vector2(cx, size.y - 21), tip, 15, WHITE, true)
		if held:
			draw_circle(drag, 63, Color("10283d6e"), true, -1, true)
			draw_circle(drag, 63, WHITE, false, 1.5, true)
			draw_circle(drag + stick.limit_length() * Vector2(60, -60), 10, color, true, -1, true)
		if runner.restart > 0.0:
			_banner(tr("Возврат на старт") + "   %d" % ceili(runner.restart))
		elif runner.turning_back:
			_banner(tr("Край арены · авторазворот"))
		elif feedback > 0.0:
			var note := tr("Очко команде") if scored else tr("Касание")
			_label(Vector2(cx, 89.0 - 12.0 * (1.0 - feedback)), note, 18,
					Color(WHITE, smoothstep(0.0, 0.22, feedback)), true)
	if host_pause:
		_band(Vector2(cx, cy - 60), 380, 52)
		_label(Vector2(cx, cy - 60), tr("Ведущий поставил игру на паузу"), 18)
	elif remaining > 0.0:
		var p := Vector2(cx, cy - 60)
		draw_circle(p, 45, NAVY, true, -1, true)
		draw_arc(p, 43, -PI/2, -PI/2 + TAU * fposmod(remaining, 1.0), 80, BLUE, 4, true)
		_label(p, str(ceili(remaining)), 48)
	elif game.elapsed < 5.0 and not game.spectator and game.players[watching].restart <= 0.0:
		_banner(tr("Импульс действует вблизи"))

func _banner(text: String) -> void:
	var center := Vector2(size.x / 2, size.y - 117)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x + 48.0
	_band(center, width, 38)
	_label(center, text, 17)
