extends Control

# У всех страниц свои кнопки. Пока идёт полёт, меню не обрабатывает ввод.
signal launch(settings: Dictionary)
signal lineup(blue: int, amber: int)
signal resumed
signal finished
signal replay
signal back

const SKY := Color("83c9ec")
const GOLD := Color("ffc375")
const WHITE := Color("f4f6f7")
const FAINT := Color("c2d1db")
const INK := Color("10202c")
const SLATE := Color("273d4e")
const DARK := Color("101c26ef")
const OBSERVE := "Наблюдать"

var setup := PanelContainer.new()
var pause := PanelContainer.new()
var results := PanelContainer.new()
var hosts := OptionButton.new()
var rivals := OptionButton.new()
var blue := OptionButton.new()
var amber := OptionButton.new()
var tempo := OptionButton.new()
var invulnerable := CheckButton.new()
var spectator := Button.new()
var play := Button.new()
var resume := Button.new()
var leave := Button.new()
var again := Button.new()
var change := Button.new()
var network := Button.new()
var room := preload("res://arena/room.gd").new()
var _title: Label
var _connection: Label
var _explanation: Label
var _exit := Button.new()
var _shade := ColorRect.new()
var _guide: Label
var _time: Label
var _table := GridContainer.new()
var _return := Button.new()
var _notice := ""
var _past := false

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_shade.color = Color("09141f82")
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_build_setup()
	_build_pause()
	_build_results()
	room.build(self)
	home()

func _box(color: Color, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(4)
	box.border_color = border
	box.set_border_width_all(2)
	box.content_margin_left = 13
	box.content_margin_right = 13
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box

func _window(panel: PanelContainer, width: float, left := false) -> VBoxContainer:
	var box := _box(DARK, Color("a4c7d031"))
	box.content_margin_left = 26
	box.content_margin_right = 26
	box.content_margin_top = 24
	box.content_margin_bottom = 24
	box.shadow_size = 12
	box.shadow_color = Color("05121a3d")
	panel.add_theme_stylebox_override("panel", box)
	add_child(panel)
	panel.custom_minimum_size.x = width
	panel.set_anchors_and_offsets_preset(PRESET_CENTER_LEFT if left else PRESET_CENTER, PRESET_MODE_MINSIZE)
	panel.grow_horizontal = GROW_DIRECTION_END if left else GROW_DIRECTION_BOTH
	panel.grow_vertical = GROW_DIRECTION_BOTH
	if left:
		panel.position.x = 48
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 13)
	panel.add_child(body)
	return body

func _text(parent: Control, text: String, px := 16, tint := WHITE, centered := false) -> Label:
	var line := Label.new()
	line.text = text
	line.add_theme_color_override("font_color", tint)
	line.add_theme_font_size_override("font_size", px)
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if centered:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(line)
	return line

func _style(b: Button, title: String, primary := false) -> void:
	b.text = title
	b.custom_minimum_size.y = 43
	b.size_flags_horizontal = SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 17)
	var ink := INK if primary else WHITE
	for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_stylebox_override("normal", _box(GOLD if primary else SLATE))
	b.add_theme_stylebox_override("hover", _box(Color("ffdaa3") if primary else Color("38586f")))
	b.add_theme_stylebox_override("pressed", _box(Color("e6a65b") if primary else Color("37586b")))
	b.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, WHITE if primary else SKY))

func _button(parent: Control, b: Button, title: String, action: Callable, primary := false) -> void:
	_style(b, title, primary)
	b.pressed.connect(action)
	parent.add_child(b)

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 11)
	parent.add_child(row)
	return row

func _field(parent: Control, b: OptionButton, title: String, items: Array, tint := WHITE) -> void:
	var row := _row(parent)
	var label := _text(row, title, 17, tint)
	label.custom_minimum_size.x = 180
	_style(b, "")
	row.add_child(b)
	b.accessibility_labeled_by_nodes = [b.get_path_to(label)]
	for item: String in items:
		b.add_item(item)
	b.custom_minimum_size.y = 40

func _team(parent: Control, title: String, tint: Color, count: OptionButton, model: OptionButton, style: int) -> void:
	var row := _row(parent)
	var label := _text(row, title, 17, tint)
	label.custom_minimum_size.x = 104
	for picker: OptionButton in [count, model]:
		_style(picker, "")
		picker.custom_minimum_size.y = 40
		row.add_child(picker)
		picker.accessibility_labeled_by_nodes = [picker.get_path_to(label)]
	count.accessibility_name = tr("Число пилотов")
	model.accessibility_name = tr("Тип машины")
	count.tooltip_text = count.accessibility_name
	model.tooltip_text = tr("Меняет только внешний вид машины.")
	count.size_flags_horizontal = SIZE_SHRINK_BEGIN
	count.custom_minimum_size.x = 66
	for n in 4:
		count.add_item(str(n + 1))
	count.select(1)
	for text in ["Спорт", "Классика", "Мотопланёр", "Вертолёт"]:
		model.add_item(text)
	model.select(style)
	model.item_selected.connect(_choose_style)

func _choose_style(_index: int) -> void:
	lineup.emit(blue.selected, amber.selected)

func _build_setup() -> void:
	var body := _window(setup, 428, true)
	_text(body, "Воздушная арена", 34)
	var intro := _text(body, "Три касания импульсом дают очко команде. Возврат в полёт через 2,5 секунды. Итоги при выходе.", 16, FAINT)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_team(body, "Синие", SKY, hosts, blue, 0)
	_team(body, "Янтарные", GOLD, rivals, amber, 1)
	_field(body, tempo, "Темп ботов", ["Обычный", "Высокий"])
	_style(invulnerable, "Неуязвимость игроков")
	body.add_child(invulnerable)
	_button(body, play, "Лететь за синих", _start.bind(false), true)
	var row := _row(body)
	_button(row, spectator, OBSERVE, _start.bind(true))
	_button(row, network, "По сети", open_room)
	_button(row, _exit, "Назад", back.emit)
	_text(body, "Число пилотов включает игрока.", 14, FAINT, true)

func open_room() -> void:
	setup.hide()
	room.open(hosts.selected + 1, rivals.selected + 1, invulnerable.button_pressed)

func options(observe := false) -> Dictionary:
	return {"size": hosts.selected + 1, "rivals": rivals.selected + 1, "fast": tempo.selected == 1,
		"invulnerable": invulnerable.button_pressed, "spectator": observe,
		"blue": blue.selected, "amber": amber.selected}

func _start(observe: bool) -> void:
	_past = observe
	launch.emit(options(observe))

func _build_pause() -> void:
	var body := _window(pause, 482)
	_title = _text(body, "Пауза", 31, WHITE, true)
	_connection = _text(body, "", 16, SKY, true)
	_connection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide = _text(body, "", 16, FAINT)
	_guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide.add_theme_constant_override("line_spacing", 8)
	_button(body, resume, "Продолжить", resumed.emit, true)
	_button(body, leave, "Выйти и посмотреть итог", finished.emit)

func sending(pending: bool, failed := false) -> void:
	change.disabled = pending
	_return.disabled = pending
	if pending:
		_explanation.text = "Отправляем итог полёта…"
	else:
		_explanation.text = tr("Не удалось подтвердить отправку итогов гостю.") if failed else _notice
		change.grab_focus()

func connection(value: String) -> void:
	_connection.visible = not value.is_empty()
	_connection.text = value

func open_pause(observe: bool, note := "", guest := false) -> void:
	_title.text = "Меню гостя" if guest else "Пауза"
	connection(note)
	_guide.text = "Tab или A    Сменить камеру\nR или X    Скорость от ×1 до ×8\nH    Скрыть интерфейс" if observe else \
			"WASD, стрелки, мышь или стик    Полёт\nПробел, правая кнопка мыши или A    Импульс\nShift или X    Ускорение\nCtrl или Y    Тормоз\nC    Вид назад     H    Скрыть интерфейс"
	show()
	setup.hide()
	results.hide()
	_shade.show()
	pause.show()
	resume.grab_focus()

func _build_results() -> void:
	var body := _window(results, 794)
	_text(body, "Итоги полёта", 32, WHITE, true)
	_time = _text(body, "", 21, WHITE, true)
	_explanation = _text(body, "", 15, FAINT, true)
	_explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_table.columns = 6
	_table.add_theme_constant_override("h_separation", 15)
	_table.add_theme_constant_override("v_separation", 8)
	body.add_child(_table)
	var row := _row(body)
	_button(row, again, "Ещё раз", replay.emit, true)
	_button(row, change, "Сменить условия", home)
	_button(row, _return, "В главное меню", back.emit)

func _entry(text: String, first: bool, tint: Color) -> void:
	var line := _text(_table, text, 16, tint, not first)
	line.custom_minimum_size = Vector2(150 if first else 93, 28)
	line.size_flags_horizontal = SIZE_EXPAND_FILL

func totals(stats: Dictionary, player: int, report := "") -> void:
	_notice = report
	change.disabled = false
	_return.disabled = false
	_explanation.visible = not report.is_empty()
	_explanation.text = report
	again.visible = report.is_empty()
	for label in _table.get_children():
		label.free()
	var seconds := floori(stats.time)
	_time.text = "%s   %d     ·     %02d:%02d:%02d     ·     %d   %s" % [tr("Синие"), stats.scores[0],
		floori(seconds / 3600.0), floori(seconds / 60.0) % 60, seconds % 60, stats.scores[1], tr("Янтарные")]
	for title in ["Пилот", "Очки", "Потери", "Серия", "Импульсы", "Касания"]:
		_entry(title, title == "Пилот", FAINT)
	for row in stats.slots:
		var blue: bool = row.slot < 4
		var name_tag := (tr("Синие") if blue else tr("Янтарные")) + "  %02d" % (row.slot % 4 + 1)
		if row.slot == player:
			name_tag += tr("  (вы)")
		_entry(name_tag, true, SKY if blue else GOLD)
		for stat in ["points", "losses", "best", "pulses", "touches"]:
			_entry(str(row[stat]), false, WHITE)
	setup.hide()
	pause.hide()
	_shade.show()
	results.show()
	show()
	if again.visible:
		again.grab_focus()
	else:
		change.grab_focus()

func home() -> void:
	room.hide()
	_shade.hide()
	results.hide()
	pause.hide()
	show()
	setup.show()
	if _past:
		spectator.grab_focus()
	else:
		play.grab_focus()
