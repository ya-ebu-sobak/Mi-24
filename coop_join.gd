extends ConfirmationDialog

# Одинаковое подтверждение из F1 и из главного меню. При ошибке записи
# остаёмся здесь с тем же адресом и кампанией, без нового подключения.
signal join_requested(ip: String, port: int, save_first: bool)
var _ip := ""
var _port := 0

func _ready() -> void:
	title = "Кампания не сохранена"
	ok_button_text = "Сохранить и подключиться"
	cancel_button_text = "Отмена"
	dialog_hide_on_ok = false
	confirmed.connect(func(): join_requested.emit(_ip, _port, true))

func request(ip: String, port: int, unsaved: bool) -> void:
	if visible:
		return
	if not unsaved:
		join_requested.emit(ip, port, false)
		return
	_ip = ip
	_port = port
	dialog_text = "Сохранить кампанию перед подключением к другой игре?"
	popup_centered()
	get_cancel_button().grab_focus()

func save_failed() -> void:
	dialog_text = "Запись не удалась. Повторите попытку или отмените подключение."
	get_cancel_button().grab_focus()
