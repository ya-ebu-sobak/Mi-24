extends VBoxContainer

# Список справа от карты. До подтверждения меняется только метка обзора.
signal preview(index: int)
signal chosen(index: int)
signal canceled

const Places = preload("res://balkans/places.gd")
const PAGE := 7
const DARK := Color("0d2835")
const PALE := Color("b9ced2")

var field := LineEdit.new()
var rows: Array[Button] = []
var previous := Button.new()
var following := Button.new()
var back := Button.new()
var results: Array[int] = []
var selected := -1
var _names: Array[Label] = []
var _other: Array[Label] = []
var _marks: Array[Label] = []
var _empty := Label.new()
var _range := Label.new()
var _query := ""

func build(ui, outline: StyleBoxFlat) -> void:
	hide()
	custom_minimum_size.x = 364
	add_theme_constant_override("separation", 8)
	add_child(ui._label("Поиск города", 28))
	field.placeholder_text = tr("Название на русском или английском")
	field.accessibility_name = tr("Поиск города")
	field.clear_button_enabled = true
	field.max_length = 96
	field.custom_minimum_size.y = 44
	field.add_theme_font_size_override("font_size", 16)
	field.add_theme_color_override("font_color", ui.PAPER)
	field.add_theme_color_override("font_placeholder_color", PALE)
	field.add_theme_color_override("caret_color", ui.SUN)
	field.add_theme_stylebox_override("normal", ui._box(ui.SEA, 6))
	var active := outline.duplicate() as StyleBoxFlat
	active.border_color = ui.TEAL
	field.add_theme_stylebox_override("focus", active)
	field.text_changed.connect(_filter)
	add_child(field)
	add_child(ui._label("↑ ↓  Выбрать     Enter  Открыть", 14, ui.TEAL))
	var area := Control.new()
	area.custom_minimum_size.y = PAGE * 52 + (PAGE - 1) * 4
	area.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(area)
	var list := VBoxContainer.new()
	area.add_child(list)
	list.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	list.add_theme_constant_override("separation", 4)
	for i in PAGE:
		var row := Button.new()
		ui._button(row, "", _choose.bind(i))
		row.toggle_mode = true
		row.custom_minimum_size.y = 52
		row.focus_entered.connect(_focus_row.bind(i))
		list.add_child(row)
		rows.append(row)
		_names.append(_caption(ui, row, 16, 5))
		_other.append(_caption(ui, row, 13, 27))
		var mark := _caption(ui, row, 22, 10)
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		mark.offset_right = -14
		mark.text = "›"
		mark.add_theme_color_override("font_color", DARK)
		_marks.append(mark)
	area.add_child(_empty)
	_empty.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.text = "Ничего не найдено. Измените запрос."
	ui._font(_empty, 16, PALE)
	var pager := HBoxContainer.new()
	add_child(pager)
	pager.add_child(ui._button(previous, "‹", _page.bind(-1)))
	_range.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_range.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_range.size_flags_horizontal = SIZE_EXPAND_FILL
	pager.add_child(ui._font(_range, 15, ui.PAPER))
	pager.add_child(ui._button(following, "›", _page.bind(1)))
	previous.accessibility_name = tr("Предыдущая страница")
	following.accessibility_name = tr("Следующая страница")
	add_child(ui._button(back, "Назад к карте  [Esc]", canceled.emit, true))
	for button: Button in rows + [previous, following, back]:
		button.focus_mode = FOCUS_ALL
		button.add_theme_stylebox_override("focus", outline)

func _caption(ui, row: Button, px: int, top: int) -> Label:
	var label := Label.new()
	label.auto_translate_mode = AUTO_TRANSLATE_MODE_DISABLED
	row.add_child(label)
	label.anchor_right = 1.0
	label.offset_left = 12
	label.offset_right = -34
	label.offset_top = top
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return ui._font(label, px, PALE)

func start() -> void:
	if not visible:
		show()
		field.text = ""
		_filter("", true)
	field.grab_focus()
	field.edit()
	field.select_all()

func _filter(query: String, force := false) -> void:
	if not visible or (not force and _query == query):
		return
	_query = query
	results = Places.search(query)
	selected = 0 if not results.is_empty() else -1
	_refresh()

func _start() -> int:
	return maxi(0, selected - selected % PAGE)

func _refresh() -> void:
	var first := _start()
	var end := mini(first + PAGE, results.size())
	var second := "ru" if TranslationServer.get_locale().begins_with("en") else "en"
	for i in PAGE:
		var n := first + i
		rows[i].visible = n < end
		if n >= end:
			continue
		var id := results[n]
		_names[i].text = Places.label(id)
		_other[i].text = Places.label(id, second)
		rows[i].accessibility_name = _names[i].text + " · " + _other[i].text
		var active := n == selected
		rows[i].set_pressed_no_signal(active)
		_marks[i].visible = active
		_names[i].add_theme_color_override("font_color", DARK if active else Color("f4f7f5"))
		_other[i].add_theme_color_override("font_color", Color("244659") if active else PALE)
	_empty.visible = results.is_empty()
	previous.disabled = first == 0
	following.disabled = end == results.size()
	previous.focus_mode = FOCUS_NONE if previous.disabled else FOCUS_ALL
	following.focus_mode = FOCUS_NONE if following.disabled else FOCUS_ALL
	_range.text = "%d–%d  /  %d" % [first + 1, end, results.size()] if selected >= 0 else ""
	preview.emit(results[selected] if selected >= 0 else -1)

func _focus_row(slot: int) -> void:
	var n := _start() + slot
	if n < results.size() and selected != n:
		selected = n
		_refresh()

func _move(step: int) -> void:
	if results.is_empty():
		return
	selected = posmod(selected + step, results.size())
	_refresh()
	if not field.has_focus():
		rows[selected % PAGE].grab_focus()

func _page(step: int) -> void:
	if results.is_empty():
		return
	var next := clampi(_start() + step * PAGE, 0, results.size() - 1)
	if next - next % PAGE == _start():
		return
	selected = next
	_refresh()
	if not field.has_focus():
		rows[selected % PAGE].grab_focus()

func _choose(slot: int) -> void:
	var n := _start() + slot
	if n < results.size():
		chosen.emit(results[n])

# Буквы, цифры, выделение и вставку получает штатное поле ввода.
func handle(event: InputEvent) -> bool:
	# Текст уже изменился, а сигнал LineEdit может прийти в конце кадра.
	if event.is_pressed() and field.text != _query:
		_filter(field.text)
	if event is InputEventJoypadButton and event.pressed:
		if event.is_action_pressed(&"ui_cancel"):
			canceled.emit()
		elif event.is_action_pressed(&"ui_accept") and field.has_focus():
			if selected >= 0:
				chosen.emit(results[selected])
		elif event.is_action_pressed(&"ui_up"):
			_move(-1)
		elif event.is_action_pressed(&"ui_down"):
			_move(1)
		elif event.is_action_pressed(&"ui_left"):
			_page(-1)
		elif event.is_action_pressed(&"ui_right"):
			_page(1)
		else:
			return false
		return true
	if event is InputEventMouseButton and event.pressed and get_global_rect().has_point(event.position):
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_page(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			return true
	if not event is InputEventKey or not event.pressed:
		return false
	var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
	match key:
		KEY_ESCAPE:
			if not event.echo:
				canceled.emit()
		KEY_UP: _move(-1)
		KEY_DOWN: _move(1)
		KEY_PAGEUP: _page(-1)
		KEY_PAGEDOWN: _page(1)
		KEY_ENTER, KEY_KP_ENTER:
			if not field.has_focus():
				return false
			if not event.echo and selected >= 0:
				chosen.emit(results[selected])
		_: return false
	return true
