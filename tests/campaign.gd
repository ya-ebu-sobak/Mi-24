extends SceneTree

# Запускать через tools/check.sh в отдельном каталоге пользовательских данных.
func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	if OS.get_environment("MI24_TEST") != "1":
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	# Папка вместо временного файла имитирует отказ записи.
	game._on_campaign_created(0, 0, 0)
	var slot: String = game.campaign.save_name()
	var tmp: String = game.Campaign.SAVE_DIR + "/" + slot + ".json.tmp"
	assert(DirAccess.make_dir_absolute(tmp) == OK)
	game.campaign_surrender()
	assert(game.menu.retry_save.visible)
	var check = game.Campaign.new()
	assert(check.load_save(slot) and check.war_over().is_empty())
	assert(DirAccess.remove_absolute(tmp) == OK)
	game.menu.retry_save.pressed.emit()
	assert(not game.menu.retry_save.visible)
	assert(check.load_save(slot) and not check.war_over().is_empty())
	game._on_campaign_created(0, 0, 0)
	var c = game.Campaign.new()
	assert(c.load_save(game.campaign.save_name()))
	c.war_tick(59.5, 59.5)
	for pos in [Vector2.ZERO, Vector2(-9000, -9000), Vector2.ZERO]:
		var dt: float = pos.distance_to(c.transit_dest(pos)) / c.TRANSIT_SPEED
		var end: float = c.state.war_clock + dt
		c.transit_home(pos)
		assert(is_equal_approx(c.state.war_clock, end))
		assert(int(c.state.tick_n) == int(end / c.TICK))
	assert(c.save())
	var copy = game.Campaign.new()
	assert(copy.load_save(c.save_name()))
	assert(is_equal_approx(copy._tick_acc, c._tick_acc))
	var ticks := int(copy.state.tick_n)
	copy.war_tick(copy.TICK - copy._tick_acc + 0.01, 0.0)
	assert(int(copy.state.tick_n) == ticks + 1)
	# До первого вылета и при повторном сохранении счётчик не растёт.
	game._on_campaign_save()
	assert(game.campaign.state.sorties == 0)
	game._on_plan_launch(false)
	game.to_menu()
	game.menu._show("camp")
	for press in 2:
		game.menu._save_btn.pressed.emit()
		var saved = game.Campaign.new()
		assert(saved.load_save(game.campaign.save_name()) and saved.state.sorties == 1)
	for i in 2:
		game._on_plan_launch(false)
		game.sim.heli._crash("Проверка")
		for frame in 119:
			game._process(1.0 / 60.0)
		assert(not game.menu.plan_open)
		for frame in 3:
			game._process(1.0 / 60.0)
		assert(game.menu.plan_open and not game.sim.heli.is_crashed)
		game._on_campaign_save()
		assert(game.campaign.state.sorties == i + 2)
	# Язык сводки меняется только в меню, данные для сети остаются прежними.
	c.state.over = {"winner": 0, "reason": "surrender"}
	var raw: String = c.summary()
	assert(c.save())
	for locale in ["en", "ru"]:
		TranslationServer.set_locale(locale)
		game.menu._open_map(c.save_name())
		var header := "Campaign over." if locale == "en" else "ВОЙНА ОКОНЧЕНА"
		assert(game.menu._map_info.text.count(header) == 1)
		assert(c.summary() == raw)
	game.to_menu()
	var previous = game.campaign
	var clock: float = previous.state.war_clock
	game.menu._select(game.menu.Mode.BATTLE, "")
	game._physics_process(1.0 / 60.0)
	assert(game.started and game.campaign == null and not game.menu.campaign_active)
	assert(previous.state.war_clock == clock)
	assert(game.world._structs_root.get_child_count() == 0)
	assert(game.world.building_boxes.size() > 0)
	game.to_menu()
	await create_timer(0.5).timeout
	_check_clock()
	print("CAMPAIGN_OK")
	quit()

# Два счётчика времени могут округлить одну и ту же границу в разные стороны.
func _check_clock() -> void:
	const Campaign = preload("res://campaign.gd")
	var live := Campaign.new()
	live.new_campaign(42)
	var loaded := Campaign.new()
	for minute in 15:
		for frame in range(7200 if minute == 0 else 7199):
			live.war_tick(1.0 / 120, 0.0)
		assert(live.state.war_clock == (minute + 1) * 60.0)
		assert(live.state.tick_n == minute + 1)
		assert(live.save())
		assert(loaded.load_save(live.save_name()))
		loaded.war_tick(1.0 / 120, 0.0)
		live.war_tick(1.0 / 120, 0.0)
		assert(loaded.state.tick_n == live.state.tick_n)
		assert(absf(loaded._tick_acc - live._tick_acc) < 0.000001)
	# Настоящая доля секунды не должна исчезать при округлении.
	var partial := Campaign.new()
	partial.new_campaign(42)
	partial.war_tick(59.9999, 0.0)
	assert(partial.state.tick_n == 0)
	partial.war_tick(0.0002, 0.0)
	assert(partial.state.tick_n == 1 and absf(partial._tick_acc - 0.0001) < 1e-9)
	assert(absf(partial.state.war_clock - 60.0001) < 1e-9)
	# Такт уже выполнен, но общее время чуть меньше минуты.
	live.state.war_clock = 59.99999999
	live.state.tick_n = 1
	assert(live.save() and loaded.load_save(live.save_name()))
	assert(loaded._tick_acc == 0.0)
	# Старый счётчик тактов не совпадает с часами.
	live.state.war_clock = 247.5
	assert(live.save() and loaded.load_save(live.save_name()))
	assert(loaded._tick_acc == 7.5)
	live.state.war_clock = 60.0
	live.state.erase("tick_n")
	assert(live.save() and loaded.load_save(live.save_name()))
	assert(loaded._tick_acc == 0.0)
