extends SceneTree

# Только с отдельным пустым профилем через tools/check.sh.
const Campaign = preload("res://campaign.gd")
const Factions = preload("res://factions.gd")

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute(Campaign.SAVE_DIR):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var menu = game.menu
	menu._show("newcamp")
	var page: Control = menu._pages.newcamp
	var coast := page.find_child("coast", true, false) as Button
	var highlands := page.find_child("highlands", true, false) as Button
	assert(coast.button_pressed and not highlands.button_pressed)
	assert(coast.tr(coast.text) == "Побережье" and highlands.tr(highlands.text) == "Нагорье")
	for frame in 3:
		await process_frame
	highlands.grab_focus()
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = "ui_accept"
		event.pressed = down
		root.push_input(event)
	assert(highlands.button_pressed and not coast.button_pressed)
	menu._new_sliders.eco.value = 1
	menu._create_campaign()
	var active: Campaign = game.campaign
	var slot := active.save_name()
	assert(menu.plan_open and active.state.player_faction == Factions.HIGHLANDS and active.state.eco == 1)
	assert(Factions.other(active.state.player_faction) == Factions.COAST)
	assert(menu.plan_map.state.player_faction == Factions.HIGHLANDS)
	assert(active.map_view().player_faction == Factions.HIGHLANDS and not active.has_unsaved_changes())
	assert(menu.plan_map.sides.visible and menu.plan_map.sides.player == Factions.HIGHLANDS)

	# Смена языка и выбор в следующей форме не меняют уже созданную кампанию.
	menu._change_language(1)
	assert(coast.tr(coast.text) == "Coast" and highlands.tr(highlands.text) == "Highlands")
	assert(menu.tr("Ваша сторона") == "Your side" and menu.tr("Порты и острова") == "Ports and islands")
	assert(menu.tr("Долины и перевалы") == "Valleys and passes")
	menu._show("newcamp")
	coast.button_pressed = true
	assert(coast.button_pressed and not highlands.button_pressed)
	assert(active.state.player_faction == Factions.HIGHLANDS)
	menu._open_map(slot)
	assert(menu.strat_map.state.player_faction == Factions.HIGHLANDS)
	assert(menu.strat_map.sides.visible and menu.strat_map.sides.player == Factions.HIGHLANDS)
	menu._open_log(slot)
	assert(menu._log_sides.visible and menu._log_sides.player == Factions.HIGHLANDS)
	assert(menu._log_box.text == active.log_text())
	var hud = game.view.hud
	hud.toggle_log()
	hud.set_log_data(active.log_text(), active.state)
	assert(hud._log_sides.visible and hud._log_sides.player == Factions.HIGHLANDS)
	hud.set_log_data("")
	assert(not hud._log_sides.visible)
	hud.toggle_log()

	menu._create_campaign()
	assert(game.campaign.state.player_faction == Factions.COAST)
	assert(Factions.other(Factions.COAST) == Factions.HIGHLANDS)
	# В журнале двух кампаний может отличаться время первой записи.
	var first := active.map_view()
	var second: Dictionary = game.campaign.map_view()
	first.erase("player_faction")
	second.erase("player_faction")
	first.erase("log")
	second.erase("log")
	assert(first == second)
	# Старая карта от хоста без выбора не показывает чужие эмблемы.
	menu.plan_map.set_state(first, "")
	assert(not menu.plan_map.sides.visible)
	var loaded := Campaign.new()
	assert(loaded.load_save(slot) and not loaded.has_unsaved_changes())
	assert(loaded.state.player_faction == Factions.HIGHLANDS)
	game._on_mode_selected(menu.Mode.CAMPAIGN_LOAD, false, slot)
	assert(menu.plan_map.state.player_faction == Factions.HIGHLANDS)
	_check_old_saves(slot)
	game.free()
	print("FACTIONS_OK")
	quit()

func _check_old_saves(slot: String) -> void:
	var path := Campaign.SAVE_DIR + "/" + slot + ".json"
	var original: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	original.erase("player_faction")
	for changes in [{"version": 11}, {}, {"player_faction": null}, {"player_faction": "unknown"},
			{"player_faction": {}}, {"player_faction": 17}]:
		var raw := JSON.stringify(original.merged(changes, true))
		var file := FileAccess.open(path, FileAccess.WRITE)
		assert(file != null and file.store_string(raw))
		file.close()
		var c := Campaign.new()
		assert(c.load_save(slot) and c.state.player_faction == Factions.COAST)
		assert(not c.has_unsaved_changes() and c.state.eco == 1)
		assert(FileAccess.get_file_as_string(path) == raw)
