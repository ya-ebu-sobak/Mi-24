extends SceneTree

# Только для пустого профиля. В CI каталог создаётся через mktemp.
const Menu = preload("res://menu.gd")

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if DirAccess.dir_exists_absolute("user://campaigns") or profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or FileAccess.file_exists(Menu.LANGUAGE_PATH):
		push_error("Для проверки языка нужен новый временный профиль")
		quit(2)
		return
	# Длинный список не должен вытеснить кнопку «Назад» за край экрана.
	if DirAccess.make_dir_recursive_absolute("user://campaigns") != OK:
		quit(2)
		return
	for i in 20:
		var f := FileAccess.open("user://campaigns/campaign_12345_%d.json" % (1700000000 + i), FileAccess.WRITE)
		assert(f != null)
		f.close()
	var positions := {}
	# Каждый новый экземпляр читает настройки с диска.
	for english in [false, true, false]:
		TranslationServer.set_locale("ru" if english else "en")
		var menu := Menu.new()
		root.add_child(menu)
		var selector := menu.find_child("Language", true, false) as OptionButton
		var aircraft := menu.find_child("Aircraft", true, false) as OptionButton
		assert(aircraft.selected == 0 and not aircraft.is_item_disabled(0))
		for id in [1, 2]:
			assert(not aircraft.is_item_disabled(id) and not Menu.Aircraft.is_ready(id))
			assert(menu.tr(aircraft.get_item_text(id)).contains("Inspect" if english else "Осмотр"))
			Menu.Aircraft.select(id)
			assert(Menu.Aircraft.current == 0)
		assert(menu._inspect_30.tr(menu._inspect_30.text) == ("Inspect Su-30" if english else "Осмотреть Су-30"))
		assert(selector.selected == int(english))
		assert(TranslationServer.get_locale() == ("en" if english else "ru"))
		assert(menu.tr("Кампания…") == ("Campaign…" if english else "Кампания…"))
		assert(menu.tr("Назад") == ("Back" if english else "Назад"))
		var display: CheckBox = menu._pages.graphics.details.flight_display
		assert(display.tr(display.text) == ("Flight display and map" if english else "Экран полёта и карты"))
		await _check_title(menu, positions)
		for page in menu._pages:
			menu._show(page)
			for frame in 3:
				await process_frame
			var size: Vector2 = menu._pages[page].size
			assert(size.x > 0 and size.y > 0 and size.x <= 1280 and size.y <= 720, "Страница %s не помещается: %s" % [page, size])
		menu._show("camp")
		for frame in 4:
			await process_frame
		var last := menu._save_list.get_child(-1).get_child(0) as Button
		var first := menu._save_list.get_child(0).get_child(0) as Button
		assert(first.get_meta("save_name") == "campaign_12345_1700000019")
		assert(first.tooltip_text == "campaign_12345_1700000019")
		assert(first.accessibility_name == ("Campaign " if english else "Кампания ") + "12345 · 2023-11-14 22:13:39 UTC")
		assert(last.get_meta("save_name") == "campaign_12345_1700000000")
		assert(menu.SaveTitles.full("Копия campaign_1_2") == "Копия campaign_1_2")
		assert(menu.SaveTitles.full("campaign_1_9223372036854775807") == "campaign_1_9223372036854775807")
		last.grab_focus()
		for frame in 3:
			await process_frame
		var scroll := menu._save_list.get_parent() as ScrollContainer
		assert(scroll.scroll_vertical > 0 and scroll.get_global_rect().encloses(last.get_global_rect()))
		menu.show_main()
		selector.select(1 - selector.selected)
		selector.item_selected.emit(selector.selected)
		assert(TranslationServer.get_locale() == ("ru" if english else "en"))
		menu.free()
	print("LANGUAGE_OK")
	quit()

# Две локали, от 5:4 до 32:9. При выборе языка указатель остаётся
# над той же кнопкой. Кадр не занимает видеопамять во время полёта.
func _check_title(menu: Menu, positions: Dictionary) -> void:
	var original := root.size
	var stage := menu._stage
	assert(stage._photo.texture and not stage._other.visible)
	assert(root.gui_get_focus_owner() == menu._hard)
	for screen: Vector2i in [Vector2i(1000, 800), Vector2i(1280, 720), Vector2i(1920, 540)]:
		root.size = screen
		for i in 4:
			await process_frame
		var box := stage._home.get_global_rect()
		assert(root.get_visible_rect().encloses(box))
		var buttons: Array[Rect2] = []
		for b: Button in menu._pages.main.find_children("*", "Button", true, false):
			var area := b.get_global_rect()
			assert(box.encloses(area))
			for sibling in buttons:
				assert(not area.intersects(sibling))
			buttons.append(area)
		assert(buttons.size() == 13)
		if positions.has(screen):
			assert(positions[screen] == buttons)
		else:
			positions[screen] = buttons
	root.size = original
	menu.hide()
	assert(stage._photo.texture == null)
	menu.show()
	assert(stage._photo.texture != null)
