extends Control

signal selected(index: int)
signal reset

const INK := Color("11202c")
const PAPER := Color("e8eff3")
const GOLD := Color("ffd387")
const VIEWS := ["Снаружи", "Из кабины", "Приборы", "Кресло", "Фонарь"]
const EXTERIORS := ["Общий вид", "Сбоку", "Сверху", "Сзади", "Фонарь"]
var exterior_only := false
var buttons: Array[Button] = []
var back := Button.new()
var restore := Button.new()
var help := Label.new()
var title := Label.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	var top := _bar(0.0, 22)
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", GOLD)
	title.custom_minimum_size.y = 40
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(title)
	var right := _bar(1.0, -22)
	for button in [restore, back]:
		_style(button)
		right.add_child(button)
	restore.pressed.connect(func(): reset.emit())
	back.text = "В меню  [Esc]"
	var views := _bar(0.5, 0)
	for i in VIEWS.size():
		var button := Button.new()
		_style(button)
		button.custom_minimum_size.x = 124
		button.toggle_mode = true
		button.pressed.connect(selected.emit.bind(i))
		views.add_child(button)
		buttons.append(button)
	help.add_theme_font_size_override("font_size", 15)
	help.add_theme_color_override("font_color", Color.WHITE)
	help.add_theme_stylebox_override("normal", _box(Color("101d29f5"), 7))
	help.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(help)
	help.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	help.offset_left = -450
	help.offset_right = 450
	help.offset_top = -58
	help.offset_bottom = -18
	title.text = "  Су-30  " if exterior_only else "  Су-25СМ3  "
	restore.text = "R   Сброс"
	for i in VIEWS.size():
		buttons[i].text = "%d   %s" % [i + 1, tr(EXTERIORS[i] if exterior_only else VIEWS[i])]
	help.text = "Мышь   ·   Обзор       Колесо   ·   Масштаб       H   ·   Интерфейс       1–5   ·   Ракурс"

func highlight(index: int) -> void:
	for i in buttons.size():
		buttons[i].set_pressed_no_signal(i == index)

func _bar(x: float, dx: float) -> HBoxContainer:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.add_theme_stylebox_override("panel", _box(Color("101d29fa"), 7))
	panel.set_anchor_and_offset(SIDE_RIGHT, x, dx)
	panel.set_anchor_and_offset(SIDE_LEFT, x, dx)
	panel.offset_top = 20
	panel.offset_bottom = 20
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH if x == 0.5 else (Control.GROW_DIRECTION_BEGIN if x == 1 else Control.GROW_DIRECTION_END)
	var row := HBoxContainer.new()
	panel.add_child(row)
	return row

func _style(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_stylebox_override("normal", _box(Color.TRANSPARENT, 9))
	button.add_theme_stylebox_override("hover", _box(Color("324553"), 9))
	var pressed := _box(GOLD, 9)
	for state in ["pressed", "hover_pressed"]:
		button.add_theme_stylebox_override(state, pressed)
		button.add_theme_color_override("font_" + state + "_color", INK)
	button.add_theme_color_override("font_color", PAPER)
	button.custom_minimum_size.x = 58

func _box(color: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(radius)
	return box
