extends SceneTree

# Запуск только в пустом профиле. Сеть открываем после успешной записи.
var game
var menu
var dialog: ConfirmationDialog

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		root.push_input(key, true)

func _change_clock() -> void:
	menu._ff_reset()
	menu.plan_speed_button.pressed.emit()
	game._plan_tick(1.01)
	menu._back()
	assert(not game.started and game.campaign.has_unsaved_changes())

func _cancel() -> void:
	assert(dialog.visible)
	await process_frame
	assert(dialog.get_cancel_button().has_focus())
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	await process_frame
	assert(not dialog.visible and game.campaign.has_unsaved_changes())

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	assert(not auto_accept_quit)
	menu = game.menu
	dialog = game.join_dialog
	menu._create_campaign()
	var initial = game.campaign
	var slot: String = initial.save_name()
	var disk = game.Campaign.new()
	assert(disk.load_save(slot) and not disk.has_unsaved_changes())
	# Два открытия одной записи не требуют подтверждения. Сама загрузка
	# не должна считаться редактированием или менять файл.
	var path: String = game.Campaign.SAVE_DIR + "/" + slot + ".json"
	var hash_before := FileAccess.get_sha256(path)
	for i in 2:
		menu._back()
		menu._load_save(slot)
		assert(not dialog.visible and menu.plan_open and not game.campaign.has_unsaved_changes())
		assert(FileAccess.get_sha256(path) == hash_before)
	initial = game.campaign
	_change_clock()
	assert(initial.state.war_clock == 120)
	# Отмена не меняет текущую кампанию, а выбор её же файла не затирает его.
	for language in ["ru", "en"]:
		TranslationServer.set_locale(language)
		menu._load_save(slot)
		assert(dialog.tr(dialog.ok_button_text) == ("Load Saved Version" if language == "en" else "Загрузить с диска"))
		await _cancel()
		menu._create_campaign()
		await process_frame
		game.join_dialog._discard.grab_focus()
		# Отмена окончательна, даже если Enter поступит до скрытия окна.
		_key(KEY_ESCAPE)
		_key(KEY_ENTER)
		await process_frame
		await process_frame
		assert(not dialog.visible and game.campaign == initial and initial.has_unsaved_changes())
		menu._select(menu.Mode.BATTLE, "")
		await _cancel()
		assert(game.campaign == initial and initial.state.war_clock == 120)
		assert(disk.load_save(slot) and disk.state.war_clock == 0)
		menu.show_main()
		menu.quit_requested.emit()
		assert(dialog.tr(dialog.ok_button_text) == ("Save and Quit" if language == "en" else "Сохранить и выйти"))
		await _cancel()
		root.close_requested.emit()
		assert(not game.is_processing() and not game.is_physics_processing())
		await _cancel()
		assert(game.is_processing() and game.is_physics_processing())
		assert(initial.state.war_clock == 120 and game.campaign == initial)
		menu._show("camp")
	# Вне окна ошибка записи допускает повтор без потери управления с клавиатуры.
	var failure: String = game.Campaign.SAVE_DIR + "/" + slot + ".json.tmp"
	assert(DirAccess.make_dir_absolute(failure) == OK)
	root.close_requested.emit()
	dialog.get_ok_button().pressed.emit()
	await _cancel()
	assert(DirAccess.remove_absolute(failure) == OK)
	menu.retry_save.grab_focus()
	_key(KEY_ENTER)
	await process_frame
	assert(not menu.retry_save.visible and menu._pages.camp.is_ancestor_of(root.gui_get_focus_owner()))
	assert(disk.load_save(slot) and disk.state.war_clock == 120)
	menu._show("plan")
	_change_clock()
	assert(initial.state.war_clock == 240)
	menu._load_save(slot)
	dialog.get_ok_button().pressed.emit()
	assert(menu.plan_open and game.campaign != initial and game.campaign.state.war_clock == 120)
	assert(disk.load_save(slot) and disk.state.war_clock == 120)
	_change_clock()
	var local = game.campaign
	var temp: String = game.Campaign.SAVE_DIR + "/" + slot + ".json.tmp"
	assert(DirAccess.make_dir_absolute(temp) == OK)
	menu._show("coop")
	menu.host_requested.emit(0, 0, false)
	await _cancel()
	assert(game.net.is_solo() and game.campaign == local)
	menu.host_requested.emit(0, 0, false)
	dialog.get_ok_button().pressed.emit()
	assert(dialog.visible and menu.retry_save.visible and not game.started)
	assert(game.net.is_solo() and game.campaign == local)
	assert(disk.load_save(slot) and disk.state.war_clock == 120)
	# Повторный запрос за диалогом не должен изменить сохранённое действие.
	menu.quit_requested.emit()
	assert(DirAccess.remove_absolute(temp) == OK)
	dialog.get_ok_button().pressed.emit()
	assert(not menu.retry_save.visible and not dialog.visible and game.started)
	assert(game.campaign == null and game.net.mode == game.Net.Mode.HOST)
	assert(disk.load_save(slot) and disk.state.war_clock == 240)
	game.to_menu()
	menu._create_campaign()
	var other: String = game.campaign.save_name()
	assert(other != slot)
	_change_clock()
	menu._load_save(slot)
	assert(dialog.visible)
	dialog.get_ok_button().pressed.emit()
	assert(menu.plan_open and game.campaign.save_name() == slot)
	assert(disk.load_save(other) and disk.state.war_clock == 120)
	_change_clock()
	menu._show("newcamp")
	menu._create_campaign()
	assert(dialog.visible)
	dialog.get_ok_button().pressed.emit()
	assert(menu.plan_open and game.campaign.save_name() not in [slot, other])
	assert(disk.load_save(slot) and disk.state.war_clock == 360)
	var third: String = game.campaign.save_name()
	_change_clock()
	menu.show_main()
	menu._select(menu.Mode.BATTLE, "")
	assert(dialog.visible and game.join_dialog._discard.visible)
	game.join_dialog._discard.pressed.emit()
	assert(game.started and not dialog.visible and game.campaign == null)
	assert(disk.load_save(third) and disk.state.war_clock == 0)
	game.to_menu()
	await create_timer(0.4).timeout
	game.free()
	assert(auto_accept_quit)
	print("GUARD_OK")
	quit()
