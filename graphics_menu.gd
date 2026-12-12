extends VBoxContainer

# Отдельный профиль графики. Меняем только 3D, размер текста и меню прежний.
signal back

const PATH := "user://graphics.cfg"
const SCALES := [70, 85, 100]
const PRESETS := [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 1)]
var preset := OptionButton.new()
var scale_choice := OptionButton.new()
var smoothing := CheckBox.new()
var warning := Label.new()

func _ready() -> void:
	add_theme_constant_override("separation", 12)
	_option("Качество графики", preset, ["Низкое", "Среднее", "Высокое", "Своё"])
	_option("Разрешение 3D", scale_choice, ["70%", "85%", "100%"])
	smoothing.text = "Сглаживание краёв (MSAA ×2)"
	add_child(smoothing)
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
	var cfg := ConfigFile.new()
	var choice := PRESETS[1]
	if cfg.load(PATH) == OK:
		var saved = cfg.get_value("graphics", "choice", choice)
		if saved is Vector2i and saved.x >= 0 and saved.x < SCALES.size() and saved.y in [0, 1]:
			choice = saved
	_apply(choice, false)
	preset.item_selected.connect(_choose)
	scale_choice.item_selected.connect(func(_index): _custom())
	smoothing.toggled.connect(func(_on): _custom())

func _option(title: String, box: OptionButton, items: Array) -> void:
	var label := Label.new()
	label.text = title
	add_child(label)
	for item in items:
		box.add_item(item)
	add_child(box)

func _choose(index: int) -> void:
	if index < PRESETS.size():
		_apply(PRESETS[index], true)
	else:
		scale_choice.grab_focus()

func _custom() -> void:
	_apply(Vector2i(scale_choice.selected, int(smoothing.button_pressed)), true)

func _apply(choice: Vector2i, persist: bool) -> void:
	var index := PRESETS.find(choice)
	preset.select(index if index >= 0 else PRESETS.size())
	scale_choice.select(choice.x)
	smoothing.set_pressed_no_signal(choice.y == 1)
	get_viewport().scaling_3d_scale = SCALES[choice.x] / 100.0
	get_viewport().msaa_3d = Viewport.MSAA_2X if choice.y else Viewport.MSAA_DISABLED
	if persist:
		var cfg := ConfigFile.new()
		cfg.set_value("graphics", "choice", choice)
		warning.visible = cfg.save(PATH) != OK
