extends SceneTree

# Только сигналы формы, без открытия сокетов или обращения к сети.
const Menu = preload("res://menu.gd")
var hosted: Array[int] = []
var joined: Array[Array] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var page := Menu.new()
	root.add_child(page)
	page.host_requested.connect(func(port, _seat, _hard): hosted.append(port))
	page.join_requested.connect(func(address, port): joined.append([address, port]))
	page._show("coop")
	var host := page._host_port
	var guest := page._join_port
	var status := page._coop_status
	for locale in ["ru", "en"]:
		TranslationServer.set_locale(locale)
		for bad in ["", "  ", "0", "65536", "78a5", "-5", "+9", "03.3", "1 2", "9".repeat(50)]:
			host.text = bad
			page._host_btn.pressed.emit()
			assert(host.has_focus() and host.text == bad)
			guest.text = bad
			page._join_btn.pressed.emit()
			assert(guest.has_focus() and guest.text == bad)
			# Сводка сети обновляется по таймеру, но ошибка остаётся до правки.
			page.set_coop_status("…")
			assert(status.tr(status.text).begins_with("Enter a port" if locale == "en" else "Введите номер"))
			guest.text_changed.emit(bad)
			assert(status.text.is_empty())
			assert(hosted.is_empty() and joined.is_empty())
		page._join_ip.text = "   "
		page._join_btn.pressed.emit()
		assert(joined.is_empty() and page._join_ip.has_focus())
		assert(status.tr(status.text).begins_with("Enter the host" if locale == "en" else "Введите адрес"))
		page._join_ip.text = " example.test "
		for good in ["1", " 7777 ", "00080", "65535"]:
			host.text = good
			page._host_btn.pressed.emit()
			guest.text = good
			page._join_btn.pressed.emit()
		assert(hosted == [1, 7777, 80, 65535] and joined.size() == 4)
		for i in hosted.size():
			assert(joined[i] == ["example.test", hosted[i]])
		hosted.clear()
		joined.clear()
		page.set_coop_status("OK")
		assert(status.text == "OK")
		page.show_lobby(true, "…")
		assert(page._coop_back.has_focus() and page._host_btn.disabled)
		assert(page._host_btn.focus_mode == Control.FOCUS_NONE and page._join_ip.focus_mode == Control.FOCUS_NONE)
		page.show_lobby(false, "")
		assert(page._join_btn.has_focus() and not page._host_btn.disabled)
	page.free()
	print("LOBBY_FIELDS_OK")
	quit()
