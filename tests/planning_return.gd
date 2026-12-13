extends SceneTree

# Запускать с пустым профилем через tools/check.sh.
func _initialize() -> void:
	call_deferred("_run")

func _check_history(campaign, count: int) -> void:
	assert(campaign.state.sorties == count and campaign.state.ledger.size() == count)
	for i in count:
		assert(campaign.state.ledger[i].n == i + 1)

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var menu = game.menu
	var hud = game.view.hud
	menu._create_campaign()
	var slot: String = game.campaign.save_name()
	var save := menu.find_child("SavePlan", true, false) as Button
	var back := menu._pages.plan.get_child(-1) as Button
	# Два вылета подряд без промежуточной записи на диск.
	for i in 2:
		menu._ff_step()
		game._plan_tick(0.375)
		assert(game._ff_acc == 0.75)
		menu.plan_launch.emit(false)
		assert(game.started and game.campaign.sortie_pending)
		if i == 0:
			game.campaign_return_to_planning()
		else:
			hud.toggle_menu()
			hud.toggle_map()
			game._menu_ui_tick(1.0)
			assert(hud.plan_btn.is_visible_in_tree())
			hud.plan_btn.pressed.emit()
			assert(not menu.plan_open and game.campaign.sortie_pending)
			hud.plan_btn.pressed.emit()
			var after: Dictionary = game.campaign.state.duplicate(true)
			game.campaign_return_to_planning()
			assert(game.campaign.state == after)
		assert(menu.plan_open and not game.campaign.sortie_pending)
		_check_history(game.campaign, i + 1)
		var clock: float = game.campaign.state.war_clock
		game._plan_tick(1.0)
		assert(menu.ff_mult == 1 and game._ff_acc == 0.0 and game.campaign.state.war_clock == clock)
	# Ошибка записи не меняет старый файл. Повтор не добавляет третью запись.
	var tmp: String = game.Campaign.SAVE_DIR + "/" + slot + ".json.tmp"
	assert(DirAccess.make_dir_absolute(tmp) == OK)
	save.pressed.emit()
	assert(menu.retry_save.visible)
	_check_history(game.campaign, 2)
	var disk = game.Campaign.new()
	assert(disk.load_save(slot))
	_check_history(disk, 0)
	assert(DirAccess.remove_absolute(tmp) == OK)
	menu.retry_save.pressed.emit()
	assert(not menu.retry_save.visible and disk.load_save(slot))
	_check_history(disk, 2)
	save.pressed.emit()
	back.pressed.emit()
	assert(not game.started and menu._pages.camp.is_visible_in_tree())
	menu._save_btn.pressed.emit()
	menu._load_save(slot)
	assert(menu.plan_open)
	_check_history(game.campaign, 2)
	menu.plan_launch.emit(false)
	game.campaign_return_to_planning()
	back.pressed.emit()
	assert(not game.started and menu._save_btn.visible)
	menu._save_btn.pressed.emit()
	assert(disk.load_save(slot))
	_check_history(disk, 3)
	menu._create_campaign()
	assert(menu.plan_open and game.campaign.save_name() != slot)
	_check_history(game.campaign, 0)
	# После аварии прежнее автосохранение также даёт одну запись.
	menu._ff_step()
	menu.plan_launch.emit(false)
	game.sim.heli._crash("Проверка")
	game._process(2.1)
	assert(menu.plan_open and menu.ff_mult == 1 and not game.campaign.sortie_pending)
	assert(disk.load_save(game.campaign.save_name()))
	_check_history(disk, 1)
	save.pressed.emit()
	assert(disk.load_save(game.campaign.save_name()))
	_check_history(disk, 1)
	game.to_menu()
	await create_timer(0.5).timeout
	print("PLANNING_RETURN_OK")
	quit()
