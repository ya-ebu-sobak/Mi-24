extends Control

signal selected(index: int)
signal reset

const Aircraft = preload("res://aircraft.gd")
const INK := Color("11202c")
const PAPER := Color("e8eff3")
const GOLD := Color("ffd387")
const VIEWS := ["Снаружи", "Из кабины", "Приборы", "Кресло", "Фонарь"]
const EXTERIORS := ["Общий вид", "Сбоку", "Сверху", "Сзади", "Фонарь"]
const EXTRA := ["Впереди", "Панель", "Позади"]
var from_assets := false
var details: Button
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
	var tandem := exterior_only and from_assets
	var views := _bar(0.5, -50 if tandem else 0, true) as GridContainer
	var names := EXTERIORS.duplicate() if exterior_only else VIEWS.duplicate()
	if tandem:
		names.append_array(EXTRA)
	for i in names.size():
		var button := Button.new()
		_style(button)
		button.text = "%d   %s" % [i + 1, tr(names[i])]
		button.custom_minimum_size.x = 79 if tandem else 124
		if tandem:
			button.add_theme_font_size_override("font_size", 14)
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
	if from_assets:
		details = Button.new()
		_style(details)
		details.text = "Детали   [V]"
		details.toggle_mode = true
		details.button_pressed = true
		details.custom_minimum_size.x = 143
		var panel := _bar(0, 22)
		var dock := panel.get_parent() as PanelContainer
		dock.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		dock.grow_vertical = Control.GROW_DIRECTION_BEGIN
		dock.offset_top = -73
		dock.offset_bottom = -18
		panel.add_child(details)
	else:
		title.text = "  Су-30 · Эскиз  " if exterior_only else "  Су-25СМ3 · Эскиз  "
		title.add_theme_font_size_override("font_size", 17)
		var entry := Aircraft.info(Aircraft.Id.SU30 if exterior_only else Aircraft.Id.SU25)
		var path: String = entry.models[0]
		title.mouse_filter = MOUSE_FILTER_PASS
		title.tooltip_text = tr("Для исходной модели положите файл в папку игры по этому пути") + "\n" + path.trim_prefix("res://")
	if tandem:
		help.text = "Мышь   ·   Обзор       Колесо   ·   Масштаб       H   ·   Интерфейс       1–8   ·   Ракурс"
	else:
		help.text = "Мышь   ·   Обзор       Колесо   ·   Масштаб       H   ·   Интерфейс       1–5   ·   Ракурс"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	get_viewport().size_changed.connect(_fit.bind(views))
	_fit(views)

# На узких экранах оставляем подписи читаемыми. Меняем только интерфейс, без камеры.
func _fit(views: GridContainer) -> void:
	var factor := get_viewport().get_final_transform().get_scale().x
	var area := get_viewport_rect().size
	var boost := clampf(0.78 / maxf(factor, 0.01), 1.0, minf(area.x / 470, area.y / 440))
	# В широком окне одна строка не закрывает верх панели.
	if area.x >= area.y * 1.25:
		boost = minf(boost, minf(area.x / 1160, area.y / 590))
	var tandem := buttons.size() == 8
	var separate := area.x < 1155 * boost
	var panel := views.get_parent() as PanelContainer
	for button in buttons:
		button.add_theme_font_size_override("font_size", roundi((14 if tandem else 16) * boost))
		button.custom_minimum_size = Vector2(79, 38) * boost if tandem else Vector2(124, 41) * boost
	for button in [back, restore, details]:
		if button:
			button.add_theme_font_size_override("font_size", roundi(16 * boost))
			button.custom_minimum_size = Vector2(143 if button == details else 58, 41) * boost
	title.add_theme_font_size_override("font_size", roundi((21 if from_assets else 17) * boost))
	title.custom_minimum_size.y = 40 * boost
	var offset := -50.0 if tandem and not separate else 0.0
	if boost > 1.0 and not separate:
		var right := restore.get_combined_minimum_size().x + back.get_combined_minimum_size().x + 4
		offset = (title.get_combined_minimum_size().x - right) * 0.5
	var top := 46 * boost + 40 if separate else 20.0
	panel.offset_left = offset
	panel.offset_right = offset
	panel.offset_top = top
	panel.offset_bottom = top
	views.columns = ceili(buttons.size() * 0.5) if area.x < (755 if tandem else 662) * boost else buttons.size()
	var narrow := area.x < 1240 * boost
	help.add_theme_font_size_override("font_size", roundi((13 if area.x < 730 * boost else 15) * boost))
	help.offset_left = (155 * boost + 42 if details else 22) - area.x / 2 if narrow else -450
	help.offset_right = area.x / 2 - 22 if narrow else 450
	help.offset_top = -32 - 41 * boost if narrow else -58
	help.offset_bottom = -18

func highlight(index: int) -> void:
	for i in buttons.size():
		buttons[i].set_pressed_no_signal(i == index)

func _bar(x: float, dx: float, grid := false) -> Container:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.add_theme_stylebox_override("panel", _box(Color("101d29fa"), 7))
	panel.set_anchor_and_offset(SIDE_RIGHT, x, dx)
	panel.set_anchor_and_offset(SIDE_LEFT, x, dx)
	panel.offset_top = 20
	panel.offset_bottom = 20
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH if x == 0.5 else (Control.GROW_DIRECTION_BEGIN if x == 1 else Control.GROW_DIRECTION_END)
	var row: Container = GridContainer.new() if grid else HBoxContainer.new()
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
