extends Node3D

enum Mode { NEAR, FAR, AUTO }
const ENTER_FAR := 36.0
const RETURN_NEAR := 30.0
const START_DISTANCE := 13.1
const START_ANGLE := Vector2(0.82, 0.25)
const FOCUS := Vector3(0, 1.57, 0)
const INK := Color("172833")
const AMBER := Color("ffb451")
const PAPER := Color("f6f6f2")

var mode := Mode.AUTO
var distance := START_DISTANCE
var angle := START_ANGLE
var english := false
@onready var overlay: Node2D = $Overlay

func _ready() -> void:
	overlay.draw.connect(_draw_overlay)
	get_viewport().size_changed.connect(overlay.queue_redraw)
	_update_view()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		match key:
			KEY_1, KEY_KP_1: mode = Mode.NEAR
			KEY_2, KEY_KP_2: mode = Mode.FAR
			KEY_3, KEY_KP_3: mode = Mode.AUTO
			KEY_R:
				angle = START_ANGLE
				distance = START_DISTANCE
			KEY_H: overlay.visible = not overlay.visible
			KEY_L: english = not english
			KEY_ESCAPE: get_tree().quit()
			_: return
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		angle.x += event.relative.x * 0.008
		angle.y = clampf(angle.y + event.relative.y * 0.008, -0.08, 1.47)
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if not overlay.visible:
					return
				for i in 3:
					if _tab(i).has_point(event.position):
						mode = i as Mode
						break
			MOUSE_BUTTON_WHEEL_UP: distance = maxf(5.5, distance / 1.12)
			MOUSE_BUTTON_WHEEL_DOWN: distance = minf(80.0, distance * 1.12)
			_: return
	else:
		return
	_update_view()

func _update_view() -> void:
	# В промежутке между порогами сохраняем уже видимую модель.
	var use_far := mode == Mode.FAR
	if mode == Mode.AUTO:
		use_far = distance >= ENTER_FAR or ($Far.visible and distance > RETURN_NEAR)
	$Near.visible = not use_far
	$Far.visible = use_far
	var offset := Vector3.FORWARD.rotated(Vector3.RIGHT, angle.y).rotated(Vector3.UP, -angle.x)
	$Camera.position = FOCUS + offset * distance
	$Camera.position.y = maxf(0.25, $Camera.position.y)
	$Camera.look_at(FOCUS)
	overlay.queue_redraw()

func _tab(i: int) -> Rect2:
	return Rect2(get_viewport().get_visible_rect().size.x - 412 + 127 * i, 30, 125, 42)

func _caption(x: float, y: float, label: String, px: int, color: Color) -> void:
	overlay.draw_string(ThemeDB.fallback_font, Vector2(x, y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)

func _draw_overlay() -> void:
	var size := get_viewport().get_visible_rect().size
	var x := size.x - 412.0
	overlay.draw_rect(Rect2(32, 30, 322, 78), PAPER)
	overlay.draw_rect(Rect2(32, 30, 6, 78), AMBER)
	overlay.draw_rect(Rect2(x, 72, 379, 36), PAPER)
	_caption(51, 64, "Box truck" if english else "Грузовой фургон", 28, INK)
	_caption(52, 94, "1980s   /   6.90 m" if english else "1980-е   /   6,90 м", 18, INK)
	var labels := ["Near", "Far", "Auto"] if english else ["Ближний", "Дальний", "Авто"]
	for i in 3:
		overlay.draw_rect(_tab(i), AMBER if mode == i else INK)
		_caption(x + 16 + 127 * i, 58, "%d   %s" % [i + 1, labels[i]], 17, INK if mode == i else PAPER)
	var detail := "244" if $Far.visible else "8 682"
	var active: String = labels[1 if $Far.visible else 0]
	var status := "%s  ·  %.1f m  ·  %s triangles" % [active, distance, detail]
	if not english:
		status = "%s  ·  %s м  ·  %s треугольников" % [active, ("%.1f" % distance).replace(".", ","), detail]
	_caption(x + 12, 96, status, 16, INK)
	var y := size.y - 72.0
	overlay.draw_rect(Rect2(size.x * 0.5 - 471, y, 942, 48), INK)
	var hints := ["Drag to rotate", "Wheel to zoom", "Reset view", "Hide", "Русский"] if english else ["Поворот", "Масштаб", "Сбросить вид", "Скрыть", "English"]
	var keys := ["LMB", "Scroll", "R", "H", "L"] if english else ["ЛКМ", "Колесо", "R", "H", "L"]
	var left := size.x * 0.5 - 445
	for i in 5:
		_caption(left, y + 30, keys[i], 17, AMBER)
		_caption(left + [56, 76, 27, 27, 25][i], y + 30, hints[i], 17, PAPER)
		left += [209, 233, 202, 146, 0][i]
