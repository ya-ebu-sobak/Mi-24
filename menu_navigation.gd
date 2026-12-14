extends RefCounted

# При возврате в родительское меню выделяем тот же пункт. Строки
# сохранений создаются заново, поэтому для них запоминаем имя и столбец.
const PARENT := {
	"coop": "main", "ctr": "main", "camp": "main", "graphics": "main",
	"newcamp": "camp", "log": "camp", "map": "camp", "plan": "camp",
}
var page := ""
var saves: ScrollContainer
var journal: ScrollContainer
var _buttons := {}
var _slot := ""
var _column := 0
var _pad_active := false
static var _pad_users := 0
static var _pad_events := {}

# Направления уже есть в Godot. Подтверждение и отмену добавляем
# на время меню, включая выпадающие списки и диалоговые окна.
func pad_actions(enabled: bool) -> void:
	# При смене сцены две копии меню могут на время оказаться в одном дереве.
	# Раскладка общая. Освобождаем её только после закрытия последнего меню.
	if enabled == _pad_active:
		return
	_pad_active = enabled
	_pad_users += 1 if enabled else -1
	if not enabled:
		if _pad_users == 0:
			for action in _pad_events:
				if _pad_events[action] in InputMap.action_get_events(action):
					InputMap.action_erase_event(action, _pad_events[action])
			_pad_events.clear()
		return
	if _pad_users > 1:
		return
	var buttons := {&"ui_accept": JOY_BUTTON_A, &"ui_cancel": JOY_BUTTON_B, &"ui_close_dialog": JOY_BUTTON_B}
	# Сохраняем готовую раскладку, в том числе для отдельного устройства.
	for action in buttons:
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				return
	for action in buttons:
		var button := InputEventJoypadButton.new()
		button.device = -1
		button.button_index = buttons[action]
		InputMap.action_add_event(action, button)
		_pad_events[action] = button

# Стандартная обводка кнопки выходит за границы прокрутки.
# Рисуем её внутри, а пустой флажок делаем видимым на тёмной панели.
func theme() -> Theme:
	var result := Theme.new()
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.set_border_width_all(2)
	outline.set_corner_radius_all(4)
	outline.border_color = Color("9bdcd5")
	for type in ["Button", "OptionButton", "CheckBox", "CheckButton", "LineEdit"]:
		result.set_stylebox("focus", type, outline)
	var box := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	box.fill_rect(Rect2i(1, 1, 14, 14), Color("aebbbb"))
	box.fill_rect(Rect2i(3, 3, 10, 10), Color.TRANSPARENT)
	result.set_icon("unchecked", "CheckBox", ImageTexture.create_from_image(box))
	return result

# Окно использует ту же обводку фокуса, что и меню. Кнопки не сливаются
# с заголовком и текстом вопроса ни в одном из двух переводов.
func dialog_theme() -> Theme:
	var result := theme()
	var base := ThemeDB.get_default_theme()
	var frame := base.get_stylebox("embedded_border", "Window").duplicate() as StyleBoxFlat
	frame.bg_color = Color("24373b")
	frame.set_corner_radius_all(6)
	frame.shadow_color = Color(0, 0, 0, 0.52)
	frame.shadow_size = 14
	result.set_stylebox("embedded_border", "Window", frame)
	result.set_stylebox("embedded_unfocused_border", "Window", frame)
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("1b272a")
	panel.set_content_margin_all(16)
	result.set_stylebox("panel", "AcceptDialog", panel)
	result.set_constant("buttons_separation", "AcceptDialog", 12)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var button := base.get_stylebox(state, "Button").duplicate() as StyleBoxFlat
		button.content_margin_left = 14
		button.content_margin_right = 14
		button.content_margin_top = 8
		button.content_margin_bottom = 8
		button.bg_color = Color("31464a") if state == "normal" else Color("426468")
		result.set_stylebox(state, "Button", button)
	return result

func change(next: String, focus: Control, pages: Dictionary) -> void:
	if page == next:
		return
	if PARENT.get(next, "") == page and pages.has(page):
		_buttons.erase(page)
		_buttons.erase(next)
		if page == "camp" or next == "camp":
			_slot = ""
		if focus and pages[page].is_ancestor_of(focus):
			if focus.has_meta("save_name"):
				_slot = focus.get_meta("save_name")
				_column = focus.get_index()
			else:
				_buttons[page] = focus
	page = next

func enter(pages: Dictionary) -> void:
	if not pages.has(page):
		return
	var area: Control = pages[page]
	if not is_instance_valid(area) or not area.is_visible_in_tree():
		return
	var current := area.get_viewport().gui_get_focus_owner()
	if current and area.is_ancestor_of(current) and _can_focus(current):
		return
	var previous = _buttons.get(page)
	if is_instance_valid(previous) and _can_focus(previous):
		previous.grab_focus()
		return
	var first: Control
	for item: Control in area.find_children("*", "Control", true, false):
		if not _can_focus(item):
			continue
		if page == "camp" and not _slot.is_empty() and item.get_meta("save_name", "") == _slot and item.get_index() == _column:
			item.grab_focus()
			# Координаты новых строк появятся только после раскладки списка.
			item.get_tree().process_frame.connect(_reveal.bind(item), CONNECT_ONE_SHOT)
			return
		if not first:
			first = item
	if first:
		first.grab_focus()

func _reveal(item) -> void:
	if is_instance_valid(item) and item.has_focus() and item.is_visible_in_tree():
		saves.ensure_control_visible(item)

func scroll_log(code: Key) -> bool:
	if page != "log" or not journal.is_visible_in_tree():
		return false
	return scroll_page(journal, code)

static func scroll_page(panel: ScrollContainer, code: Key) -> bool:
	var step := int(panel.size.y * 0.9)
	match code:
		KEY_PAGEUP:
			panel.scroll_vertical -= step
		KEY_PAGEDOWN:
			panel.scroll_vertical += step
		KEY_HOME:
			panel.scroll_vertical = 0
		KEY_END:
			panel.scroll_vertical = int(panel.get_v_scroll_bar().max_value)
		_:
			return false
	return true

func _can_focus(item: Control) -> bool:
	return item.is_visible_in_tree() and item.focus_mode == Control.FOCUS_ALL and not (item is BaseButton and item.disabled)
