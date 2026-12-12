extends SceneTree

# Только для пустого профиля. В CI каталог создаётся через mktemp.
const Menu = preload("res://menu.gd")

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or FileAccess.file_exists(Menu.LANGUAGE_PATH):
		push_error("Для проверки языка нужен новый временный профиль")
		quit(2)
		return
	# Каждый новый экземпляр читает настройки с диска.
	for english in [false, true, false]:
		TranslationServer.set_locale("ru" if english else "en")
		var menu := Menu.new()
		root.add_child(menu)
		var selector := menu.find_child("Language", true, false) as OptionButton
		assert(selector.selected == int(english))
		assert(TranslationServer.get_locale() == ("en" if english else "ru"))
		assert(menu.tr("Кампания…") == ("Campaign…" if english else "Кампания…"))
		assert(menu.tr("Назад") == ("Back" if english else "Назад"))
		for page in menu._pages:
			menu._show(page)
			for frame in 3:
				await process_frame
			var size: Vector2 = menu._pages[page].size
			assert(size.x > 0 and size.y > 0 and size.x <= 1280 and size.y <= 720, "Страница %s не помещается: %s" % [page, size])
		menu.show_main()
		selector.select(1 - selector.selected)
		selector.item_selected.emit(selector.selected)
		assert(TranslationServer.get_locale() == ("ru" if english else "en"))
		menu.free()
	print("LANGUAGE_OK")
	quit()
