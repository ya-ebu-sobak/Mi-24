extends Node3D

# Пролёт над Сплитом. Основная сцена запускается после выхода из обзора.
signal finished
const World = preload("res://split/world.gd")
const Terrain = preload("res://split/terrain.gd")
const START := Vector2(-4800, -3200)
const LIMIT := Terrain.SIZE * 0.5 - 8000.0
var world := World.new()
var camera := Camera3D.new()
var point := START
var running := false
var ready_to_move := false
var loaded := false
var curtain := ColorRect.new()
var status := Label.new()
var english := false
var _task := preload("res://split/elevation.gd").new()
var _thread := Thread.new()
var _percent := -1
var _leaving := false

func _ready() -> void:
	preload("res://graphics_menu.gd").apply_saved(get_viewport())
	var cfg := ConfigFile.new()
	english = cfg.load("user://language.cfg") == OK and cfg.get_value("ui", "locale", "ru") == "en"
	add_child(world)
	add_child(camera)
	camera.near = 50
	camera.far = 12500
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	camera.current = true
	curtain.color = Color("0d1927")
	add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("0d1927e8")
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	panel.add_child(status)
	_loading()

func _loading() -> void:
	running = false
	ready_to_move = false
	curtain.show()
	status.text = "Split   /   48 × 48 km     ·     Loading…" if english else "Сплит   /   48 × 48 км     ·     Загрузка…"

func start(path: String) -> void:
	if _thread.is_started() or loaded or _leaving:
		return
	_loading()
	if _thread.start(_task.prepare.bind(path), Thread.PRIORITY_LOW) != OK:
		_complete(PackedFloat32Array())

func preparing() -> bool:
	return _thread.is_started()

func poll_loading() -> void:
	if not preparing() or _leaving:
		return
	if not _thread.is_alive():
		_complete(_thread.wait_to_finish())
		return
	var progress := _task.progress()
	if progress != _percent:
		_percent = progress
		status.text = ("Split   ·   Elevation %d%%   ·   Esc   Cancel" if english
			else "Сплит   ·   Рельеф %d%%   ·   Esc   Отмена") % progress

func _exit_tree() -> void:
	if preparing():
		_task.cancel()
		_thread.wait_to_finish()

func _complete(grid: PackedFloat32Array) -> void:
	loaded = world.build(grid)
	if not loaded:
		status.text = ("Split   /   Check N43E016.hgt (uncompressed Mapzen file)     ·     Esc   Menu"
			if english else "Сплит   /   Проверьте файл N43E016.hgt из архива Mapzen     ·     Esc   Меню")
		return
	_loading()
	_move(Vector2.ZERO)

# В верхних углах при 39° видим до 7,1 км вперёд по оси камеры.
# Ограничиваем полуширину кадра до 7,8 км при запасе чанков 8 км.
func _fit_camera() -> void:
	var frame := get_viewport().get_visible_rect().size
	if frame.x > 0 and frame.y > 0:
		camera.fov = minf(39.0, rad_to_deg(2.0 * atan(1.1 * frame.y / frame.x)))

func _move(shift: Vector2) -> void:
	var edge := Vector2.ONE * LIMIT
	point = (point + shift).clamp(-edge, edge)
	world.stream(point)
	camera.position = Vector3(point.x, 2900, point.y)
	camera.look_at(Vector3(point.x, 0, point.y - 3400))

func _process(delta: float) -> void:
	poll_loading()
	if not loaded:
		return
	if not ready_to_move:
		if not world.view_ready():
			return
		curtain.hide()
		ready_to_move = true
		running = true
		_caption()
	var direction := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if direction != Vector2.ZERO and running:
		running = false
		_caption()
	if running:
		direction = Vector2.RIGHT
	if direction != Vector2.ZERO:
		_move(direction * minf(delta, 0.1) * 800.0)
		if running and point.x >= LIMIT:
			running = false
			_caption()

func _caption() -> void:
	var action := ("Pause" if running else "Resume") if english else ("Пауза" if running else "Продолжить")
	status.text = ("Split   /   48 × 48 km     ·     Arrows   Move     ·     Space   %s     ·     Home   Reset     ·     Esc   Menu"
		if english else "Сплит   /   48 × 48 км     ·     Стрелки   Полёт     ·     Пробел   %s     ·     Home   Сначала     ·     Esc   Меню") % action

func _unhandled_key_input(event: InputEvent) -> void:
	if _leaving or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_leaving = true
		_task.cancel()
		finished.emit()
	elif ready_to_move and event.keycode == KEY_SPACE:
		if not running and point.x >= LIMIT:
			_loading()
			_move(START - point)
			return
		running = not running
		_caption()
	elif ready_to_move and event.keycode == KEY_HOME:
		_loading()
		_move(START - point)
