extends Control
# Главное меню (стартовый экран): случайная битва, кампания (новая/продолжить/запись итога),
# карта войны по сохранению (шаг 5, рисует map.gd), настройки управления, выход.
# Сборка кодом в стиле hud.gd; игровую логику не содержит —
# выбор режима уходит сигналом в main.gd (точка сборки). Заменяет прежние две кнопки
# «Аркадный/Хардкор»: хардкор теперь флажок рядом с режимом.

signal mode_selected(mode: int, hard: bool, save: String)
signal save_requested()
signal quit_requested()
signal saves_deleted(slots: Array)
signal comfort_changed(volume: float, vibration: float)

const Landing = preload("res://menu_stage.gd")
var _stage := Landing.new()
const COMFORT_PATH := "user://comfort.cfg"
var _volume := OptionButton.new()
var _vibration := OptionButton.new()
signal join_requested(ip: String, port: int)
signal cancel_join()
signal host_requested(port: int, seat: int, hard: bool)   # seat: Roles.Seat.* (этап 12: + командир)
signal plan_launch(hard: bool)
signal plan_back()
signal campaign_created(eco: int, army: int, terr: int, player_faction: String)
signal commander_order(uid: int, order: String, goal)
signal supply_prio(uid: int)
signal depot_requested(node_idx: int)

enum Mode { BATTLE, CAMPAIGN_NEW, CAMPAIGN_LOAD }

const Bindings = preload("res://bindings.gd")
const Campaign = preload("res://campaign.gd")
const FactionChoice = preload("res://faction_choice.gd")
const FactionBadges = preload("res://faction_badges.gd")
const Map = preload("res://map.gd")
const Aircraft = preload("res://aircraft.gd")

var bindings                    # bindings.gd, выставляет main
var campaign_active := false    # хост ведёт кампанию — показать кнопку записи итога
var _hard: CheckBox
var showroom := preload("res://showroom/showroom.gd").new()
var _inspect := Button.new()
var _inspect_30 := Button.new()
var _previous: Button
var balkans
var _balkans_button := Button.new()
var arena
var _arena_button := Button.new()
var _plan_region := Button.new()
var _pages := {}
var _navigation := preload("res://menu_navigation.gd").new()
var _lobby := preload("res://lobby_fields.gd").new()
var _status_key := ""
var _status_name := ""
var _bind_btns := {}
var _save_list: VBoxContainer
var _save_btn: Button
# На одном уровне с меню, чтобы сообщение было видно и во время игры.
var retry_save := Button.new()
var _del_btn: Button
var _del_arm := false           # подтверждение «удалить все кампании» вторым нажатием
var _status: Label
var _join_ip: LineEdit
var _join_port: LineEdit
var _host_port: LineEdit
var _host_role: OptionButton
var _coop_status: Label
var _join_btn: Button
var _host_btn: Button
var _coop_back: Button
var _map_info: Label
var _new_side := ButtonGroup.new()
var _log_sides := FactionBadges.new()
var _log_info: Label
var _log_box: Label
var strat_map                 # map.gd — карта войны (страница "map")
var plan_open := false        # открыто меню планирования (этап 7): война на паузе
var ff_mult := 1              # ускорение войны на карте планирования: 1..64 (2×, 4×, 8×…)
var ff_label: Label           # текущий множитель («＋ ускорить» шагает, «Сброс» возвращает ×1)
var plan_map                  # map.gd — карта войны в планировании (страница "plan")
var plan_info: Label
var plan_launch_button: Button
var plan_speed_button: Button
const Training = preload("res://training_flights.gd")
signal preview_requested(pilot: int)
signal road_requested
signal region_activity_changed()
var training: Training
var training_toggle: CheckButton
var _chart_row: HBoxContainer
var _new_sliders := {}        # ползунки усиления (этап 8): "eco"/"army"/"terr" → HSlider
var _new_vals := {}           # подписи значений ползунков

const LANGUAGE_PATH := "user://language.cfg"

func _ready() -> void:
	retry_save.text = "Не сохранено. Повторить запись"
	retry_save.position = Vector2(8, 8)
	retry_save.hide()
	add_child(retry_save)
	var cfg := ConfigFile.new()
	var english: bool = cfg.load(LANGUAGE_PATH) == OK and cfg.get_value("ui", "locale", "ru") == "en"
	TranslationServer.set_locale("en" if english else "ru")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("10202c")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	add_child(_stage)
	var center := _stage
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	_stage.build(_build_main(), root, _navigation.theme())
	_balkans_button.pressed.connect(_open_region.bind(center))
	_arena_button.pressed.connect(_open_arena.bind(center))
	root.add_child(_build_coop())
	root.add_child(_build_campaign())
	root.add_child(_build_map())
	root.add_child(_build_plan())
	_plan_region.pressed.connect(_open_region.bind(center, true))
	root.add_child(_build_newcamp())
	root.add_child(_build_log())
	root.add_child(_build_controls())
	var graphics := preload("res://graphics_menu.gd").new()
	_pages["graphics"] = graphics
	graphics.back.connect(_back)
	root.add_child(graphics)
	add_child(showroom)
	showroom.closed.connect(func():
		center.show()
		if _previous:
			_previous.grab_focus())
	showroom.visibility_changed.connect(func():
		if showroom.visible:
			center.hide())
	visibility_changed.connect(_navigation.enter.bind(_pages), CONNECT_DEFERRED)
	visibility_changed.connect(func(): _navigation.pad_actions(is_visible_in_tree()))
	tree_exiting.connect(_navigation.pad_actions.bind(false))
	_navigation.pad_actions(is_visible_in_tree())
	_show("main")
	if is_visible_in_tree():
		_hard.grab_focus()

func _build_main() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = Landing.WIDTH
	v.add_theme_constant_override("separation", 10)
	_pages["main"] = v
	var title := Landing.row(v)
	Landing.heading(title, lbl("МИ-35М", 50))
	var prompt := lbl("Выбери режим полёта", 16)
	prompt.add_theme_color_override("font_color", Landing.SKY)
	v.add_child(prompt)
	var flights := Landing.row(v)
	Landing.mode(flights, btn("Случайная битва", func(): _select(Mode.BATTLE, "")), true)
	_arena_button.text = "Воздушная арена"
	Landing.mode(flights, _arena_button)
	var worlds := Landing.row(v)
	Landing.mode(worlds, btn("Кампания…", func(): _show("camp")))
	_balkans_button.text = "Балканы · Обзор в 3D"
	Landing.mode(worlds, _balkans_button)
	Landing.mode(v, btn("Совместная игра…", func(): _show("coop")))
	Landing.rule(v)
	_hard = CheckBox.new()
	_hard.text = "Хардкор (сильная инерция, реалистичный полёт)"
	_hard.custom_minimum_size.y = 29
	v.add_child(_hard)
	var craft := Landing.row(v)
	var label := lbl("Машина:", 16)
	label.custom_minimum_size.x = 86
	label.add_theme_color_override("font_color", Landing.FAINT)
	craft.add_child(label)
	var picker := _aircraft_option()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	craft.add_child(picker)
	var aircraft_row := Landing.row(v)
	_inspect.name = "InspectAircraft"
	_inspect.text = "Осмотреть Су-25СМ3"
	_inspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect.pressed.connect(_inspect_aircraft.bind(Aircraft.Id.SU25))
	aircraft_row.add_child(_inspect)
	_inspect_30.name = "InspectExterior"
	_inspect_30.text = "Осмотреть Су-30"
	_inspect_30.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspect_30.pressed.connect(_inspect_aircraft.bind(Aircraft.Id.SU30))
	aircraft_row.add_child(_inspect_30)
	_inspect.custom_minimum_size.y = 38
	_inspect_30.custom_minimum_size.y = 38
	Landing.rule(v)
	var settings := Landing.row(v)
	for b: Button in [btn("Настройки управления…", func(): _show("ctr")),
			btn("Графика…", func(): _show("graphics")), btn("Выход", quit_requested.emit)]:
		b.custom_minimum_size = Vector2(225 if settings.get_child_count() == 0 else 0, 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		settings.add_child(b)
	var hint := lbl("Ми-35М доступен для полёта. Су-25СМ3 и Су-30 — для осмотра.\nДля игры вдвоём выбери «Совместная игра» или нажми F1 в полёте.\nTab и стрелки · выбор      Enter · открыть      Esc · назад", 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Landing.FAINT)
	hint.add_theme_constant_override("line_spacing", 3)
	v.add_child(hint)
	var language := OptionButton.new()
	language.name = "Language"
	language.add_item("Русский")
	language.add_item("English")
	language.select(1 if TranslationServer.get_locale() == "en" else 0)
	language.item_selected.connect(_change_language)
	language.custom_minimum_size = Vector2(123, 34)
	language.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.add_child(language)
	return v

# Мир арены создаём по запросу и освобождаем при возврате в меню.
func _open_arena(center: Control) -> void:
	if arena or not _arena_button.is_visible_in_tree():
		return
	arena = load("res://arena/arena.gd").new()
	arena.activity_changed.connect(region_activity_changed.emit)
	arena.closed.connect(func():
		arena = null
		center.show()
		if _arena_button.is_visible_in_tree():
			_arena_button.grab_focus()
		region_activity_changed.emit())
	center.hide()
	add_child(arena)
	region_activity_changed.emit()

# Не загружаем карту, шейдеры и рельеф при обычном запуске игры.
func _open_region(center: Control, planning := false) -> void:
	var button := _plan_region if planning else _balkans_button
	if balkans or not button.is_visible_in_tree():
		return
	balkans = load("res://balkans/atlas.gd").new()
	balkans.planning = planning
	balkans.activity_changed.connect(region_activity_changed.emit)
	balkans.closed.connect(func():
		balkans = null
		center.show()
		if button.is_visible_in_tree():
			button.grab_focus()
		region_activity_changed.emit())
	center.hide()
	add_child(balkans)
	region_activity_changed.emit()

func _change_language(index: int) -> void:
	var locale := "en" if index == 1 else "ru"
	TranslationServer.set_locale(locale)
	if not _status_key.is_empty():
		_status.text = tr(_status_key) + _status_name
	elif _status.visible:
		# Остальные сводки относятся к предыдущему посещению страницы.
		_status.text = ""
	_ff_label_refresh()
	if training:
		training.update_clock(float(plan_map.state.get("war_clock", 0.0)))
	var cfg := ConfigFile.new()
	cfg.set_value("ui", "locale", locale)
	if cfg.save(LANGUAGE_PATH) != OK:
		push_warning("Не удалось сохранить язык интерфейса")

func _build_coop() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["coop"] = v
	v.add_child(lbl("Совместная игра", 26))
	# --- хост: создаёт игру и выбирает своё место в кабине
	v.add_child(lbl("Создать игру (хост)", 18))
	v.add_child(lbl("Хост задаёт мир и выбирает место: пилот или стрелок.", 14))
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 6)
	hr.add_child(lbl("Моё место:", 14))
	_host_role = OptionButton.new()
	_host_role.add_item("Пилот")
	_host_role.add_item("Стрелок")
	_host_role.add_item("Командир (наблюдатель)")   # этап 12: без вертолёта, командует с карты
	_host_role.custom_minimum_size = Vector2(140, 40)
	hr.add_child(_host_role)
	hr.add_child(lbl("Порт:", 14))
	_host_port = LineEdit.new()
	_host_port.text = "7777"
	_host_port.custom_minimum_size = Vector2(90, 40)
	hr.add_child(_host_port)
	v.add_child(hr)
	_host_btn = btn("Создать игру и ждать напарника", _host_coop)
	v.add_child(_host_btn)
	v.add_child(HSeparator.new())
	# --- клиент: подключение к хосту
	v.add_child(lbl("Подключиться к игре", 18))
	v.add_child(lbl("Место (пилот или стрелок) назначает хост.", 14))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.add_child(lbl("Адрес:", 14))
	_join_ip = LineEdit.new()
	_join_ip.text = "127.0.0.1"
	_join_ip.custom_minimum_size = Vector2(200, 40)
	h.add_child(_join_ip)
	h.add_child(lbl("Порт:", 14))
	_join_port = LineEdit.new()
	_join_port.text = "7777"
	_join_port.custom_minimum_size = Vector2(90, 40)
	h.add_child(_join_port)
	v.add_child(h)
	_join_btn = btn("Подключиться", _join_coop)
	v.add_child(_join_btn)
	_coop_status = lbl("", 13)
	_coop_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_coop_status.custom_minimum_size = Vector2(460, 0)
	v.add_child(_coop_status)
	for field in [_host_port, _join_port, _join_ip]:
		_lobby.watch(field)
	_coop_back = btn("Назад", _back)
	v.add_child(_coop_back)
	return v

func show_lobby(waiting: bool, message: String) -> void:
	_lobby.clear()
	_show("coop")
	visible = true
	for button in [_host_btn, _join_btn, _host_role]:
		button.disabled = waiting
		button.focus_mode = Control.FOCUS_NONE if waiting else Control.FOCUS_ALL
	for field in [_join_ip, _join_port, _host_port]:
		field.editable = not waiting
		field.focus_mode = Control.FOCUS_NONE if waiting else Control.FOCUS_ALL
	_coop_back.text = "Отменить подключение" if waiting else "Назад"
	set_coop_status(message)
	if waiting:
		_coop_back.grab_focus()
	else:
		_join_btn.grab_focus()

func _host_coop() -> void:
	var port := _lobby.port(_host_port, _coop_status)
	if port:
		host_requested.emit(port, _host_role.selected, _hard.button_pressed)

func _join_coop() -> void:
	var address := _lobby.address(_join_ip, _coop_status)
	if not address.is_empty():
		var port := _lobby.port(_join_port, _coop_status)
		if port:
			join_requested.emit(address, port)

func set_coop_status(t: String) -> void:
	if _coop_status != null and not _lobby.problem:
		_coop_status.text = t

func _build_campaign() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["camp"] = v
	v.add_child(lbl("Кампания", 26))
	v.add_child(btn("Новая кампания", func(): _show("newcamp")))
	v.add_child(lbl("Продолжить / посмотреть на карте:", 16))
	_save_list = VBoxContainer.new()
	_save_list.add_theme_constant_override("separation", 4)
	var scroll := ScrollContainer.new()
	_navigation.saves = scroll
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.add_child(_save_list)
	v.add_child(scroll)
	_save_btn = btn("Записать итог вылета и сохранить", func(): save_requested.emit())
	_save_btn.visible = campaign_active
	v.add_child(_save_btn)
	_status = lbl("", 13)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(460, 0)
	v.add_child(_status)
	_del_btn = btn("Удалить все кампании", _delete_all)
	_del_btn.custom_minimum_size = Vector2(320, 40)
	v.add_child(_del_btn)
	v.add_child(btn("Назад", _back))
	return v

# Удаление всех кампаний с подтверждением вторым нажатием
func _delete_all() -> void:
	if not _del_arm:
		_del_arm = true
		_del_btn.text = "Удалить ВСЕ кампании и журналы? Нажми ещё раз"
		return
	_del_arm = false
	_del_btn.text = "Удалить все кампании"
	var failed := []
	var removed := []
	var n := Campaign.delete_all_saves(failed, removed)
	if n > 0:
		saves_deleted.emit(removed)
	_save_btn.visible = campaign_active
	var status := tr("Удалено кампаний: %d.") % n if n > 0 else ""
	if not failed.is_empty():
		status += (" " if n > 0 else "") + tr("Не все файлы удалось удалить. Закрой открытые файлы и проверь права доступа.")
	set_status(status if not status.is_empty() else "Сохранений не было.")
	_refresh_saves()

func _build_controls() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_pages["ctr"] = v
	v.add_child(lbl("Настройки управления", 26))
	for a in Bindings.ACTIONS:
		var h := HBoxContainer.new()
		var l := lbl(Bindings.TITLES[a], 14)
		l.custom_minimum_size.x = 250
		h.add_child(l)
		var b := Button.new()
		b.custom_minimum_size.x = 180
		b.pressed.connect(_begin_bind.bind(a))
		h.add_child(b)
		_bind_btns[a] = b
		v.add_child(h)
	var hint := lbl("Нажми «Назначить» и нажми новую клавишу. Esc — отмена.\nМышь (ЛКМ) и джойстик настраиваются в меню F1.", 13)
	v.add_child(hint)
	v.add_child(btn("Сбросить клавиши по умолчанию", func(): bindings.reset_defaults()))
	v.add_child(HSeparator.new())
	var cfg := ConfigFile.new()
	cfg.load(COMFORT_PATH)
	_comfort_row(v, "Общая громкость", _volume, cfg.get_value("comfort", "volume", 100))
	_comfort_row(v, "Вибрация камеры", _vibration, cfg.get_value("comfort", "vibration", 100))
	_apply_comfort(false)
	v.add_child(btn("Назад", _back))
	return v

func _comfort_row(v: VBoxContainer, title: String, box: OptionButton, saved: Variant) -> void:
	var row := HBoxContainer.new()
	var label := lbl(title, 15)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	for value in [0, 25, 50, 75, 100]:
		box.add_item(str(value) + "%", value)
	box.select(box.get_item_index(saved) if saved is int and saved in [0, 25, 50, 75, 100] else 4)
	box.custom_minimum_size.x = 140
	box.item_selected.connect(func(_index): _apply_comfort(true))
	row.add_child(box)
	v.add_child(row)

func _apply_comfort(persist: bool) -> void:
	var volume := _volume.get_selected_id()
	var vibration := _vibration.get_selected_id()
	comfort_changed.emit(volume / 100.0, vibration / 100.0)
	if persist:
		var cfg := ConfigFile.new()
		cfg.set_value("comfort", "volume", volume)
		cfg.set_value("comfort", "vibration", vibration)
		if cfg.save(COMFORT_PATH) != OK:
			push_warning("Не удалось сохранить громкость и вибрацию камеры")

func _begin_bind(a: String) -> void:
	if bindings != null:
		bindings.begin_bind(a)

# Кнопка и Escape идут одним путём, в том числе при ожидании напарника.
func _back() -> void:
	var page := _navigation.page
	if page == "coop":
		if _join_btn.disabled:
			cancel_join.emit()
			return
		_lobby.clear()
	elif page == "ctr" and bindings:
		bindings.cancel_bind()
	elif page == "plan":
		plan_back.emit()
	if _navigation.PARENT.has(page):
		_show(_navigation.PARENT[page])

func _show(which: String) -> void:
	if arena:
		arena.close()
	if balkans and balkans.planning:
		balkans.close()
	_navigation.change(which, get_viewport().gui_get_focus_owner(), _pages)
	_stage.select(which == "main")
	for k in _pages:
		_pages[k].visible = k == which
	plan_open = which == "plan"   # из меню планирования война получает паузу (этап 7)
	if which == "camp":
		_save_btn.visible = campaign_active
		_refresh_saves()
	else:
		# уходим со страницы кампаний — снимаем подтверждение удаления
		if _del_btn != null:
			_del_arm = false
			_del_btn.text = "Удалить все кампании"
	if which == "map" and strat_map != null:
		strat_map.queue_redraw()
	_navigation.enter(_pages)

# Главное меню с начала: сбрасывает страницу на выбор режима (после «Выйти в меню»)
func show_main() -> void:
	_show("main")

func after_retry() -> void:
	_refresh_saves()
	_navigation.enter(_pages)

const SaveTitles = preload("res://save_titles.gd")

func _refresh_saves() -> void:
	for c in _save_list.get_children():
		_save_list.remove_child(c)
		c.free()
	for sname: String in SaveTitles.ordered(Campaign.list_saves()):
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 4)
		_save_list.add_child(h)
		var b := btn(sname, _load_save.bind(sname))
		b.custom_minimum_size = Vector2(370, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		SaveTitles.prepare(b, sname)
		h.add_child(b)
		var m := btn("Карта", _open_map.bind(sname))
		m.custom_minimum_size = Vector2(110, 40)
		h.add_child(m)
		var lg := btn("Журнал", _open_log.bind(sname))
		lg.custom_minimum_size = Vector2(110, 40)
		h.add_child(lg)
		for action in [b, m, lg]:
			action.set_meta("save_name", sname)
	if _save_list.get_child_count() == 0:
		_save_list.add_child(lbl("Пока нет сохранений.", 13))
	# В длинном списке прокручиваются только строки. Кнопки снизу остаются на месте.
	var scroll := _save_list.get_parent() as ScrollContainer
	scroll.custom_minimum_size.y = minf(_save_list.get_combined_minimum_size().y, 304.0)
	scroll.scroll_vertical = 0

func _load_save(sname: String) -> void:
	_select(Mode.CAMPAIGN_LOAD, sname)

# Карта сохранённой войны (шаг 5): читаем сейв во временную кампанию, игру не начинаем
func _open_map(sname: String) -> void:
	var c = Campaign.new()
	if not c.load_save(sname):
		set_status("Не удалось открыть: ", sname)
		return
	_map_info.text = tr("%s · вылетов: %d · %s") % [SaveTitles.full(sname), int(c.state.get("sorties", 0)), c.summary(true)]
	strat_map.set_state(c.state, "")
	_show("map")

# Журнал войны по сохранению (шаг 6): читаем сейв во временную кампанию, игру не начинаем
func _open_log(sname: String) -> void:
	var c = Campaign.new()
	if not c.load_save(sname):
		set_status("Не удалось открыть: ", sname)
		return
	_log_sides.set_campaign(c.state)
	_log_info.text = tr("%s · записей: %d") % [SaveTitles.full(sname), int(c.state.get("log_n", 0))]
	var over_txt: String = Campaign.war_over_text(c.state, true)
	if over_txt != "":
		_log_info.text += "\n" + over_txt
	_navigation.journal.scroll_vertical = 0
	var txt := c.log_text()
	_log_box.text = txt if txt != "" else "Пока ничего не произошло."
	_show("log")

func _build_log() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["log"] = v
	v.add_child(_log_sides.with_title(lbl("Журнал войны", 26)))
	_log_info = lbl("", 14)
	_log_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_info.custom_minimum_size = Vector2(700, 0)
	v.add_child(_log_info)
	var sc := ScrollContainer.new()
	_navigation.journal = sc
	sc.custom_minimum_size = Vector2(860, 440)
	v.add_child(sc)
	_log_box = lbl("", 13)
	_log_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_box.custom_minimum_size = Vector2(820, 0)
	sc.add_child(_log_box)
	v.add_child(btn("Назад", _back))
	return v

func _build_map() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["map"] = v
	strat_map = Map.new()
	v.add_child(strat_map.with_title(lbl("Карта войны", 26)))
	_map_info = lbl("", 14)
	_map_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_info.custom_minimum_size = Vector2(700, 0)
	v.add_child(_map_info)
	strat_map.custom_minimum_size = Vector2(860, 520)
	v.add_child(strat_map)
	v.add_child(btn("Назад", _back))
	return v

func _select(mode: int, save: String) -> void:
	mode_selected.emit(mode, _hard.button_pressed, save)

# Меню планирования (этап 7 плана §10): карта войны с задачами штаба, пауза,
# ускорение войны ×64 и кнопка «ВЫЛЕТ». Открывает его main.gd: после выбора
# кампании и после возврата из вылета (перегон на базу).
func _build_plan() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["plan"] = v
	plan_map = Map.new()
	var header: HBoxContainer = plan_map.with_title(lbl("Меню планирования", 26))
	header.add_theme_constant_override("separation", 10)
	v.add_child(header)
	training_toggle = CheckButton.new()
	training_toggle.name = "TrainingFlights"
	training_toggle.text = "Учебные рейсы  [T]"
	training_toggle.tooltip_text = "Показать маршруты, расписание и налёт двух пилотов"
	training_toggle.focus_mode = Control.FOCUS_ALL
	training_toggle.add_theme_color_override("button_checked_color", Color("65e1d1"))
	training_toggle.add_theme_color_override("font_pressed_color", Color("8de6d6"))
	training_toggle.toggled.connect(_toggle_training)
	header.add_child(training_toggle)
	_plan_region.name = "BalkansGeography"
	_plan_region.text = "Балканы 3D"
	_plan_region.tooltip_text = "Карта и пейзажи Балкан. Просмотр не меняет кампанию."
	_plan_region.custom_minimum_size = Vector2(96, 40)
	header.add_child(_plan_region)
	plan_info = lbl("", 14)
	plan_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	plan_info.custom_minimum_size = Vector2(700, 0)
	v.add_child(plan_info)
	plan_map.custom_minimum_size = Vector2(860, 416)
	plan_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plan_map.planning = true
	plan_map.set_editable(true)   # командирская карта (этап 10): клики — приказы
	plan_map.commander_order.connect(func(uid, order, goal): commander_order.emit(uid, order, goal))
	plan_map.supply_prio.connect(func(uid): supply_prio.emit(uid))
	plan_map.depot_requested.connect(func(idx): depot_requested.emit(idx))
	_chart_row = HBoxContainer.new()
	_chart_row.add_theme_constant_override("separation", 16)
	_chart_row.custom_minimum_size.x = 920
	_chart_row.add_child(plan_map)
	v.add_child(_chart_row)
	training_toggle.button_pressed = OS.get_cmdline_user_args().has("--training-flights")
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	v.add_child(hb)
	ff_label = lbl("", 15)
	ff_label.add_theme_color_override("font_color", Color("b7d9d0"))
	ff_label.custom_minimum_size.x = 250
	ff_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ff_label_refresh()
	hb.add_child(ff_label)
	# ускорение войны на карте планирования: «+» шагает 2→4→8→16→32→64, «Сброс» → ×1
	plan_speed_button = btn("＋ ускорить", _ff_step)
	hb.add_child(plan_speed_button)
	hb.add_child(btn("Сброс", func(): _ff_reset()))
	var save := btn("Сохранить и поставить на паузу", func():
		_ff_reset()
		save_requested.emit())
	save.name = "SavePlan"
	plan_speed_button.custom_minimum_size.x = 154
	hb.get_child(2).custom_minimum_size.x = 118
	save.custom_minimum_size.x = 344
	hb.add_child(save)
	plan_launch_button = btn("ВЫЛЕТ", func(): plan_launch.emit(_hard.button_pressed))
	for key in ["normal", "hover", "pressed"]:
		var primary := StyleBoxFlat.new()
		primary.bg_color = {"normal": Color("26584f"), "hover": Color("337263"), "pressed": Color("18423a")}[key]
		primary.set_corner_radius_all(4)
		plan_launch_button.add_theme_stylebox_override(key, primary)
	v.add_child(plan_launch_button)
	v.add_child(btn("Назад", _back))
	return v

# Окно создания кампании (этап 8 плана §11): ползунки усиления −5…+5 —
# экономика, стартовые армии, размер контролируемой территории. Ползунки
# меняют сам мир (campaign.new_campaign), результат виден в брифинге.
func _build_newcamp() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_pages["newcamp"] = v
	v.add_child(lbl("Новая кампания", 26))
	v.add_child(lbl("Ваша сторона", 16))
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 12)
	for id in [Campaign.Factions.COAST, Campaign.Factions.HIGHLANDS]:
		sides.add_child(FactionChoice.new(id, _new_side))
	v.add_child(sides)
	var hint := lbl("Выбор меняет только название и эмблему. Ваша сторона всегда синяя.", 14)
	hint.add_theme_color_override("font_color", Color("b7d9d0"))
	v.add_child(hint)
	v.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := lbl("Стартовые условия", 16)
	label.custom_minimum_size.x = 360
	row.add_child(label)
	v.add_child(row)
	_new_slider(v, "eco", "Экономика (заводы и склады)")
	_new_slider(v, "army", "Стартовые армии (резерв в тылу)")
	_new_slider(v, "terr", "Территория (контроль узлов у фронта)")
	var preset := preload("res://campaign_profiles.gd").new(_new_sliders)
	row.add_child(preset)
	preset.accessibility_labeled_by_nodes = [preset.get_path_to(label)]
	v.add_child(btn("Создать и в планирование", _create_campaign))
	v.add_child(btn("Назад", _back))
	return v

# Шаг ускорения войны: ×1 → ×2 → ×4 → ×8 → ×16 → ×32 → ×64 (дальше не растёт)
func _toggle_training(on: bool) -> void:
	if on and training == null:
		training = Training.new()
		training.preview_requested.connect(preview_requested.emit)
		training.road_requested.connect(road_requested.emit)
		_chart_row.add_child(training)
		if training.is_node_ready():
			training.update_clock(float(plan_map.state.get("war_clock", 0.0)))
	elif not on and training != null:
		_chart_row.remove_child(training)
		training.queue_free()
		training = null
	_chart_row.custom_minimum_size.x = 1140 if on else 920
	plan_map.training = training
	plan_map.queue_redraw()

# Сначала событие получает активное окно. Закрытие списка
# или диалога не должно одновременно закрывать страницу меню.
func _shortcut_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		_cancel_page()

func _cancel_page() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and focus.is_editing():
		focus.unedit()
	elif showroom.visible:
		showroom.close()
	elif balkans:
		balkans.go_back()
	elif _navigation.page == "ctr" and bindings and not bindings.binding.is_empty():
		bindings.cancel_bind()
	elif not _navigation.PARENT.has(_navigation.page) or not _pages[_navigation.page].is_visible_in_tree():
		return
	elif _del_arm:
		_del_arm = false
		_del_btn.text = "Удалить все кампании"
	else:
		_back()
	get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey:
		return
	if not event.pressed or event.echo or event.alt_pressed or event.ctrl_pressed or event.meta_pressed:
		return
	if _navigation.scroll_log(event.keycode):
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
		_cancel_page()
		return
	if plan_open and not balkans and (event.keycode == KEY_T or event.physical_keycode == KEY_T):
		training_toggle.button_pressed = not training_toggle.button_pressed
		get_viewport().set_input_as_handled()

func _ff_step() -> void:
	ff_mult = mini(ff_mult * 2 if ff_mult > 0 else 2, 64)
	_ff_label_refresh()

func _ff_reset() -> void:
	ff_mult = 1
	_ff_label_refresh()

func _ff_label_refresh() -> void:
	ff_label.text = tr("Время кампании на паузе") if ff_mult <= 1 \
		else tr("%d мин кампании за секунду") % ff_mult

# Выбор машины (подготовка к Су-25СМ3/Су-30): список из aircraft.gd
func _inspect_aircraft(id: int) -> void:
	var path := Aircraft.showroom(id)
	if not path.is_empty() and _pages.main.is_visible_in_tree():
		_previous = _inspect_30 if id == Aircraft.Id.SU30 else _inspect
		showroom.open(path)

func _aircraft_option() -> OptionButton:
	var ob := OptionButton.new()
	ob.name = "Aircraft"
	for id in Aircraft.REGISTRY:
		var ready := Aircraft.is_ready(id)
		ob.add_item(Aircraft.title(id) if ready else Aircraft.info(id).preview_title, id)
		ob.set_item_disabled(ob.item_count - 1, not ready and not Aircraft.info(id).has("showroom"))
	ob.selected = ob.get_item_index(Aircraft.current)
	ob.custom_minimum_size = Vector2(264, 40)
	ob.item_selected.connect(func(idx: int):
		var id := ob.get_item_id(idx)
		if not Aircraft.is_ready(id):
			ob.select(ob.get_item_index(Aircraft.current))
			_inspect_aircraft(id)
			return
		Aircraft.select(id)
		set_status(tr(Aircraft.title())))
	return ob

func _create_campaign() -> void:
	var choice := _new_side.get_pressed_button() as FactionChoice
	campaign_created.emit(int(_new_sliders["eco"].value), int(_new_sliders["army"].value),
		int(_new_sliders["terr"].value), choice.id)

func _new_slider(v: VBoxContainer, key: String, title: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name_lbl := lbl(title, 13)
	name_lbl.custom_minimum_size = Vector2(360, 0)
	row.add_child(name_lbl)
	var sl := HSlider.new()
	sl.min_value = -5
	sl.max_value = 5
	sl.step = 1
	sl.value = 0
	sl.custom_minimum_size = Vector2(220, 24)
	row.add_child(sl)
	sl.accessibility_labeled_by_nodes = [sl.get_path_to(name_lbl)]
	var val := lbl("0", 13)
	val.custom_minimum_size = Vector2(40, 0)
	row.add_child(val)
	sl.value_changed.connect(func(x: float): val.text = "0" if x == 0 else "%+d" % int(x))
	v.add_child(row)
	_new_sliders[key] = sl
	_new_vals[key] = val

func show_plan(st: Dictionary, info := "") -> void:
	_show("plan")
	set_plan_data(st, info)

# Обновление карты и сводки в открытом планировании (при изменении кампании)
func set_plan_data(st: Dictionary, info: String) -> void:
	if plan_open:
		var ended: bool = not st.get("over", {}).is_empty()
		if plan_launch_button.disabled != ended or plan_speed_button.disabled != ended:
			for button in [plan_launch_button, plan_speed_button]:
				button.disabled = ended
				button.focus_mode = Control.FOCUS_NONE if ended else Control.FOCUS_ALL
			_navigation.enter(_pages)
		if plan_map.editable == ended:
			plan_map.set_editable(not ended)
		plan_map.set_state(st, "")
		plan_info.text = info
		if training:
			training.update_clock(float(st.get("war_clock", 0.0)))

# Закрыть планирование без старта страницы (main.gd — перед вылетом)
func close_plan() -> void:
	plan_open = false
	visible = false

func set_status(t: String, save_name := "") -> void:
	_status_key = t if not save_name.is_empty() else ""
	_status_name = save_name
	_status.text = tr(t) + save_name if not save_name.is_empty() else t

func lbl(t: String, s: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", s)
	return l

func btn(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size = Vector2(320, 40)
	b.pressed.connect(cb)
	return b

func _process(_d: float) -> void:
	if not visible:
		return
	if _pages["ctr"].visible and bindings != null:
		for a in Bindings.ACTIONS:
			var b: Button = _bind_btns[a]
			b.text = "Нажмите клавишу…" if bindings.binding == a else tr("Назначить (%s)") % bindings.label(a)
