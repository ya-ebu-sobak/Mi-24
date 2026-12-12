extends Control

# Пробный экран. Читаем только общие данные полёта, симуляцию не меняем.
var _next_ms := 0
var _values := PackedInt32Array()

const Terrain = preload("res://terrain.gd")
const Chart = preload("res://map.gd")
const CENTER := Vector2(224, 168)
const SPANS := [Terrain.SIZE, Terrain.SIZE / 2, Terrain.SIZE / 4]
var map_open := false
var zoom_index := 0
var _chart: ImageTexture
var _position := Vector2.ZERO
var _heading := 0
var _zoom_hint := true
var _locale := ""

func reset_page() -> void:
	map_open = false
	zoom_index = 0
	_chart = null
	_next_ms = 0
	_values.clear()

func toggle_page() -> void:
	map_open = not map_open
	_values.clear()
	_next_ms = 0

func zoom_map() -> void:
	zoom_index = (zoom_index + 1) % SPANS.size()
	_values.clear()
	_next_ms = 0

# При переносе карты масштаб может измениться даже при том же положении и курсе.
func set_map_state(zoom: int, chart: ImageTexture) -> void:
	if map_open:
		_next_ms = 0
		if zoom_index != zoom or _chart != chart:
			_values.clear()
	zoom_index = zoom
	_chart = chart

func refresh(hud, location := Vector2.ZERO) -> void:
	var now := Time.get_ticks_msec()
	if now < _next_ms:
		return
	_next_ms = now + 100
	var heading := roundi(hud.hdg) % 360
	var values: PackedInt32Array
	var locale := TranslationServer.get_locale()
	if map_open:
		if _chart == null:
			if Terrain._hgrid.size() != (Terrain.GRID_N + 1) * (Terrain.GRID_N + 1):
				return
			_build_chart()
		_position = location
		_heading = heading
		var pixel := location * (size.y / float(SPANS[zoom_index]))
		# При переназначении F7 подсказка меняется даже на стоянке.
		_zoom_hint = hud.main_ref == null or hud.main_ref.roles.bindings.keys.find_key(KEY_F7) == null
		values = PackedInt32Array([roundi(pixel.x), roundi(pixel.y), _heading, int(_zoom_hint)])
	else:
		values = PackedInt32Array([roundi(hud.speed), roundi(hud.alt), heading,
			roundi(hud.vs * 10), roundi(hud.col * 100)])
	if values == _values and locale == _locale:
		return
	_locale = locale
	_values = values
	queue_redraw()
	(get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE

func _draw() -> void:
	if _values.is_empty():
		return
	var ru := TranslationServer.get_locale().begins_with("ru")
	if map_open:
		_draw_chart(ru)
		return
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

# Цвета берём с карты кампании, высоты — из готовой сетки всего мира.
func _build_chart() -> void:
	var n := Terrain.GRID_N
	var side := n / 2 + 1
	var img := Image.create_empty(side, side, false, Image.FORMAT_RGB8)
	var heights := Terrain._hgrid
	for x in side:
		var row := x * 2 * (n + 1)
		for z in side:
			img.set_pixel(x, z, Chart._land_col(heights[row + 2 * z]))
	_chart = ImageTexture.create_from_image(img)

func _draw_chart(ru: bool) -> void:
	var scale_px := size.y / float(SPANS[zoom_index])
	var origin := CENTER - _position * scale_px
	# Крайние отсчёты сетки попадают в центры крайних пикселей.
	var extent := Vector2.ONE * Terrain.SIZE * scale_px * _chart.get_width() / (_chart.get_width() - 1)
	draw_rect(Rect2(Vector2.ZERO, size), Color("1e3a4a"))
	draw_texture_rect(_chart, Rect2(origin - extent / 2, extent), false)
	draw_set_transform(origin, 0, Vector2.ONE * scale_px)
	for road in Terrain.roads():
		draw_polyline(road, Color("d6c6a2"), 1.4 / scale_px)
	draw_set_transform(CENTER, deg_to_rad(_heading))
	var arrow := PackedVector2Array([Vector2(0, -18), Vector2(12, 14), Vector2(0, 8), Vector2(-12, 14)])
	draw_colored_polygon(arrow, Color("ffd460"))
	arrow.append(arrow[0])
	draw_polyline(arrow, Color("111923"), 2.5, true)
	draw_set_transform(Vector2.ZERO)
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(0, 0, 448, 39), Color("091c22"))
	draw_string(font, Vector2(12, 28), "КАРТА   ↑ С" if ru else "MAP   ↑ N", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("82d8df"))
	draw_string(font, Vector2(345, 29), "%03d°" % _heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color("d3f9bd"))
	draw_rect(Rect2(0, 292, 448, 44), Color("091c22"))
	draw_line(Vector2(14, 314), Vector2(98, 314), Color.WHITE, 3)
	for x in [14, 98]:
		draw_line(Vector2(x,308), Vector2(x,320), Color.WHITE, 3)
	var km := float(SPANS[zoom_index]) / 4000.0
	draw_string(font, Vector2(110, 321), str(km).trim_suffix(".0") + (" км" if ru else " km"), HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
	if _zoom_hint:
		draw_string(font, Vector2(265, 321), "F7  МАСШТАБ" if ru else "F7  ZOOM", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("82d8df"))
