extends Control

# Пробный экран. Читаем только общие данные полёта, симуляцию не меняем.
var _next_ms := 0
var _values := PackedInt32Array()

func refresh(hud) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_ms:
		return
	_next_ms = now + 100
	var values := PackedInt32Array([roundi(hud.speed), roundi(hud.alt), roundi(hud.hdg) % 360,
		roundi(hud.vs * 10), roundi(hud.col * 100)])
	if values == _values:
		return
	_values = values
	queue_redraw()
	(get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE

func _draw() -> void:
	if _values.is_empty():
		return
	var ru := TranslationServer.get_locale().begins_with("ru")
	var labels := ["СКОР.  км/ч", "ВЫС.  м", "КУРС", "ВЕРТ.  м/с", "ШАГ  %"] if ru else [
		"SPEED  km/h", "AGL  m", "HDG", "V/S  m/s", "COLL  %"]
	var numbers := [str(_values[0]), str(_values[1]), "%03d°" % _values[2],
		"%+.1f" % (_values[3] * 0.1), str(_values[4])]
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(0, 0, 448, 336), Color("091c22"))
	draw_string(font, Vector2(18, 37), "ПОЛЁТ" if ru else "FLIGHT",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 25, Color("82d8df"))
	for i in labels.size():
		var y := 54 + i * 55
		draw_line(Vector2(18, y), Vector2(430, y), Color("31555c"), 2)
		draw_string(font, Vector2(20, y + 37), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 25, Color("9ac0bf"))
		draw_string(font, Vector2(242, y + 40), numbers[i], HORIZONTAL_ALIGNMENT_RIGHT, 184, 37, Color("d3f9bd"))
