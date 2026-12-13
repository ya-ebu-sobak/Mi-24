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
	var step := int(journal.size.y * 0.9)
	match code:
		KEY_PAGEUP:
			journal.scroll_vertical -= step
		KEY_PAGEDOWN:
			journal.scroll_vertical += step
		KEY_HOME:
			journal.scroll_vertical = 0
		KEY_END:
			journal.scroll_vertical = int(journal.get_v_scroll_bar().max_value)
		_:
			return false
	return true

func _can_focus(item: Control) -> bool:
	return item.is_visible_in_tree() and item.focus_mode == Control.FOCUS_ALL and not (item is BaseButton and item.disabled)
