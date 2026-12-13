extends Node3D

# Только изображение. Трафик не участвует в физике, сетевых событиях и сохранениях.
const Route = preload("res://training_route.gd")
const NEAR := "res://assets/training/wind07.glb"
const FAR := "res://assets/training/wind07_far.glb"
const RANGE := 2600.0
const DETAIL := 245.0
const MARGIN := 45.0

var close_models: Array[Node3D] = [null, null]
var far_models: Array[Node3D] = [null, null]
var _props: Array[Node3D] = [null, null]
var _last_time := -1.0
var _last_eye := Vector3.INF
var _last_look := Vector3.ZERO
var _idle := true
var _remote_time := -1.0
var _clock := -1.0

func clear() -> void:
	if _last_time < 0.0 and _clock < 0.0 and get_child_count() == 0:
		return
	for model in get_children():
		remove_child(model)
		model.queue_free()
	close_models.fill(null)
	far_models.fill(null)
	_props.fill(null)
	_idle = true
	_last_time = -1.0
	_remote_time = -1.0
	_clock = -1.0

# Сглаживаем только опубликованное хостом время. Без нового сообщения
# не уходим вперёд. При загрузке, перемотке и смене вылета нет догоняющего полёта.
func sync_time(seconds: float, dt: float) -> float:
	if _remote_time < 0.0 or seconds < _remote_time or seconds - _remote_time > 1.0:
		_clock = seconds
	_remote_time = seconds
	_clock = move_toward(_clock, seconds, dt * clampf((seconds - _clock) * 6.0, 1.0, 2.5))
	return _clock

func follow(state: Dictionary, camera: Camera3D, remote: bool, dt: float) -> void:
	if not state.has("war_clock") or not state.get("over", {}).is_empty():
		clear()
		return
	var seconds := float(state.war_clock)
	update_live(sync_time(seconds, dt) if remote else seconds, camera)

func update_live(seconds: float, eye: Camera3D) -> void:
	var position_now := eye.global_position
	var look := -eye.global_basis.z
	if _last_time >= 0.0 and seconds >= _last_time:
		if seconds == _last_time and _last_eye == position_now and _last_look == look:
			return
		# За пределами видимости проверяем часы четырежды в секунду.
		if _idle and seconds - _last_time < 0.25 and position_now.distance_squared_to(_last_eye) < 900.0 and look.dot(_last_look) > 0.999:
			return
	_last_time = seconds
	_last_eye = position_now
	_last_look = look
	_idle = true
	for i in Route.PILOTS.size():
		var flight := Route.flight_at(i, seconds)
		if not flight.flying or flight.position.distance_squared_to(Vector2(position_now.x, position_now.z)) > RANGE * RANGE:
			_hide(i)
			continue
		var t: float = flight.seconds / Route.FLIGHT
		var pos := Route.location(i, flight.start, flight.end, t)
		var d := position_now.distance_squared_to(pos)
		if d > RANGE * RANGE or (d > 100.0 and not eye.is_position_in_frustum(pos + look * 20.0)):
			_hide(i)
			continue
		_idle = false
		var radius := DETAIL + MARGIN if close_models[i] and close_models[i].visible else DETAIL
		display(i, Route.pose(i, flight.start, flight.end, t), flight.seconds, d <= radius * radius)

func _hide(i: int) -> void:
	if close_models[i]:
		close_models[i].hide()
	if far_models[i]:
		far_models[i].hide()

# Файлы грузим только при первом появлении нужной модели в кадре.
func display(i: int, pose: Transform3D, seconds: float, detailed: bool) -> void:
	var models := close_models if detailed else far_models
	var other := far_models if detailed else close_models
	if other[i]:
		other[i].hide()
	if not models[i]:
		var scene := load(NEAR if detailed else FAR) as PackedScene
		var plane := scene.instantiate() as Node3D
		for part: MeshInstance3D in plane.find_children("*", "MeshInstance3D", true, false):
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if detailed:
			_props[i] = plane.get_node("Propeller")
		models[i] = plane
		add_child(plane)
	models[i].transform = pose
	models[i].show()
	if detailed:
		_props[i].rotation.x = fmod(seconds * TAU * 5.3, TAU)
