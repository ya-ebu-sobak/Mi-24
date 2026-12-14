extends RefCounted

# Ввод живёт только на арене. Временное переключение окна отпускает кнопки.
var pad := false
var drag := Vector2.ZERO
var stick := Vector2.ZERO
var held := false
var steer := Vector2.ZERO
var action := false
var boost := false
var brake := false
var rear := false
var _keys := {}
var _buttons := {}
var _axes := Vector2.ZERO
var _mouse := false
var _tapped := false
var _device := -1

func clear() -> void:
	_keys.clear()
	_buttons.clear()
	_axes = Vector2.ZERO
	_mouse = false
	_tapped = false
	held = false
	stick = Vector2.ZERO
	_device = -1
	read()

func removed(device: int, connected: bool) -> void:
	if not connected and device == _device:
		clear()
		pad = false

func _axis(raw: float) -> float:
	return signf(raw) * clampf((absf(raw) - 0.16) / 0.84, 0.0, 1.0)

func feed(event: InputEvent) -> void:
	if event is InputEventKey:
		if event.echo:
			return
		pad = false
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		_keys[key] = event.pressed
		if key == KEY_SPACE and event.pressed:
			_tapped = true
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventJoypadMotion and event.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
			return
		if event is InputEventJoypadMotion and absf(event.axis_value) < 0.16 and _device != event.device:
			return
		if _device != event.device:
			_buttons.clear()
			_axes = Vector2.ZERO
			_device = event.device
		if event is InputEventJoypadButton:
			pad = true
			_buttons[event.button_index] = event.pressed
			if event.button_index == JOY_BUTTON_A and event.pressed:
				_tapped = true
		else:
			if absf(event.axis_value) >= 0.16:
				pad = true
			if event.axis == JOY_AXIS_LEFT_X:
				_axes.x = _axis(event.axis_value)
			else:
				_axes.y = -_axis(event.axis_value)
	elif event is InputEventMouseButton:
		pad = false
		if event.button_index == MOUSE_BUTTON_LEFT:
			held = event.pressed
			drag = event.position
			stick = Vector2.ZERO
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_mouse = event.pressed
			_tapped = _tapped or _mouse
	elif held and event is InputEventMouseMotion:
		stick = ((event.position - drag) / Vector2(60, -60)).limit_length()

func _dir(key: Key, arrow: Key, button: JoyButton) -> int:
	return int(_keys.get(key, false) or _keys.get(arrow, false) or _buttons.get(button, false))

func read() -> void:
	var x := _dir(KEY_D, KEY_RIGHT, JOY_BUTTON_DPAD_RIGHT) - _dir(KEY_A, KEY_LEFT, JOY_BUTTON_DPAD_LEFT)
	var y := _dir(KEY_W, KEY_UP, JOY_BUTTON_DPAD_UP) - _dir(KEY_S, KEY_DOWN, JOY_BUTTON_DPAD_DOWN)
	steer = (Vector2(x, y) + stick + _axes).clamp(-Vector2.ONE, Vector2.ONE)
	rear = _keys.get(KEY_C, false) or _buttons.get(JOY_BUTTON_RIGHT_SHOULDER, false)
	boost = _keys.get(KEY_SHIFT, false) or _buttons.get(JOY_BUTTON_X, false)
	brake = _keys.get(KEY_CTRL, false) or _buttons.get(JOY_BUTTON_Y, false)
	action = _tapped or _mouse or _keys.get(KEY_SPACE, false) or _buttons.get(JOY_BUTTON_A, false)
	_tapped = false
