extends Node2D

# Стрелка на карте остаётся на месте камеры. Пока выбираем другую
# точку, рисуем отдельно только булавку и подпись с координатами.
const Journey = preload("res://balkans/journey.gd")
const INK := Color("0b2432")
const PAPER := Color("fff6e5")
const GOLD := Color("ffcf7d")
const STEPS := {
	KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT,
	KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN,
}

var point := Vector2.ZERO

func reset(origin: Vector2) -> void:
	point = origin
	hide()

func move_key(event: InputEventKey, bounds: Rect2) -> bool:
	var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
	if not STEPS.has(key):
		return false
	var step := 0.5 if event.shift_pressed else (0.0025 if event.ctrl_pressed else 0.0625)
	var delta: Vector2 = STEPS[key] * step
	point.y = Journey.latitude(point.y - delta.y, bounds)
	point.x = Journey.longitude(point.x + delta.x, point.y, bounds)
	show()
	return true

func _coordinates() -> String:
	return tr("%.3f° с. ш.   %.3f° в. д.") % [point.y, point.x]

func _box(label: String) -> Rect2:
	var chart := get_parent() as Control
	var font := chart.get_theme_default_font()
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 18
	var x := clampf(position.x - width * 0.5, 4, chart.size.x - width - 4) - position.x
	return Rect2(Vector2(x, 32 if position.y < 65.0 else -60).round(), Vector2(width, 28))

func obstacles() -> Array[Rect2]:
	if not visible:
		return []
	var box := _box(_coordinates())
	box.position += position
	var pin := Rect2(position + Vector2(-12, -29 if position.y >= 65.0 else -2), Vector2(24, 31))
	return [pin, box.grow(2.0)]

func _draw() -> void:
	var chart := get_parent() as Control
	var flip := position.y < 65.0
	var side := 1 if flip else -1
	var head := Vector2(0, side * 17)
	var edge := PackedVector2Array([Vector2.ZERO, head + Vector2(-9, 0), head + Vector2(9, 0)])
	draw_colored_polygon(edge, GOLD)
	draw_polyline(PackedVector2Array([edge[1], edge[0], edge[2]]), INK, 2.4, true)
	draw_circle(head, 10, GOLD, true, -1, true)
	draw_circle(head, 10, INK, false, 2.0, true)
	draw_circle(head, 4, INK, true, -1, true)
	var label := _coordinates()
	var box := _box(label)
	draw_rect(box, INK)
	draw_string(chart.get_theme_default_font(), box.position + Vector2(9, 19), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, PAPER)
