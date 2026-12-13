extends RefCounted

# Общая проверка для окна коопа и для меню паузы. Не меняем введённый
# номер, даже если в нём есть опечатка или он не помещается в диапазон.
var problem: LineEdit
var _message: Label

func watch(field: LineEdit) -> void:
	field.text_changed.connect(func(_value):
		if problem == field:
			clear())

func clear() -> void:
	if problem:
		_message.text = ""
		_message.remove_theme_color_override("font_color")
		problem = null
		_message = null

func _reject(field: LineEdit, status: Label, explanation: String) -> void:
	problem = field
	_message = status
	status.text = explanation
	status.add_theme_color_override("font_color", Color("ffce83"))
	field.grab_focus()
	field.select_all()

func port(field: LineEdit, status: Label) -> int:
	clear()
	var value := field.text.strip_edges().lstrip("0")
	if value.length() <= 5 and value.is_valid_int() and not value.begins_with("+") and not value.begins_with("-"):
		var number := value.to_int()
		if number >= 1 and number <= 65535:
			return number
	_reject(field, status, "Введите номер порта от 1 до 65535.")
	return 0

func address(field: LineEdit, status: Label) -> String:
	clear()
	var value := field.text.strip_edges()
	if value.is_empty():
		_reject(field, status, "Введите адрес хоста.")
	return value
