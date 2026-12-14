extends PanelContainer

# Адрес выбирает ведущий. Нет привязки ко всем сетевым интерфейсам,
# публичных серверов или поиска соседей. Обычный полёт сеть не открывает.
signal requested(server: bool, address: String, port: int)
signal cancelled

var role := OptionButton.new()
var local := OptionButton.new()
var remote := LineEdit.new()
var port := LineEdit.new()
var confirm := Button.new()
var cancel := Button.new()
var status: Label
var note: Label
var _address: Label
var _rules := ""
var pending := false

static func local_address(address: String) -> bool:
	if address == "127.0.0.1":
		return true
	var parts := address.split(".")
	if parts.size() != 4:
		return false
	for part in parts:
		if part.is_empty() or part.length() > 3 or not part.is_valid_int():
			return false
		var n := part.to_int()
		if n < 0 or n > 255 or part != str(n):
			return false
	return parts[0] == "10" or parts[0] == "192" and parts[1] == "168" \
		or parts[0] == "172" and parts[1].to_int() >= 16 and parts[1].to_int() <= 31 \
		or parts[0] == "169" and parts[1] == "254"

func build(panel) -> void:
	var body: VBoxContainer = panel._window(self, 472, true)
	panel._text(body, "Локальная сеть", 32)
	panel._field(body, role, "Для двоих", ["Создать игру", "Подключиться"])
	note = panel._text(body, "", 16, panel.FAINT)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.y = 65
	var row: HBoxContainer = panel._row(body)
	_address = panel._text(row, "", 17)
	_address.custom_minimum_size.x = 180
	panel._style(local, "")
	row.add_child(local)
	local.accessibility_labeled_by_nodes = [local.get_path_to(_address)]
	_edit(panel, row, remote, _address, "127.0.0.1", 15)
	row = panel._row(body)
	var label: Label = panel._text(row, "Порт", 17)
	label.custom_minimum_size.x = 180
	_edit(panel, row, port, label, "26724", 5)
	status = panel._text(body, "", 15, panel.SKY)
	status.custom_minimum_size.y = 49
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel._button(body, confirm, "", _connect_game, true)
	panel._button(body, cancel, "Назад", cancelled.emit)
	panel._text(body, "Для доверенной сети. Один гость, без пароля.", 14, panel.FAINT, true)
	role.item_selected.connect(_choose)
	local.item_selected.connect(func(_index: int): _explain())
	hide()

func _edit(panel, row: Control, field: LineEdit, label: Label, value: String, length: int) -> void:
	field.text = value
	field.max_length = length
	field.select_all_on_focus = true
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.custom_minimum_size.y = 43
	field.add_theme_font_size_override("font_size", 17)
	field.add_theme_color_override("font_color", panel.WHITE)
	field.add_theme_stylebox_override("normal", panel._box(panel.SLATE))
	field.add_theme_stylebox_override("focus", panel._box(Color.TRANSPARENT, panel.SKY))
	row.add_child(field)
	field.accessibility_labeled_by_nodes = [field.get_path_to(label)]
	field.text_submitted.connect(func(_text: String): confirm.grab_focus())
	field.text_changed.connect(func(_text: String): _explain())

func open(blue: int, amber: int, invulnerable: bool) -> void:
	_rules = tr("Синие") + " %d   ·   " % blue + tr("Янтарные") + " %d\n" % amber
	_rules += tr("Оба игрока неуязвимы.") if invulnerable else tr("Неуязвимость выключена.")
	var old := local.get_item_text(local.selected) if local.selected >= 0 else ""
	local.clear()
	local.add_item("127.0.0.1")
	var addresses := IP.get_local_addresses()
	addresses.sort()
	for address in addresses:
		if address != "127.0.0.1" and local_address(address):
			local.add_item(address)
			if old == address:
				local.select(local.item_count - 1)
	show()
	_choose(role.selected)
	role.grab_focus()

func _choose(index: int) -> void:
	var server := index == 0
	local.visible = server
	remote.visible = not server
	_address.text = "Ваш адрес" if server else "Адрес ведущего"
	confirm.text = "Начать за синих" if server else "Войти за янтарных"
	note.text = _rules if server else "Введите адрес и порт ведущего. Вы займёте место бота. Правила общие, их выбирает ведущий."
	waiting(false)

func _explain() -> void:
	if pending:
		return
	if role.selected != 0:
		status.text = "Можно войти и во время полёта."
	elif local.selected == 0:
		status.text = "Игра на одном компьютере. Для второго компьютера выберите адрес своей сети."
	else:
		status.text = "Сообщите гостю адрес и порт. Пока его нет, за янтарных летает бот."

func _connect_game() -> void:
	if pending:
		return
	var server := role.selected == 0
	var address := local.get_item_text(local.selected) if server else remote.text.strip_edges()
	var n := port.text.strip_edges()
	if not local_address(address):
		status.text = "Укажите локальный адрес IPv4."
		remote.grab_focus()
		return
	if not n.is_valid_int() or n.to_int() < 1024 or n.to_int() > 65535:
		status.text = "Укажите порт от 1024 до 65535."
		port.grab_focus()
		return
	requested.emit(server, address, n.to_int())

func waiting(value: bool) -> void:
	pending = value
	role.disabled = value
	local.disabled = value
	remote.editable = not value
	port.editable = not value
	confirm.disabled = value
	cancel.text = "Отменить" if value else "Назад"
	if value:
		status.text = "Подключение к игре…"
		cancel.grab_focus()
	else:
		_explain()

func problem(server: bool) -> void:
	waiting(false)
	status.text = "Не удалось создать игру. Проверьте адрес или смените порт." if server else \
		"Нет ответа. Проверьте адрес, порт и версию игры. Возможно, место уже занято."
	confirm.grab_focus()
