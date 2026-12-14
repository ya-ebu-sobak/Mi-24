extends "res://training_watch.gd"

# Поездка использует те же часы, загрузку участков и выход, что и учебный полёт.
const Trip = preload("res://courier/trip.gd")
const Vehicle = preload("res://courier/vehicle.gd")
const Surface = preload("res://courier/surface.gd")
const Chart = preload("res://courier/chart.gd")
const DriveAudio = preload("res://courier/drive_audio.gd")
const Editor = preload("res://courier/editor.gd")
const CAMERAS := [Vector2(142, 14), Vector2(38, 10), Vector2(96, 5), Vector2(165, 44)]
const DISTANCES := [13.0, 12.0, 13.0, 29.0]
var trip := Trip.new()
var car := Vehicle.new()
var audio := DriveAudio.new()
var _speed_mps := 0.0
var fleet := Vehicle.Fleet.new()
var surface: Surface
var editor := Editor.new()
var mini := Chart.new()
var change: Button
var _vehicle: Label
var _stops: Label
var _moving := false
var _restore_overlay := true

func _setup_trip() -> void:
	_return_button = _menu.training.road
	surface = Surface.new(_world.road_surface)
	add_child(car)
	add_child(audio)
	trip.plan()
	_frame_shot()
	_prepare()
	# Первый показ начинается перед мостом. Новые поездки идут с нуля.
	seconds = _duration * 0.40

func _prepare() -> void:
	car.configure(fleet, trip.kind)
	_duration = ceilf(trip.route.duration)
	mini.trip = trip
	seconds = 0.0

func _build_header(tint: Color) -> void:
	var top := _panel(Control.PRESET_TOP_LEFT, Vector4(26, 24, 335, 309))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	top.add_child(column)
	_vehicle = _label(column, "", 16, tint)
	_stops = _label(column, "", 20, WHITE)
	mini.small = true
	mini.custom_minimum_size = Vector2(266, 137)
	column.add_child(mini)
	_stats = _label(column, "", 15, MUTED)
	change = _button(column, "Маршрут  [M]", 240, _edit)
	_header()

func _build(tint: Color) -> void:
	super._build(tint)
	# Схема доступна и во время подгрузки рельефа под камерой.
	add_child(editor)
	editor.build(self)
	editor.applied.connect(_apply)
	editor.cancelled.connect(_cancel)

func _header() -> void:
	_vehicle.text = tr(Trip.MODELS[trip.kind]) + "    ·    " + trip.distance_text(trip.route.length)
	_stops.text = trip.title()

func _edit() -> void:
	audio.drive(trip.kind, 0.0, _distance, false, 1, 0.0)
	_moving = playing
	playing = false
	_drag = false
	_restore_overlay = _overlay.visible
	_overlay.hide()
	editor.open(trip)
	_update_activity()

func _cancel() -> void:
	playing = _moving
	_resume_view()

func _apply(next: Trip) -> void:
	trip = next
	_prepare()
	# Сначала сбрасываем ползунок. Его старое значение может быть дальше нового финиша.
	_seek.set_value_no_signal(0.0)
	_seek.max_value = _duration
	_end_time.text = _time(_duration)
	_header()
	playing = true
	_restore_overlay = true
	_resume_view()

func _resume_view() -> void:
	editor.hide()
	_overlay.visible = _restore_overlay
	if _restore_overlay:
		change.grab_focus()
	_draw_flight()

func _frame_shot() -> void:
	_angle = CAMERAS[_shot]
	_distance = DISTANCES[_shot]

func close() -> void:
	audio.stop()
	car.hide()
	super.close()

func _process(dt: float) -> void:
	super._process(dt)
	var moving := playing and not _drag and not _loading.visible
	audio.drive(trip.kind, _speed_mps, _distance, moving, RATES[_speed], dt)

func _draw_flight() -> void:
	var sample := trip.route.sample(seconds)
	var pose := surface.fit(sample.pose, Vehicle.WHEELBASE[trip.kind], Vehicle.TRACK[trip.kind])
	car.display(pose, sample.distance)
	var ahead := -pose.basis.z
	var target := pose.origin + Vector3.UP * 1.32
	var flat := Vector3(ahead.x, 0, ahead.z).normalized().rotated(Vector3.UP, deg_to_rad(_angle.x))
	var tilt := deg_to_rad(maxf(2.0, _angle.y))
	var eye := target + (flat * cos(tilt) + Vector3.UP * sin(tilt)) * _distance
	eye.y = maxf(eye.y, Terrain.surface(eye.x, eye.z) + 1.4)
	camera.global_position = eye
	camera.look_at(target)
	mini.marker = Vector2(pose.origin.x, pose.origin.z)
	mini.queue_redraw()
	_speed_mps = sample.speed
	var speed := tr("Прибытие") if sample.arrived else tr("%d км/ч") % roundi(sample.speed * 3.6)
	_stats.text = speed + "     ·     " + trip.distance_text(sample.distance) + "    /    " + trip.distance_text(trip.route.length)
	_update_controls(eye)
	if not playing or _drag or _loading.visible:
		audio.drive(trip.kind, _speed_mps, _distance, false, 1, 0.0)

func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and not e.ctrl_pressed and not e.alt_pressed and not e.meta_pressed:
		var route_key: bool = e.keycode == KEY_M or e.physical_keycode == KEY_M
		if editor.visible and (e.keycode == KEY_ESCAPE or route_key):
			_cancel()
			get_viewport().set_input_as_handled()
			return
		if route_key:
			_edit()
			get_viewport().set_input_as_handled()
			return
	if not editor.visible:
		super._input(e)

func _unhandled_input(e: InputEvent) -> void:
	if not editor.visible:
		super._unhandled_input(e)
