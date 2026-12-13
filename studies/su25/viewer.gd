extends Node3D

# Демонстрация отделена от игры. Внешний вид и кабина используют одну систему координат.
enum View { EXTERIOR, COCKPIT, PANEL, SEAT }
const FOCUS := Vector3(0, 1.84, 0)
const EYES := {
	View.COCKPIT: Vector3(0, 2.48, -3.42),
	View.PANEL: Vector3(0.018, 2.14, -3.54),
	View.SEAT: Vector3(0, 2.487, -3.98),
}
const ANGLES := [Vector2(-40, 14), Vector2(0, -35), Vector2(1.7, -20), Vector2(0, -27)]
const FOV := [32.0, 60.0, 42.0, 67.0]

@onready var camera: Camera3D = $Camera
var view := View.EXTERIOR
var angles := Vector2.ZERO
var zoom := 1.0
var dragging := false

func _ready() -> void:
	preload("res://apron.gd").build(self)
	$Controls.selected.connect(select_view)
	$Controls.reset.connect(reset_view)
	get_viewport().size_changed.connect(_update_camera)
	reset_view()

func select_view(index: int) -> void:
	view = index as View
	reset_view()

func reset_view() -> void:
	angles = ANGLES[view]
	zoom = 1.0
	dragging = false
	$Controls.highlight(view)
	_update_camera()

func _update_camera() -> void:
	var yaw := deg_to_rad(angles.x)
	var pitch := deg_to_rad(angles.y)
	if view == View.EXTERIOR:
		var size := get_viewport().get_visible_rect().size
		var distance := 23.0 * maxf(1.0, 1.6 * size.y / maxf(size.x, 1.0))
		camera.position = FOCUS + Vector3(sin(yaw)*cos(pitch), sin(pitch), -cos(yaw)*cos(pitch)) * distance
		camera.look_at(FOCUS)
	else:
		camera.position = EYES[view]
		if view == View.SEAT:
			yaw += PI
		camera.rotation = Vector3(pitch, yaw, 0)
	camera.fov = FOV[view] / zoom

func _drag(delta: Vector2) -> void:
	if view == View.EXTERIOR:
		angles.x = wrapf(angles.x - delta.x, -180, 180)
		angles.y = clampf(angles.y + delta.y, 0, 86)
	else:
		var limit := 76.0 if view == View.COCKPIT else 32.0
		angles.x = clampf(angles.x + delta.x, -limit, limit)
		angles.y = clampf(angles.y + delta.y, -66, 26 if view == View.COCKPIT else -8)
	_update_camera()

func _zoom(closer: bool) -> void:
	zoom = clampf(zoom * (1.12 if closer else 1.0 / 1.12), 0.82, 4.0)
	_update_camera()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		# Физические клавиши работают и в русской раскладке.
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		match code:
			KEY_LEFT: _drag(Vector2(-5, 0))
			KEY_RIGHT: _drag(Vector2(5, 0))
			KEY_UP: _drag(Vector2(0, 5))
			KEY_DOWN: _drag(Vector2(0, -5))
			KEY_EQUAL, KEY_KP_ADD, KEY_PLUS: _zoom(true)
			KEY_MINUS, KEY_KP_SUBTRACT: _zoom(false)
			_ when event.echo: return
			KEY_1, KEY_KP_1: select_view(View.EXTERIOR)
			KEY_2, KEY_KP_2: select_view(View.COCKPIT)
			KEY_3, KEY_KP_3: select_view(View.PANEL)
			KEY_4, KEY_KP_4: select_view(View.SEAT)
			KEY_R: reset_view()
			KEY_L: $Controls.toggle_language()
			KEY_H: $Controls.visible = not $Controls.visible
			KEY_ESCAPE: get_tree().quit()
			_: return
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(event.button_index == MOUSE_BUTTON_WHEEL_UP)
		else:
			return
	elif event is InputEventMouseMotion and dragging:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			dragging = false
			return
		_drag(event.relative * (0.22 / zoom))
	else:
		return
	get_viewport().set_input_as_handled()
