extends VBoxContainer

# Отдельный профиль графики. Меняем только 3D, размер текста и меню прежний.
signal back

const Scenery = preload("res://scenery.gd")
const PATH := Scenery.PATH
var details := {}
const SCALES := [70, 85, 100]
const PRESETS := [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 1)]
var preset := OptionButton.new()
var scale_choice := OptionButton.new()
var smoothing := CheckBox.new()
var warning := Label.new()

static func _saved_choice(cfg: ConfigFile) -> Vector2i:
	var saved = cfg.get_value("graphics", "choice", PRESETS[1])
	if saved is Vector2i and saved.x >= 0 and saved.x < SCALES.size() and saved.y in [0, 1]:
		return saved
	return PRESETS[1]

static func _render(view: Viewport, choice: Vector2i) -> void:
	view.scaling_3d_scale = SCALES[choice.x] / 100.0
	view.msaa_3d = Viewport.MSAA_2X if choice.y else Viewport.MSAA_DISABLED

static func apply_saved(view: Viewport) -> void:
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	_render(view, _saved_choice(cfg))

func _ready() -> void:
	add_theme_constant_override("separation", 12)
	_option("Качество графики", preset, ["Низкое", "Среднее", "Высокое", "Своё"])
	_option("Разрешение 3D", scale_choice, ["70%", "85%", "100%"])
	smoothing.text = "Сглаживание краёв (MSAA ×2)"
	add_child(smoothing)
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	var note := Label.new()
	note.text = "После перезапуска игры"
	add_child(note)
	for key in Scenery.OPTIONS:
		var box := CheckBox.new()
		box.text = Scenery.OPTIONS[key][0]
		box.button_pressed = Scenery.saved(cfg, key)
		box.disabled = OS.get_cmdline_user_args().has(Scenery.OPTIONS[key][1])
		if box.disabled:
			box.focus_mode = Control.FOCUS_NONE
			box.button_pressed = false
			box.tooltip_text = "Отключено при запуске игры"
		box.toggled.connect(func(_on): _custom())
		details[key] = box
		add_child(box)
	var display := CheckBox.new()
	display.text = "Экран полёта и карты"
	var saved_display = cfg.get_value("scenery", "flight_display", false)
	display.button_pressed = saved_display is bool and saved_display
	display.toggled.connect(func(_on): _custom())
	details["flight_display"] = display
	add_child(display)
	details.panel.toggled.connect(_update_display)
	_update_display(details.panel.button_pressed)
	var hint := Label.new()
	hint.text = "Если игра тормозит, выбери «Низкое».\nРазмер текста и меню останется прежним."
	add_child(hint)
	warning.text = "Не удалось сохранить настройки графики"
	warning.hide()
	add_child(warning)
	var close := Button.new()
	close.text = "Назад"
	close.custom_minimum_size = Vector2(360, 40)
	close.pressed.connect(func(): back.emit())
	add_child(close)
	_apply(_saved_choice(cfg), false)
	preset.item_selected.connect(_choose)
	scale_choice.item_selected.connect(func(_index): _custom())
	smoothing.toggled.connect(func(_on): _custom())

func _update_display(panel_on: bool) -> void:
	var display: CheckBox = details.flight_display
	var forced := OS.get_cmdline_user_args().has("--flight-display")
	if display.has_focus() and (not panel_on or forced):
		preset.grab_focus()
	display.disabled = not panel_on or forced
	display.focus_mode = Control.FOCUS_NONE if display.disabled else Control.FOCUS_ALL
	if forced:
		display.set_pressed_no_signal(panel_on)
	if not panel_on:
		display.tooltip_text = "Сначала включите новую отделку кабины"
	elif forced:
		display.tooltip_text = "Включено при запуске игры"
	else:
		display.tooltip_text = ""

func _option(title: String, box: OptionButton, items: Array) -> void:
	var label := Label.new()
	label.text = title
	add_child(label)
	for item in items:
		box.add_item(item)
	add_child(box)

func _choose(index: int) -> void:
	if index < PRESETS.size():
		for key in Scenery.DETAIL_KEYS:
			if not details[key].disabled:
				details[key].set_pressed_no_signal(index != 0)
		_apply(PRESETS[index], true)
	else:
		scale_choice.grab_focus()

func _custom() -> void:
	_apply(Vector2i(scale_choice.selected, int(smoothing.button_pressed)), true)

func _apply(choice: Vector2i, persist: bool) -> void:
	var index := PRESETS.find(choice)
	for key in Scenery.DETAIL_KEYS:
		if not details[key].disabled and details[key].button_pressed != (index != 0):
			index = -1
			break
	preset.select(index if index >= 0 else PRESETS.size())
	scale_choice.select(choice.x)
	smoothing.set_pressed_no_signal(choice.y == 1)
	_render(get_viewport(), choice)
	if persist:
		var cfg := ConfigFile.new()
		cfg.load(PATH)
		cfg.set_value("graphics", "choice", choice)
		for key in details:
			if not details[key].disabled:
				cfg.set_value("scenery", key, details[key].button_pressed)
		warning.visible = cfg.save(PATH) != OK
