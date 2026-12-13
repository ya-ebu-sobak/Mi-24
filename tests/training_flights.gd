extends SceneTree

# Только для пустого профиля, см. tools/check.sh.
const Campaign = preload("res://campaign.gd")
const Menu = preload("res://menu.gd")

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or not Campaign.list_saves().is_empty():
		quit(2)
		return
	root.size = Vector2i(1280, 720)
	var menu := Menu.new()
	root.add_child(menu)
	var c := Campaign.new()
	c.new_campaign(123)
	menu.show_plan(c.state, c.start_brief() + " · " + c.summary(true))
	for frame in 3:
		await process_frame
	assert(Rect2(0, 0, 1280, 720).encloses(menu._pages.plan.get_global_rect()))
	var toggle := menu.training_toggle
	var flag := OS.get_cmdline_user_args().has("--training-flights")
	assert(toggle.button_pressed == flag and (menu.training != null) == flag)
	assert(toggle.focus_mode == Control.FOCUS_ALL and toggle.is_visible_in_tree())
	var shortcut := InputEventKey.new()
	shortcut.pressed = true
	shortcut.physical_keycode = KEY_T
	for press in 2:
		root.push_input(shortcut)
		await process_frame
		assert(toggle.button_pressed == (flag if press else not flag))
		assert(menu.plan_map.training == menu.training)
		if toggle.button_pressed:
			assert(menu.training != null and menu.training.flights.size() == 2)
		else:
			assert(menu.training == null)
	if not flag:
		toggle.button_pressed = true
	if menu.training:
		for locale in ["ru", "en"]:
			TranslationServer.set_locale(locale)
			var ru: bool = locale == "ru"
			# На частоте 120 Гц после шести секунд рейса должно быть ровно 1%.
			var clock := 300.0
			for frame in 720:
				clock += 1.0 / 120.0
			menu.training.update_clock(305.999)
			assert(menu.training.text.contains(" 0%"))
			menu.training.update_clock(clock)
			assert(menu.training.text.contains(" 1%"))
			for seconds in [299.99, 600, 899, 900, 31536000]:
				c.state.war_clock = seconds
				var before := c.state.duplicate(true)
				menu.set_plan_data(c.state, c.summary(true))
				assert(c.state == before)
				var status := menu.training.text
				var pilots := menu.training.flights
				assert(pilots.size() == 2)
				for i in 2:
					var f: Dictionary = pilots[i]
					assert(f.percent >= 0 and f.percent < 100 and f.remaining > 0)
					assert(f.position.is_finite() and f.start != f.end)
					assert(menu.training._cards[i].bar.value == f.percent)
					assert(not menu.training._cards[i].totals.text.is_empty())
				assert(status.begins_with("Учебные рейсы" if ru else "Training flights"))
				if seconds == 299.99:
					assert(not status.contains("→"))
				if seconds == 600:
					assert(status.contains("Анна → Лесной 50%" if ru else "Anna → Forest 50%"))
					assert(pilots[0].position == menu.Training.SITES[0].lerp(menu.Training.SITES[1], 0.5))
					assert(pilots[1].position == menu.Training.SITES[2])
					assert(pilots[0].minutes == 5 and pilots[1].minutes == 0)
					var positions := pilots.duplicate(true)
					var totals := menu.training.tooltip_text
					var slot := c.save_name()
					assert(c.save())
					c.state.war_clock = 0.0
					menu.set_plan_data(c.state, "")
					assert(menu.training.text != status)
					assert(c.load_save(slot))
					menu.show_plan(c.state)
					assert(menu.training.text == status and menu.training.tooltip_text == totals)
					assert(menu.training.flights == positions)
				if seconds == 900:
					assert(not pilots[0].flying and pilots[0].landings == 1 and pilots[0].remaining == 300)
					assert(pilots[0].position == menu.Training.SITES[1])
					assert(status.contains("Анна · Лесной" if ru else "Anna · Forest"))
					assert(menu.training.tooltip_text.contains("посадок 1 · налёт 10 мин" if ru else "landings 1 · flight time 10 min"))
				for frame in 3:
					await process_frame
				assert(Rect2(0, 0, 1280, 720).encloses(menu._pages.plan.get_global_rect()))
				assert(not menu.ff_label.get_global_rect().intersects(menu.training.get_global_rect()))
				assert(not menu.plan_map.get_global_rect().intersects(menu.training.get_global_rect()))
				for card in menu.training._cards:
					for item in card.values():
						assert(menu.training.get_global_rect().encloses(item.get_global_rect()))
	var before_exit := c.state.duplicate(true)
	menu.show_main()
	root.push_input(shortcut)
	assert(toggle.button_pressed and c.state == before_exit)
	menu.free()
	print("TRAINING_OK")
	quit()
