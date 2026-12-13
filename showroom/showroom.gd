extends TextureRect

# Окно осмотра живёт в главном меню. Свои мир, камера и свет подгружаются
# только при открытии. Во время осмотра не меняем игровую машину или настройки.
signal closed
const Controls = preload("res://showroom/controls.gd")
const Viewer = preload("res://showroom/viewer.gd")
var viewer: Viewer
var stage: SubViewport
var ui: Controls
var _message := Label.new()
var _back := Button.new()
var _bar := ProgressBar.new()
var _pending := ""
var _requested := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hide()
	add_child(_message)
	_message.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.add_theme_font_size_override("font_size", 22)
	_message.mouse_filter = MOUSE_FILTER_IGNORE
	_message.add_theme_color_override("font_color", Color("edf3f5"))
	add_child(_bar)
	_bar.set_anchors_preset(PRESET_CENTER)
	_bar.offset_left = -175
	_bar.offset_right = 175
	_bar.offset_top = 33
	_bar.offset_bottom = 38
	_bar.show_percentage = false
	_bar.max_value = 1.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("ffd387")
	_bar.add_theme_stylebox_override("fill", fill)
	var ground := StyleBoxFlat.new()
	ground.bg_color = Color("334656")
	_bar.add_theme_stylebox_override("background", ground)
	_bar.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_back)
	_back.text = "В меню  [Esc]"
	_back.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
	_back.offset_left = -215
	_back.offset_right = -24
	_back.offset_top = 22
	_back.offset_bottom = 70
	_back.pressed.connect(close)
	get_viewport().size_changed.connect(_resize)
	set_process(false)

func open(path: String) -> void:
	if visible:
		return
	show()
	_message.show()
	_back.show()
	_message.text = "Загрузка модели…"
	_bar.value = 0.0
	_bar.show()
	# Если при загрузке закрыли окно и тут же выбрали другую модель, сначала
	# отпускаем старый запрос. Два комплекта текстур в памяти не нужны.
	_requested = path
	if _pending.is_empty():
		_load_model(path)

func _load_model(path: String) -> void:
	if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
		_bar.hide()
		_message.text = "Не удалось открыть модель"
		return
	_pending = path
	set_process(true)

func _process(_dt: float) -> void:
	var progress := []
	if ResourceLoader.load_threaded_get_status(_pending, progress) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if visible and _requested == _pending and not progress.is_empty():
			_bar.value = maxf(_bar.value, progress[0])
		return
	set_process(false)
	# После быстрого Esc забираем результат и освобождаем ресурсы без создания сцены.
	var finished := _pending
	_pending = ""
	if not visible or finished != _requested:
		ResourceLoader.load_threaded_get(finished)
		if visible:
			_load_model(_requested)
		return
	_bar.hide()
	var scene := ResourceLoader.load_threaded_get(finished) as PackedScene
	if not scene:
		_message.text = "Не удалось открыть модель"
		return
	_message.hide()
	_back.hide()
	stage = SubViewport.new()
	stage.world_3d = World3D.new()
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	stage.msaa_3d = get_viewport().msaa_3d
	stage.scaling_3d_scale = get_viewport().scaling_3d_scale
	add_child(stage)
	_resize()
	texture = stage.get_texture()
	viewer = scene.instantiate()
	ui = Controls.new()
	ui.exterior_only = viewer.exterior_only
	add_child(ui)
	ui.back.pressed.connect(close)
	viewer.ui = ui
	stage.add_child(viewer)

func _resize() -> void:
	if stage:
		# Интерфейс рисуется независимо. Для модели берём реальный размер окна.
		stage.size = get_window().size.maxi(2)
		stage.render_target_update_mode = SubViewport.UPDATE_ONCE

func close() -> void:
	if not visible:
		return
	hide()
	texture = null
	if stage:
		stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
		stage.queue_free()
		stage = null
		viewer = null
		ui.hide()
		ui.queue_free()
		ui = null
	closed.emit()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:
		return
	if event.pressed and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE) and not event.echo:
		close()
	elif viewer:
		viewer.handle(event)
	get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if viewer and event is InputEventMouse:
		viewer.handle(event)
		accept_event()

func _exit_tree() -> void:
	# Если закрыли игру в процессе загрузки, завершаем запрос до выгрузки скриптов.
	if not _pending.is_empty():
		ResourceLoader.load_threaded_get(_pending)
		_pending = ""
