extends TextureRect

# Обзор региона из меню. Данные, камера и мир живут только в этом окне.
signal closed
signal activity_changed
const Relief = preload("res://balkans/relief.gd")
const Elevation = preload("res://balkans/elevation.gd")
const Stream = preload("res://balkans/stream.gd")
const Finishes = preload("res://balkans/finishes.gd")
const Journey = preload("res://balkans/journey.gd")
const Interface = preload("res://balkans/panel.gd")

enum Mode { LOADING, BUILDING, VIEW, MAP, ERROR, CLOSED }
var mode := Mode.LOADING
# Географический справочник хранит только собственный выбор на время просмотра.
var planning := false
var _pin := Vector2.ZERO
var _bearing := 0.0
var _stop := 0
var _city := -1
var _new_detail := false
var stage: SubViewport
var terrain: Stream
var camera: Camera3D
var path: Journey
var ui := Interface.new()
var low := false
var flying := false
var _grid := Elevation.new()
var _reader := Thread.new()
var _cancel := Semaphore.new()
var _keys := {}
var _drag := false
var _rebuild := false
var _panels_timer := 0.0
var _completed: Semaphore
var _bands := 0
var _start := 0.0
var _settling := false
var _elapsed := 0.0
var _clearance := 0.0

func _ready() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	ui.planning = planning
	add_child(ui)
	ui.back.connect(go_back)
	ui.atlas.connect(toggle_map)
	ui.quality.connect(_change_detail)
	ui.travel.connect(_toggle_cruise)
	ui.visit.connect(visit)
	ui.picked.connect(pick)
	low = get_viewport().scaling_3d_scale < 0.80
	get_viewport().size_changed.connect(_resize)
	get_window().focus_exited.connect(_blur)
	visibility_changed.connect(_hidden)
	if planning:
		_mark_stop(0)
		_show_places()
	else:
		_read()

func _read() -> void:
	mode = Mode.LOADING
	ui.wait_for("Открываем рельеф…", 0.0)
	# Можно вернуться на карту ещё до конца чтения и выбрать другое место.
	if not _reader.is_started():
		_bands = 0
		_completed = Semaphore.new()
		if _reader.start(Relief.load_grid.bind(_cancel, _completed)) != OK:
			_failed()
			return
	_active(true)

func _mark_stop(index: int) -> void:
	_stop = posmod(index, Journey.STOPS.size())
	var item: Array = Journey.STOPS[_stop]
	_pin = Vector2(item[1], item[2])
	_bearing = item[4]
	_city = -1

func _show_places() -> void:
	_blur()
	mode = Mode.MAP
	ui.show_places(_pin, _bearing, _stop, _city, low)
	_active(false)

func _place_pin() -> void:
	if _stop >= 0:
		path.visit(_stop)
	else:
		path.heading = _bearing
		path.pick(_pin)

func _explore() -> void:
	if not path:
		_read()
		return
	_place_pin()
	if _new_detail:
		_create_terrain()
	else:
		_jump()

func go_back() -> void:
	if planning and mode not in [Mode.MAP, Mode.CLOSED]:
		_show_places()
	elif not planning and mode == Mode.MAP:
		toggle_map()
	else:
		close()

func _hidden() -> void:
	if not is_visible_in_tree() and mode != Mode.CLOSED:
		close()

# Пока карта или готовый пейзаж неподвижны, главное окно тоже может
# отдыхать. Загрузку и движение камеры не ограничиваем частотой меню.
func _active(enabled: bool) -> void:
	if is_processing() == enabled:
		return
	set_process(enabled)
	activity_changed.emit()

func _failed() -> void:
	mode = Mode.ERROR
	ui.wait_for("Не удалось загрузить рельеф", -1.0)
	_active(false)

func _make_world() -> void:
	var bytes: PackedByteArray = _reader.wait_to_finish()
	if not _grid.set_grid(Relief.BOUNDS, Relief.WIDTH, Relief.HEIGHT, bytes):
		_failed()
		return
	stage = SubViewport.new()
	stage.world_3d = World3D.new()
	stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	stage.gui_disable_input = true
	add_child(stage)
	camera = Camera3D.new()
	camera.fov = 58.0
	camera.near = 2.0
	stage.add_child(camera)
	camera.current = true
	path = Journey.new(_grid)
	if planning:
		_place_pin()
	_resize()
	texture = stage.get_texture()
	_create_terrain()

func _create_terrain() -> void:
	if terrain:
		terrain.free()
	terrain = Stream.new()
	Finishes.apply(camera, terrain, low)
	stage.add_child(terrain)
	if not terrain.setup(_grid, low):
		_new_detail = true
		_failed()
		return
	_new_detail = false
	camera.far = terrain.radius_m()
	stage.msaa_3d = Viewport.MSAA_DISABLED if low else get_viewport().msaa_3d
	stage.scaling_3d_scale = minf(get_viewport().scaling_3d_scale, 0.75) if low else get_viewport().scaling_3d_scale
	_jump()

func _resize() -> void:
	if stage:
		stage.size = get_window().size.maxi(2)
		if mode == Mode.VIEW:
			stage.render_target_update_mode = SubViewport.UPDATE_ONCE

func _change_detail() -> void:
	if mode == Mode.MAP:
		low = not low
		if planning:
			_new_detail = true
			ui.set_quality(low)
		else:
			_create_terrain()

func _jump() -> void:
	_blur()
	_start = 0.7 if mode == Mode.LOADING else 0.0
	mode = Mode.BUILDING
	ui.wait_for("Собираем пейзаж…", _start)
	terrain.move_to(path.location())
	_active(true)

func visit(index: int) -> void:
	if planning and mode == Mode.MAP:
		_mark_stop(index)
		_explore()
	elif mode in [Mode.MAP, Mode.VIEW]:
		path.visit(index)
		_jump()

func pick(point: Vector2) -> void:
	if mode == Mode.MAP and point.is_finite():
		if planning:
			if point != _pin or _stop < 0:
				_stop = -1
				_pin = point
				_city = ui.current_city()
			_explore()
		else:
			path.pick(point)
			_jump()

func toggle_map() -> void:
	if planning:
		if mode in [Mode.VIEW, Mode.MAP]:
			go_back()
		return
	if mode == Mode.VIEW:
		_blur()
		mode = Mode.MAP
		ui.show_map(path, low)
		_active(false)
	elif mode == Mode.MAP:
		mode = Mode.VIEW
		ui.show_view()
		_draw_view()
		_active(_rebuild or _settling)

func _toggle_cruise() -> void:
	if mode == Mode.VIEW:
		flying = not flying
		ui.update_view(path, flying, _clearance)
		_active(true)

func _blur() -> void:
	_keys.clear()
	flying = false
	_drag = false
	if mode == Mode.VIEW:
		ui.update_view(path, flying, _clearance)

func _process(delta: float) -> void:
	match mode:
		Mode.CLOSED:
			if not _reader.is_alive():
				if _reader.is_started():
					_reader.wait_to_finish()
				queue_free()
		Mode.LOADING:
			if _reader.is_alive():
				# Рабочий поток сообщает о каждой прочитанной и проверенной полосе.
				while _completed.try_wait():
					_bands += 1
				ui.wait_for("Открываем рельеф…", 0.7 * _bands / Relief.HASHES.size())
			else:
				_make_world()
		Mode.BUILDING:
			# При скачке ждём ближнее кольцо, чтобы не пролететь сквозь гору.
			if terrain.step(4800):
				mode = Mode.VIEW
				_rebuild = false
				_settling = false
				ui.show_view()
				_draw_view()
				_active(false)
			else:
				ui.wait_for("Собираем пейзаж…", lerpf(_start, 1.0, terrain.progress()))
		Mode.VIEW:
			_move(minf(delta, 0.1))

func _axis(plus: Key, minus: Key) -> float:
	return float(_keys.has(plus)) - float(_keys.has(minus))

func _move(dt: float) -> void:
	var spin := Vector2(_axis(KEY_RIGHT, KEY_LEFT), _axis(KEY_UP, KEY_DOWN))
	var axes := Vector2(_axis(KEY_D, KEY_A), _axis(KEY_W, KEY_S))
	var lift := _axis(KEY_E, KEY_Q)
	if flying and axes.y == 0:
		axes.y = 1
	# У предела высоты или наклона удержание клавиши не меняет вид.
	var turned := not spin.is_zero_approx() and path.turn(spin * dt * 53.0)
	var climbed := lift != 0 and path.climb(exp(lift * dt * 1.1))
	var changed := path.advance(dt, axes, _keys.has(KEY_SHIFT))
	_settling = absf(path.ground + path.height - path.altitude) > 0.0
	if not axes.is_zero_approx() and not changed and not _settling:
		flying = false
	if changed:
		terrain.move_to(path.location())
	_rebuild = not terrain.ready_for_view()
	var rebuilt := false
	if _rebuild:
		# При редких кадрах камера может обогнать подробное кольцо.
		# Обычно хватает 1,35 мс, на длинном кадре даём до 4,8 мс.
		rebuilt = terrain.step(clampi(roundi(dt * 80000.0), 1350, 4800))
		_rebuild = not rebuilt
	_panels_timer -= dt
	var moving := flying or _settling or (not _keys.is_empty() and (changed or turned or climbed))
	if changed or rebuilt or climbed or turned:
		_elapsed += dt
		_draw_view(_panels_timer <= 0.0 or not moving)
	elif not moving:
		ui.update_view(path, flying, _clearance)
	if not moving and not _rebuild:
		_active(false)

func _draw_view(update_labels := true) -> void:
	terrain.terrain_material.set_shader_parameter("wave_time", _elapsed)
	# Вдоль обрыва или при догрузке редкий треугольник может проходить
	# выше исходной сетки. Учитываем его, не меняя траекторию движения.
	var at := path.location()
	var surface := terrain.surface_height(at)
	_clearance = maxf(16.0, path.altitude - surface)
	camera.position = terrain.local_position(at, surface + _clearance)
	camera.rotation = Vector3(deg_to_rad(path.pitch), -deg_to_rad(path.heading), 0)
	# Когда камера остановлена, подложка сохраняет последний кадр без новых проходов.
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	if update_labels:
		ui.update_view(path, flying, _clearance)
		_panels_timer = 0.12

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# В пейзаже крестовина переводит фокус на кнопку карты.
	if mode == Mode.VIEW and event is InputEventJoypadButton and ui.shortcut.is_visible_in_tree() and not ui.shortcut.disabled:
		for action in [&"ui_up", &"ui_down", &"ui_left", &"ui_right"]:
			if event.is_action_pressed(action):
				ui.shortcut.grab_focus()
				get_viewport().set_input_as_handled()
				return
	if mode == Mode.MAP:
		if event is InputEventKey and event.ctrl_pressed and (event.physical_keycode == KEY_F or event.keycode == KEY_F):
			if event.pressed and not event.echo:
				ui.open_search()
			get_viewport().set_input_as_handled()
			return
		# Пока вводим название, M, цифры и пробел не меняют вид.
		if ui.finder.visible:
			if ui.finder.handle(event):
				get_viewport().set_input_as_handled()
			return
	if not event is InputEventKey:
		return
	var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
	# На карте клавиши навигации обрабатывает выбранная кнопка или сама карта.
	if mode == Mode.MAP and key in [KEY_TAB, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_HOME]:
		return
	get_viewport().set_input_as_handled()
	if event.echo:
		return
	if not event.pressed:
		# Если две клавиши гасили друг друга, оставшаяся снова двигает камеру.
		if _keys.erase(key) and not _keys.is_empty() and mode == Mode.VIEW:
			_active(true)
		return
	if key == KEY_ESCAPE:
		go_back()
	elif key == KEY_M:
		toggle_map()
	elif key >= KEY_1 and key <= KEY_8:
		visit(key - KEY_1)
	elif mode == Mode.VIEW:
		match key:
			KEY_TAB:
				if ui.shortcut.is_visible_in_tree() and not ui.shortcut.disabled:
					ui.shortcut.grab_focus()
			KEY_ENTER, KEY_KP_ENTER:
				if ui.shortcut.has_focus() and not ui.shortcut.disabled:
					toggle_map()
			KEY_SPACE: _toggle_cruise()
			KEY_H: ui.chrome.visible = not ui.chrome.visible
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_W, KEY_A, KEY_S, KEY_D, KEY_E, KEY_Q, KEY_SHIFT:
				_keys[key] = true
				if key == KEY_S:
					flying = false
					ui.update_view(path, flying, _clearance)
				_active(true)

func _gui_input(event: InputEvent) -> void:
	if mode != Mode.VIEW:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if path.climb(1.0 / 1.16 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.16):
				_draw_view()
				if not _keys.is_empty():
					_active(true)
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		_drag = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if _drag and path.turn(Vector2(-event.relative.x, event.relative.y) * 0.19):
			_draw_view()
			if not _keys.is_empty():
				_active(true)
		accept_event()

func close() -> void:
	if mode == Mode.CLOSED:
		return
	mode = Mode.CLOSED
	hide()
	texture = null
	if stage:
		# В неподвижном меню ещё один кадр освобождает буферы и текстуры рельефа.
		var parent := get_parent() as CanvasItem
		if parent and not RenderingServer.frame_post_draw.is_connected(parent.queue_redraw):
			RenderingServer.frame_post_draw.connect(parent.queue_redraw, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
		stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
		stage.queue_free()
		stage = null
		camera = null
		terrain = null
	_grid = null
	path = null
	# Esc реагирует сразу. Рабочий поток лишь заканчивает чтение, без создания сцены.
	if _reader.is_alive():
		_cancel.post()
		_active(true)
	else:
		queue_free()
	closed.emit()

func _exit_tree() -> void:
	if _reader.is_started():
		_cancel.post()
		_reader.wait_to_finish()
