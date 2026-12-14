extends SceneTree

# Только во временном профиле. Проверяем и отказ, и подтверждение удаления.
func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	game._on_campaign_created(0, 0, 0)
	var other := "user://logs/test_other.log"
	assert(not FileAccess.file_exists(other))
	var f := FileAccess.open(other, FileAccess.WRITE)
	assert(f != null)
	f.close()
	var menu = game.menu
	menu._show("camp")
	_check_blocked(game, menu)
	menu._del_btn.pressed.emit()
	assert(game.campaign != null and menu._save_btn.visible)
	menu.show_main()
	menu._show("camp")
	menu._del_btn.pressed.emit()
	assert(game.Campaign.list_saves().size() == 1)
	menu._del_btn.pressed.emit()
	assert(game.campaign == null and not menu._save_btn.visible)
	menu.save_requested.emit()
	assert(game.Campaign.list_saves().is_empty())
	assert(FileAccess.file_exists(other))
	_check_imported(game, menu)
	print("DELETE_OK")
	quit()

# Если хотя бы один файл занят, у кампании остаются и копия, и журнал.
func _check_blocked(game, menu) -> void:
	var active = game.campaign
	var slot: String = active.save_name()
	var path: String = game.Campaign.SAVE_DIR + "/" + slot + ".json"
	var journal: String = game.Campaign.LOG_DIR + "/" + slot + ".log"
	active.log_event("До удаления")
	assert(active.save())
	var saved := FileAccess.get_file_as_string(path)
	var backup := FileAccess.get_file_as_string(path + ".bak")
	var entries := FileAccess.get_file_as_string(journal)
	# Вместо временного файла — чужой каталог. Вторую кампанию удалить можно.
	assert(DirAccess.make_dir_absolute(path + ".tmp") == OK)
	var other = game.Campaign.new()
	other.new_campaign(148)
	assert(other.save())
	menu._del_btn.pressed.emit()
	menu._del_btn.pressed.emit()
	assert(game.campaign == active and game.Campaign.list_saves() == [slot])
	assert(menu._status.text.begins_with("Удалено кампаний: 1. Не все файлы"))
	assert(FileAccess.get_file_as_string(path) == saved)
	assert(FileAccess.get_file_as_string(path + ".bak") == backup)
	assert(FileAccess.get_file_as_string(journal) == entries)
	assert(DirAccess.remove_absolute(path + ".tmp") == OK)
	if OS.get_name() != "Windows":
		return
	# Повреждённый основной файл защищён от удаления. Работает только копия.
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert(f.store_string("{"))
	f.close()
	assert(game.Campaign.new().load_save(slot))
	assert(FileAccess.set_read_only_attribute(path, true) == OK)
	TranslationServer.set_locale("en")
	menu._del_btn.pressed.emit()
	menu._del_btn.pressed.emit()
	assert(FileAccess.set_read_only_attribute(path, false) == OK)
	assert(menu._status.text.begins_with("Some files could not be deleted"))
	assert(game.campaign == active and game.Campaign.new().load_save(slot))
	assert(FileAccess.get_file_as_string(path + ".bak") == backup)
	assert(FileAccess.get_file_as_string(journal) == entries)
	TranslationServer.set_locale("ru")

# Пока импортированную копию не сохранили, её новый слот существует
# только в памяти. Удаление других кампаний не должно закрывать эту.
func _check_imported(game, menu) -> void:
	var original = game.Campaign.new()
	original.new_campaign(331)
	assert(original.save())
	var base: String = game.Campaign.SAVE_DIR + "/"
	var manual := base + "Копия.json"
	assert(DirAccess.copy_absolute(base + original.save_name() + ".json", manual) == OK)
	game._on_mode_selected(menu.Mode.CAMPAIGN_LOAD, false, "Копия")
	var imported = game.campaign
	assert(imported != null and imported.has_unsaved_changes())
	assert(imported.save_name() != original.save_name())
	menu._show("camp")
	menu._del_btn.pressed.emit()
	menu._del_btn.pressed.emit()
	assert(game.Campaign.list_saves() == ["Копия"])
	assert(game.campaign == imported and menu._save_btn.visible)
	assert(imported.save())
	assert(game.Campaign.list_saves().has(imported.save_name()))
