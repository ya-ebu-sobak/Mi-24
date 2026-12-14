extends SceneTree

# Только для пустого профиля, см. tools/check.sh.
func _initialize() -> void:
	call_deferred("_check")

func _check_speeds() -> void:
	const Clock = preload("res://game_clock.gd")
	for fps in [24, 25, 30, 45, 50, 59, 60, 90, 120, 144, 240]:
		for rate in [2, 4, 8, 16, 32, 64]:
			var rest := 0.0
			var ticks := 0
			for frame in fps:
				rest = Clock.advance(rest, 1.0 / fps, rate)
				ticks += int(rest)
				rest -= int(rest)
			assert(ticks == rate and rest == 0.0)
	assert(Clock.advance(0.625, 0.125, 2) == 0.875)
	assert(Clock.advance(0.0, 0.499999, 2) < 1.0)

func _check() -> void:
	_check_speeds()
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	# Шагаем вручную, чтобы скорость отрисовки не влияла на проверку.
	game.set_process(false)
	var menu = game.menu
	for locale in [0, 1, 0]:
		menu._change_language(locale)
		var paused := "Campaign paused" if locale == 1 else "Время кампании на паузе"
		var rate := "%d campaign min per second" if locale == 1 else "%d мин кампании за секунду"
		if menu.ff_mult == 64:
			assert(menu.ff_label.text == rate % 64)
		menu._create_campaign()
		assert(menu.plan_open and menu.ff_label.text == paused and game._ff_acc == 0.0)
		var chart = menu.plan_map
		assert(chart._commander_hint() == ("Click a friendly regiment to select it" if locale == 1 else "Выберите свой полк кликом"))
		assert(chart.tr("Задача: %s — награда %d") % ["A", 5] == ("Task: A — reward 5" if locale == 1 else "Задача: A — награда 5"))
		for frame in 3:
			await process_frame
		var sample := {"kind": "convoy", "target": 27.0, "text": "Перехватить конвой 27"}
		assert(chart._task_label(sample) == ("Convoy interception 27" if locale == 1 else sample.text))
		assert(sample.text == "Перехватить конвой 27")
		for stored in chart.TASK_TITLES:
			var title: String = chart._task_label({"text": stored})
			var ru: String = chart.TASK_TITLES[stored]
			assert((title != ru) == (locale == 1))
		assert(chart._task_label({"text": "Ударить по аэродром противника"}) == ("Airfield strike" if locale == 1 else "Удар по аэродрому противника"))
		assert(chart._task_label({"text": "Назад"}) == "Назад")
		sample.text = "Своя подпись 27"
		assert(chart._task_label(sample) == sample.text)
		for line in chart.LEGEND:
			var translated: String = chart.tr(line)
			assert((translated != line) == (locale == 1))
			var width := ThemeDB.fallback_font.get_string_size(translated, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			assert(width <= chart.size.x - 52.0, "Легенда выходит за край карты")
		# Область кнопки рассчитывается по переведённой подписи.
		assert(chart._btns.size() == 6)
		var caption := "Depot" if locale == 1 else "Склад"
		var last: Dictionary = chart._btns.back()
		assert(last.mode == "depot" and last.rect.end.x <= chart.size.x)
		assert(last.rect.size.x == ThemeDB.fallback_font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 18)
		var slot: String = game.campaign.save_name()
		var brief: String = menu.plan_info.text
		game._plan_tick(0.1)
		assert(menu.plan_info.text == brief)
		game._plan_tick(1.0)
		assert(game.campaign.state.war_clock == 0)
		for speed in [2, 4, 8, 16, 32, 64]:
			menu._ff_step()
			assert(menu.ff_label.text == rate % speed)
			var before: float = game.campaign.state.war_clock
			game._plan_tick(1.0)
			assert(game.campaign.state.war_clock == before + speed * 60)
			assert(menu.plan_info.text == game.campaign.summary(true))
			for frame in 3:
				await process_frame
			assert(Rect2(0, 0, 1280, 720).encloses(menu._pages.plan.get_global_rect()))
			if menu.training:
				assert(menu.training._second == game.campaign.state.war_clock)
				assert(not menu.ff_label.get_global_rect().intersects(menu.training.get_global_rect()))
		# Остаток неполного такта не должен попадать в другую кампанию.
		game._plan_tick(0.5 / 64)
		assert(game._ff_acc == 0.5)
		menu._show("camp")
		menu._load_save(slot)
		# Намеренно возвращаемся к прежней записи без перезаписи файла.
		assert(game.join_dialog.visible)
		game.join_dialog.get_ok_button().pressed.emit()
		assert(menu.ff_mult == 1 and menu.ff_label.text == paused and game._ff_acc == 0.0)
		game._plan_tick(1.0)
		assert(game.campaign.state.war_clock == 0)
		menu._ff_step()
		# Секунда, разбитая на кадры, даёт те же две минуты перед сохранением.
		for frame in 60:
			game._plan_tick(1.0 / 60.0)
		assert(game.campaign.state.war_clock == 120 and game._ff_acc == 0.0)
		game._plan_tick(0.375)
		assert(game._ff_acc == 0.75)
		var save := menu.find_child("SavePlan", true, false) as Button
		save.pressed.emit()
		assert(menu.ff_mult == 1 and menu.plan_info.text.begins_with(menu.tr("сохранено")))
		menu._ff_step()
		game._plan_tick(0.125)
		assert(game.campaign.state.war_clock == 120)
		menu._show("camp")
		menu._load_save(slot)
		assert(game.campaign.state.war_clock == 120 and game.campaign.state.sorties == 0)
		var tmp: String = game.Campaign.SAVE_DIR + "/" + slot + ".json.tmp"
		assert(DirAccess.make_dir_absolute(tmp) == OK)
		save.pressed.emit()
		assert(menu.retry_save.visible and menu.plan_info.text.begins_with(menu.tr("НЕ сохранено")))
		assert(DirAccess.remove_absolute(tmp) == OK)
		menu.retry_save.pressed.emit()
		assert(not menu.retry_save.visible and menu.plan_info.text.begins_with(menu.tr("сохранено")))
		assert(game.campaign.state.sorties == 0)
		for step in 6:
			menu._ff_step()
		game._plan_tick(0.5 / 64)
		menu.show_main()
	print("PLANNING_OK")
	quit()
