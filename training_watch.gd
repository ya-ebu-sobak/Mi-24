extends CanvasLayer

# Просмотр рейса в уже загруженном мире. Локальные часы
# можно крутить в обе стороны. Состояние кампании остаётся за пределами сцены.
signal closed
signal activity_changed
const Terrain = preload("res://terrain.gd")
const GameClock = preload("res://game_clock.gd")
const Route = preload("res://training_route.gd")
const Traffic = preload("res://training_traffic.gd")
const RATES := [1, 4, 12]
const SHOTS := [Vector2(48, 14), Vector2(100, 6), Vector2(154, 20), Vector2(-26, 48)]
const INK := Color("101f2bf2")
const WHITE := Color("f1f7f7")
const MUTED := Color("bccfd7")
var camera := Camera3D.new()
var aircraft: Traffic
var _duration := float(Route.FLIGHT)
var _end_time: Label
var _return_button: Button
var pilot := 0
var flight: Dictionary
var seconds := 0.0
var playing := true
var _speed := 0
var _shot := 0
var _angle: Vector2 = SHOTS[0]
var _distance := 16.0
var _world
var _menu
var _previous: Camera3D
var _hidden: Array[Node3D] = []
var _overlay := Control.new()
var _loading := ColorRect.new()
var _seek := HSlider.new()
var _stamp: Label
var _stats: Label
var _play: Button
var _shot_button: Button
var _last_focus: Control
var _rate: Button
var _drag := false
var _closing := false

func open(index: int, menu, world, previous: Camera3D, hidden: Array) -> void:
	layer = 20
	_menu = menu
	_world = world
	_world.begin_preview()
	_previous = previous
	pilot = index
	for node: Node3D in hidden:
		if node != null and node.visible:
			_hidden.append(node)
			node.hide()
	_menu._ff_reset()
	_menu.hide()
	_setup_trip()
	camera.fov = 37.0
	camera.near = 0.25
	camera.far = 22000.0
	add_child(camera)
	camera.make_current()
	_build(menu.training.COLORS[index])
	_draw_flight()
	_menu.visibility_changed.connect(_menu_changed)
	activity_changed.emit()

func _setup_trip() -> void:
	_return_button = _menu.training._cards[pilot].watch
	flight = Route.flight_at(pilot, _menu.plan_map.state.get("war_clock", 0.0))
	seconds = flight.seconds
	aircraft = Traffic.new()
	add_child(aircraft)

func _menu_changed() -> void:
	if _menu.visible and not _closing:
		close()

func close() -> void:
	if _closing:
		return
	_closing = true
	set_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	_previous.make_current()
	_world.end_preview()
	for node in _hidden:
		if is_instance_valid(node):
			node.show()
	if aircraft:
		aircraft.hide()
	hide()
	_menu.show()
	if _menu.training and _menu.plan_open and is_instance_valid(_return_button):
		_return_button.grab_focus()
	closed.emit()
	queue_free()

func _frame(color: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(8)
	style.bg_color = color
	style.set_content_margin_all(margin)
	return style

func _label(parent: Node, title: String, size_pt: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", size_pt)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label

func _button(parent: Node, title: String, width: int, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(width, 36)
	for key in ["normal", "hover", "pressed"]:
		button.add_theme_stylebox_override(key, _frame({"normal": Color("294354"), "hover": Color("3b586b"), "pressed": Color("1c303e")}[key], 6))
	button.add_theme_font_size_override("font_size", 15)
	button.add_theme_color_override("font_color", WHITE)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _panel(preset: Control.LayoutPreset, offsets: Vector4) -> PanelContainer:
	var panel := PanelContainer.new()
	_overlay.add_child(panel)
	panel.set_anchors_and_offsets_preset(preset)
	panel.offset_left = offsets.x
	panel.offset_top = offsets.y
	panel.offset_right = offsets.z
	panel.offset_bottom = offsets.w
	panel.add_theme_stylebox_override("panel", _frame(INK, 14))
	return panel

func _build_header(tint: Color) -> void:
	var top := _panel(Control.PRESET_TOP_LEFT, Vector4(26, 24, 360, 116))
	var title := VBoxContainer.new()
	top.add_child(title)
	_label(title, tr("Ветер-07") + "   /   " + tr(Route.PILOTS[pilot]), 16, tint)
	_label(title, tr(Route.FIELDS[flight.start]) + "  →  " + tr(Route.FIELDS[flight.end]), 23, WHITE)
	_stats = _label(title, "", 14, MUTED)

func _build(tint: Color) -> void:
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_header(tint)
	var back := _panel(Control.PRESET_TOP_RIGHT, Vector4(-294, 24, -26, 88))
	_button(back, "К планированию  [Esc]", 226, close)
	var panel := _panel(Control.PRESET_BOTTOM_WIDE, Vector4(26, -131, -26, -24))
	var controls := VBoxContainer.new()
	controls.add_theme_constant_override("separation", 10)
	panel.add_child(controls)
	var header := HBoxContainer.new()
	controls.add_child(header)
	_label(header, "Просмотр  ·  Кампания на паузе", 15, tint).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(header, "Мышь — обзор  ·  Колесо — масштаб  ·  H — скрыть панель", 14, MUTED)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	controls.add_child(row)
	_play = _button(row, "Пауза", 120, _toggle_play)
	_rate = _button(row, "×1", 66, _cycle_rate)
	_stamp = _label(row, "", 16, WHITE)
	_stamp.custom_minimum_size.x = 52
	_seek.min_value = 0
	_seek.max_value = _duration
	_seek.step = 0.01
	_seek.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seek.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_seek.accessibility_name = tr("Время рейса")
	_seek.value_changed.connect(_scrub)
	_seek.drag_started.connect(func(): _drag = true)
	_seek.drag_ended.connect(func(_changed): _drag = false)
	row.add_child(_seek)
	_end_time = _label(row, _time(_duration), 16, MUTED)
	_shot_button = _button(row, "Сменить ракурс", 166, _cycle_shot)
	add_child(_loading)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading.color = Color("101f2b")
	var caption := _label(_loading, "Загрузка рельефа…", 20, tint)
	caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

func _time(t: float) -> String:
	return "%02d:%02d" % [int(t) / 60, int(t) % 60]

func _cycle_shot() -> void:
	_shot = (_shot + 1) % SHOTS.size()
	_frame_shot()
	_draw_flight()

func _frame_shot() -> void:
	_angle = SHOTS[_shot]
	_distance = 16.0

func _cycle_rate() -> void:
	_speed = (_speed + 1) % RATES.size()
	_rate.text = "×%d" % RATES[_speed]

func _toggle_play() -> void:
	if seconds >= _duration:
		seconds = 0.0
		playing = true
	else:
		playing = not playing
	_draw_flight()

func _scrub(t: float) -> void:
	seconds = clampf(t, 0.0, _duration)
	_draw_flight()

func _draw_flight() -> void:
	var t := seconds / _duration
	var pose := Route.pose(pilot, flight.start, flight.end, t)
	aircraft.display(pilot, pose, seconds, true)
	var axis := -pose.basis.x
	var target := pose.origin - axis * 0.8 + Vector3.UP * 1.42
	var flat := Vector3(axis.x, 0.0, axis.z).normalized().rotated(Vector3.UP, deg_to_rad(_angle.x))
	var tilt := deg_to_rad(_angle.y)
	camera.global_position = target + (flat * cos(tilt) + Vector3.UP * sin(tilt)) * _distance
	var p := camera.global_position
	p.y = maxf(p.y, Terrain.surface(p.x, p.z) + 4.0)
	camera.global_position = p
	camera.look_at(target)
	_stats.text = tr("Высота %d м  ·  Рейс %d%%") % [roundi(pose.origin.y), floori(100.0 * t)]
	_update_controls(p)

func _update_controls(p: Vector3) -> void:
	_world.stream(Vector2(p.x, p.z))
	_loading.visible = not _world.has_view_ground()
	_seek.set_value_no_signal(seconds)
	_stamp.text = _time(seconds)
	if seconds >= _duration:
		playing = false
	_play.text = "Сначала" if seconds >= _duration else ("Пауза" if playing else "Продолжить")
	_update_activity()

# На паузе ещё дожидаемся дальних участков. Смена ракурса и перемотка
# доступны и без _process, при переходе в другой участок они его вернут.
func _update_activity() -> void:
	var active: bool = playing or _loading.visible or _world.is_streaming()
	if is_processing() != active:
		set_process(active)
		activity_changed.emit()

func _advance_time(dt: float) -> void:
	seconds = minf(_duration, GameClock.advance(seconds, dt, RATES[_speed]))

func _process(dt: float) -> void:
	if _loading.visible:
		_loading.visible = not _world.has_view_ground()
		_update_activity()
		return
	if playing and not _drag:
		_advance_time(dt)
		_draw_flight()
	elif not playing:
		_update_activity()

func _toggle_overlay() -> void:
	if _overlay.visible:
		_last_focus = get_viewport().gui_get_focus_owner()
		_overlay.hide()
	else:
		_overlay.show()
		if is_instance_valid(_last_focus) and _overlay.is_ancestor_of(_last_focus):
			_last_focus.grab_focus()

func _input(e: InputEvent) -> void:
	if not e is InputEventKey or not e.pressed or e.echo or e.alt_pressed or e.ctrl_pressed or e.meta_pressed:
		return
	match e.keycode:
		KEY_ESCAPE:
			close()
		KEY_SPACE:
			_toggle_play()
		KEY_TAB:
			if not _overlay.visible or get_viewport().gui_get_focus_owner():
				return
			(_shot_button if e.shift_pressed else _play).grab_focus()
		KEY_H:
			_toggle_overlay()
		KEY_LEFT, KEY_RIGHT:
			_scrub(seconds + (10.0 if e.keycode == KEY_RIGHT else -10.0))
		_:
			if e.physical_keycode != KEY_H:
				return
			_toggle_overlay()
	get_viewport().set_input_as_handled()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and not _drag:
		_angle.x -= e.relative.x * 0.28
		_angle.y = clampf(_angle.y + e.relative.y * 0.22, -32.0, 75.0)
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_distance = clampf(_distance * (0.9 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.11), 10.0, 55.0)
	else:
		return
	_draw_flight()
	get_viewport().set_input_as_handled()
