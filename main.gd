extends Node3D
# Ми-24 от первого лица. Точка сборки: создаёт модули и роутит события ввода.
# Симуляция — sim.gd (шагается словарями действий), локальная картина — view.gd,
# ввод -> действия роли — roles.gd, транспорт коопа — net.gd, декорации — world.gd.
# Физика полёта живёт в heli.gd. Файл не должен обрастать логикой: новое — в модули.

const Roles = preload("res://roles.gd")
const Net = preload("res://net.gd")
const Sim = preload("res://sim.gd")
const World = preload("res://world.gd")
const View = preload("res://view.gd")
const Menu = preload("res://menu.gd")
const GameClock = preload("res://game_clock.gd")
const Campaign = preload("res://campaign.gd")
const Traffic = preload("res://training_traffic.gd")

const WORLD_SEED := 12345                  # общий seed: у всех клиентов мир одинаковый

var sim
var world
var roles
var net
var join_dialog
var _idle := preload("res://menu_idle.gd").new()
var traffic: Traffic
var watch
var view
var menu                           # menu.gd — главное меню (стартовый экран)
var campaign:
	set(value):
		if campaign != null:
			campaign.save_finished.disconnect(_on_save_finished)
		campaign = value
		_ff_acc = 0.0
		if campaign != null:
			campaign.save_finished.connect(_on_save_finished)
		if menu != null:
			menu.retry_save.hide()
			menu._ff_reset()
var started := false               # игра стоит, пока в главном меню не выбран режим
var hardcore := false              # хардкор (шаг 6): без меток; карта войны — в режиме разведки
var time_k := 1.0                  # ускорение времени (R): 1 — обычно, 2 — весь мир вдвое быстрее

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_idle.set_background(what == NOTIFICATION_APPLICATION_FOCUS_OUT)

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--split-preview="):
			var preview = load("res://split/preview.gd").new()
			process_mode = PROCESS_MODE_DISABLED
			preview.process_mode = PROCESS_MODE_ALWAYS
			add_child(preview)
			preview.start(arg.trim_prefix("--split-preview="))
			await preview.finished
			preview.queue_free()
			await get_tree().process_frame
			process_mode = PROCESS_MODE_INHERIT
			break
	sim = Sim.new()
	add_child(sim)
	world = World.new()
	add_child(world)
	world.build(WORLD_SEED)
	sim.spawn(WORLD_SEED)
	roles = Roles.new()
	view = View.new()
	add_child(view)
	net = Net.new()
	net.name = "Net"
	net.sim = sim
	add_child(net)
	view.net = net
	net.view = view
	# меню HUD строится в setup() и читает game.net — net должен существовать раньше
	view.setup(sim, roles.ctl)
	# попадания в постройки: AABB зданий — в оружие (seed детерминирован, у всех одинаково)
	sim.weapons.building_boxes = world.building_boxes
	# «Выйти в меню» из HUD: to_menu живёт в main.gd
	view.hud.main_ref = self
	# главное меню (стартовый экран): выбор режима, кампания, настройки управления
	menu = Menu.new()
	menu.bindings = roles.bindings
	menu.comfort_changed.connect(view.set_comfort)
	view.hud.add_child(menu)
	view.bind_menu(menu)
	traffic = Traffic.new()
	add_child(traffic)
	menu.visibility_changed.connect(traffic.clear)
	menu.preview_requested.connect(_watch_flight)
	menu.road_requested.connect(_watch_flight.bind(0, true))
	menu.retry_save.reparent(view.hud, false)
	menu.retry_save.pressed.connect(_retry_save)
	join_dialog = preload("res://campaign_guard.gd").new()
	add_child(join_dialog)
	join_dialog.bind(self)
	menu.mode_selected.connect(join_dialog.change_mode)
	menu.quit_requested.connect(join_dialog.request_quit)
	menu.join_requested.connect(join_coop)
	menu.cancel_join.connect(leave_coop)
	menu.host_requested.connect(join_dialog.host)
	menu.save_requested.connect(_on_campaign_save)
	menu.saves_deleted.connect(_on_saves_deleted)
	menu.plan_launch.connect(_on_plan_launch)
	menu.plan_back.connect(_on_plan_back)
	menu.campaign_created.connect(join_dialog.create)
	menu.commander_order.connect(_on_commander_order)
	menu.supply_prio.connect(_on_supply_prio)
	menu.depot_requested.connect(_on_depot_requested)
	# мир до выбора режима — стандартная расстановка; клиент получит мир хоста событием "w"
	_update_world_info()
	sim.heli.crashed.connect(func(m: String): view.hud.crash_msg = m)
	sim.heli.reset_done.connect(func(): view.hud.crash_msg = "")
	net.state_changed.connect(_on_net_state)
	net.world_ready.connect(_on_world_ready)
	net.connection_ended.connect(_open_lobby)
	net.crash_msg_changed.connect(func(m: String): view.hud.crash_msg = m)
	# карта войны клиенту (этап 12): дельты "cm" + приказы клиента-наблюдателя хосту
	net.order_cb = _on_remote_order
	net.campaign_changed.connect(_on_campaign_changed)
	# доставки конвоев (шаг 3): хост записывает груз в кампанию и обновляет б/к полков
	sim.targets.supply_arrived.connect(_on_supply_arrived)
	# уничтожение конвоя вживую (такты войны): груз потерян сразу, а не в конце вылета
	sim.targets.destroyed.connect(_on_target_destroyed)
	# мышь свободна, пока на стартовом экране не выбран режим
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# до начала игры — только меню: без звука вертолёта и без игрового интерфейса
	view.set_audio(false)
	view.hud.show_game_ui(false)
	_idle.bind(self)

# Выбор режима из главного меню (menu.gd); режим хоста авторитетен в коопе — клиент не интегрирует heli.
# Клиент может выбрать что угодно: мир (полки/кампанию) он получит от хоста событием "w" (net.gd).
func _on_mode_selected(mode: int, hard: bool, save: String) -> void:
	if started:
		return
	match mode:
		menu.Mode.BATTLE:
			_leave_campaign()
			_begin(hard)
			_apply_world(sim.targets.battle_specs(WORLD_SEED), {})
		menu.Mode.CAMPAIGN_LOAD:
			var c := Campaign.new()
			if not c.load_save(save, true):
				menu.set_status("Не удалось загрузить: ", save)
				return
			if not c.war_over().is_empty():
				# война окончена (этап 6): экран итога — карта/журнал из меню, вылетов больше нет
				menu.set_status(c.war_over_text(c.state, true) + tr(" · карта и журнал доступны из меню"))
				return
			campaign = c
			_war_over_seen = false
			menu.campaign_active = true
			_push_campaign()
			_planning_ui(true)
			menu.show_plan(campaign.state, tr("Кампания загружена · ") + campaign.summary(true))

# Меню планирования (этап 7): план_экран поверх игры или до её начала —
# без звука и приборов, курсор виден
func _normal_time() -> void:
	time_k = 1.0
	Engine.time_scale = time_k
	view.hud.time_k = time_k

func _planning_ui(on: bool) -> void:
	if on:
		_normal_time()
		if view.hud.menu_open:
			view.hud.toggle_menu()
		view.hud.open_start()
		menu._ff_reset()
		_ff_acc = 0.0
		_crash_t = 0.0
	else:
		view.hud.close_start()
	menu.visible = on
	view.set_audio(not on)
	view.hud.show_game_ui(not on)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED

# «Создать и в планирование» (этап 8): ползунки усиления задают стартовый мир
func _on_campaign_created(eco: int, army: int, terr: int, player_faction := Campaign.Factions.COAST) -> void:
	# новую кампанию можно создать и когда прежняя война закончилась (после
	# экрана итога кнопка «Создать и в планирование» молчала — started уже true)
	if started and campaign != null and campaign.war_over().is_empty():
		return
	campaign = Campaign.new()
	campaign.new_campaign(WORLD_SEED, eco, army, terr, player_faction)
	_war_over_seen = false
	menu.campaign_active = true
	campaign.refresh_tasks()
	_push_campaign()
	_planning_ui(true)
	menu.show_plan(campaign.state, campaign.start_brief()
		+ " · " + (tr("сохранена") if campaign.save() else tr("НЕ сохранена")) + " · " + campaign.summary(true))

# Командирская карта (этап 10): приказы полкам, приоритет подвоза, закладка складов.
# Клиент-наблюдатель (этап 12) шлёт приказ хосту; ошибки применяет хост у себя.
# Ошибки — в строку статуса меню; карта и сводка обновятся ближайшим пушем планирования.
func _on_commander_order(uid: int, order: String, goal) -> void:
	if campaign == null:
		if net.is_client():
			net.send_order("order", uid, order, goal)
			menu.set_status(tr("Приказ отправлен командиру (хосту)."))
		return
	var err: String = campaign.commander_order(uid, order, goal)
	if err != "":
		menu.set_status(tr("Командир: ") + err)
	_push_campaign()

func _on_supply_prio(uid: int) -> void:
	if campaign == null:
		if net.is_client():
			net.send_order("prio", uid, "", null)
		return
	var err: String = campaign.toggle_supply_prio(uid)
	if err != "":
		menu.set_status(tr("Командир: ") + err)
	_push_campaign()

func _on_depot_requested(node_idx: int) -> void:
	if campaign == null:
		if net.is_client():
			net.send_order("depot", node_idx, "", null)
		return
	var err: String = campaign.build_depot(node_idx)
	if err != "":
		menu.set_status(tr("Командир: ") + err)
	_push_campaign()

# После возврата с базы «Назад» завершает сеанс, но оставляет кампанию для записи.
func _on_plan_back() -> void:
	if started:
		to_menu()

# «ВЫЛЕТ» из меню планирования: мир стартует/пересобирается по состоянию кампании
func _on_plan_launch(hard: bool) -> void:
	if campaign == null or net.is_client() or campaign.sortie_pending or not campaign.war_over().is_empty():
		return
	menu._ff_reset()
	_ff_acc = 0.0
	campaign.sortie_pending = true
	menu.close_plan()
	if not started:
		_begin(hard)
	else:
		_planning_ui(false)
	_apply_world(campaign.build_specs(), campaign.ammo_factors())
	menu.set_status(tr("Вылет · ") + campaign.summary(true))

# При возврате в меню ещё можно записать итог. Отделяем кампанию только
# при выборе отдельной игры, до загрузки её мира и запуска часов.
func _leave_campaign() -> void:
	if campaign == null:
		return
	campaign = null
	menu.campaign_active = false
	menu.set_status("")
	world.spawn_structures([])

func _begin(hard: bool) -> void:
	_idle.restore()
	view.start_session(Roles.Seat.PILOT if net.is_solo() else net.role)
	if view.cockpit and view.cockpit.flight_display:
		if view.cockpit.flight_display.map_open:
			view.cockpit.toggle_panel_map()
		view.cockpit.flight_display.reset_page()
		if view.cockpit.knee:
			view.cockpit.knee.hide()
			view.cockpit.knee_map.reset_page()
			view.cockpit.knee_map.toggle_page()
	started = true
	hardcore = hard
	sim.heli.set_hardcore(hard)
	view.hardcore = hard
	view.hud.close_start()
	view.set_audio(true)
	view.hud.show_game_ui(true)
	menu.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# Пока не пришёл мир, местная кампания остаётся на паузе. При отказе
# или отмене её по-прежнему можно сохранить из меню кампании.
func join_coop(ip: String, port: int) -> void:
	if net.is_client():
		return
	join_dialog.join(ip, port)

func _connect_to_host(ip: String, port: int) -> void:
	if started:
		to_menu()
	menu._join_ip.text = ip
	menu._join_port.text = str(port)
	net.join_game(ip, port)
	menu.show_lobby(net.is_client(), net.status_text())

func _on_net_state() -> void:
	if net.is_solo():
		time_k = Engine.time_scale
		view.hud.time_k = time_k
	if net.state == Net.State.CONNECTING:
		menu.set_coop_status(net.status_text())
		return
	view.set_seat(net.role)
	if net.mode == Net.Mode.HOST and net.state == Net.State.IN_GAME:
		_push_campaign()

func _on_world_ready(structures: Array, hard: bool) -> void:
	_leave_campaign()
	world.spawn_structures(structures)
	view.hud.crash_msg = ""
	if not started:
		menu.show_lobby(false, net.status_text())
		_begin(hard)

func leave_coop() -> void:
	net.leave()
	_open_lobby()

func _open_lobby() -> void:
	if started:
		to_menu()
	menu.show_lobby(false, net.status_text())

# Создание кооп-игры из главного меню (menu.gd): хост выбирает место — пилот,
# стрелок или командир-наблюдатель (этап 12: без вертолёта, командует с карты)
func _on_menu_host(port: int, seat: int, hard: bool) -> void:
	if started:
		return
	if not net.host_game(port, seat):
		menu.set_coop_status(net.status_text())
		return
	# Порт уже открыт. Готовим мир до обработки сетевых событий следующего кадра.
	_leave_campaign()
	_begin(hard)
	_apply_world(sim.targets.battle_specs(WORLD_SEED), {})
	menu.set_coop_status(net.status_text())

# «Выйти в меню» из меню в игре: разорвать кооп и вернуться на стартовый экран
func to_menu() -> void:
	if campaign == null:
		world.spawn_structures([])
	net.leave()
	started = false
	_crash_t = 0.0
	_normal_time()
	if view.hud.menu_open:
		view.hud.toggle_menu()
	view.hud.crash_msg = ""
	view.hud.open_start()
	view.set_audio(false)
	view.hud.show_game_ui(false)
	menu.visible = true
	menu.show_main()
	view.reset_view()
	sim.heli.reset()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# Доставка конвоя (шаг 3): груз в депо или полк; б/к полка обновляем сразу.
# На клиенте и вне кампании — только визуал конвоя, груза нет.
func _on_supply_arrived(ammo: float, fuel: float, dest_reg: int, dest_depot: int, conv_uid: int) -> void:
	if campaign == null or net.is_client():
		return
	if dest_depot >= 0:
		campaign.deliver_depot(dest_depot, ammo)
	if dest_reg >= 0:
		campaign.deliver_regiment(dest_reg, ammo, fuel)
		sim.opfor.ammo_factor = campaign.ammo_factors()
	# конвой доехал: убираем его из войны и из мира для поздних клиентов
	campaign.convoy_done(conv_uid)
	_forget_convoy_spec(conv_uid)
	_push_campaign()

# Уничтоженный вживую конвой (такты войны): груз потерян сразу (только хост),
# спек уходит из мира для новых клиентов
func _on_target_destroyed(id: int, _killer: int) -> void:
	if id < 0 or id >= sim.targets.targets.size():
		return
	var tg = sim.targets.targets[id]
	if str(tg.kind) != "convoy":
		return
	if campaign != null and not net.is_client():
		campaign.convoy_lost(int(tg.uid))
		_push_campaign()
	_forget_convoy_spec(int(tg.uid))

# Убрать конвой из specs_used (payload события "w" для поздно зашедшего клиента)
func _forget_convoy_spec(uid: int) -> void:
	var kept: Array = []
	for sp in sim.targets.specs_used:
		if not (sp is Dictionary and sp.has("kind") and str(sp["kind"]) == "convoy" and int(sp.get("uid", -1)) == uid):
			kept.append(sp)
	if kept.size() != sim.targets.specs_used.size():
		sim.targets.specs_used = kept
		_update_world_info()

func _apply_world(specs: Array, factors: Dictionary = {}) -> void:
	sim.targets.load_world(WORLD_SEED, specs)
	sim.opfor.ammo_factor = factors
	sim.opfor.shots = {}
	_update_world_info()
	net.resend_world()
	if net.mode == Net.Mode.HOST:
		_push_campaign()
	# постройки структур войны в мире (депо/заводы/аэродромы у обеих сторон):
	# раньше они были только отметками на карте, у врага на базе не было ничего
	if campaign != null and world != null:
		world.spawn_structures(campaign.state.get("structures", []))

func _update_world_info() -> void:
	var specs: Array = []
	for sp in sim.targets.specs_used:
		if sp.has("kind"):
			specs.append(sp)   # депо/завод/конвой уже JSON-совместимы
		else:
			specs.append({"side": int(sp["side"]), "type": str(sp["type"]), "center": _spec_xy(sp["center"]),
				"units": sp.get("units", []), "uid": int(sp.get("uid", -1)), "fuel": float(sp.get("fuel", 1.0)),
				"morale": float(sp.get("morale", 1.0)), "fatigue": float(sp.get("fatigue", 0.0)),
				"order": str(sp.get("order", ""))})
			if sp.has("goal"):
				specs[-1]["goal"] = sp["goal"]
	net.world_info = JSON.stringify({"seed": int(sim.targets.seed_used), "specs": specs,
		"structures": campaign.state.get("structures", []) if campaign != null else [], "hard": hardcore})

func _spec_xy(c) -> Array:
	if c is Vector2:
		return [c.x, c.y]
	return [c[0], c[1]]

# Итог вылета кампании (кнопка в меню): считает только хост — клиент авторитетен снапшотами
func _on_saves_deleted(slots: Array) -> void:
	if campaign == null or campaign.save_name() not in slots:
		return
	# Если удалили кампанию из планирования, завершаем и старый сеанс.
	if started:
		to_menu()
		menu._show("camp")
	campaign = null
	menu.campaign_active = false
	if world._structs_root != null:
		world.spawn_structures([])

func _finish_sortie() -> void:
	if campaign.sortie_pending:
		campaign.last_losses = campaign.record_outcome(sim.targets, sim.opfor.take_shots())
		campaign.sortie_pending = false

func _save_before_leaving() -> bool:
	if not campaign.sortie_pending:
		return campaign.save()
	if not campaign.save_before_leaving(sim.targets, sim.opfor.shots):
		return false
	sim.opfor.take_shots()
	return true

func _on_campaign_save() -> void:
	if campaign == null or net.is_client():
		menu.set_status(tr("Итог вылета записывает хост кампании."))
		return
	_finish_sortie()
	var dead: int = campaign.last_losses
	var ok: bool = campaign.save()
	_push_campaign()
	if menu.plan_open:
		menu.plan_info.text = (tr("сохранено") if ok else tr("НЕ сохранено")) + " · " + campaign.summary(true)
		return
	menu.set_status(tr("Итог записан: потерь %d · %s · %s · %s") % [dead, campaign.summary(true), campaign.title(), tr("сохранено") if ok else tr("НЕ сохранено")])

# ---------------------------------------------------------------- ввод

func _input(e: InputEvent) -> void:
	# режим перепривязки клавиши в главном меню: глотаем клавиши, чтобы не дёргать игру
	if e is InputEventKey and roles.bindings.feed(e):
		get_viewport().set_input_as_handled()
		return
	if view.hud.start_open or view.hud.menu_open:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# у стрелка мышью водит пушку только при зажатой ПКМ (камера из пушки); в свободном обзоре — голова;
		# у пилота мышь по умолчанию управляет вертолётом (виртуальная ручка)
		if view.is_gun_sight():
			roles.add_gun_aim(e.relative, view.gun_sens())
		elif view.free_look:
			view.apply_look(e.relative)
		elif view.seat == Roles.Seat.PILOT:
			roles.add_pilot_stick(e.relative)
		else:
			view.apply_look(e.relative)
	elif e is InputEventMouseButton and e.pressed:
		view.handle_button(e)
	elif e is InputEventKey and e.pressed and not e.echo:
		# левый Alt — переключение свободного обзора (правый не трогаем: int(location) == 2)
		if e.keycode == KEY_ALT and int(e.location) != 2:
			view.toggle_free_look()
			get_viewport().set_input_as_handled()
		elif e.keycode == KEY_TAB and net.is_solo():
			view.cycle_seat()
			get_viewport().set_input_as_handled()

func _unhandled_input(e: InputEvent) -> void:
	if view.hud.start_open:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		if view.hud.menu_open:
			if e.keycode == KEY_ESCAPE or (e.keycode == KEY_F1 and not get_viewport().gui_get_focus_owner() is LineEdit):
				view.hud.toggle_menu()
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		if started and view.seat == Roles.Seat.PILOT \
				and view.cockpit and view.cockpit.flight_display and roles.bindings.keys.find_key(e.keycode) == null:
			var display = view.cockpit.flight_display
			match e.keycode:
				KEY_F6:
					if view.cockpit.knee and view.cockpit.knee.visible:
						view.cockpit.toggle_knee()
					view.cockpit.toggle_panel_map()
				KEY_F7:
					if view.cockpit.knee and view.cockpit.knee.visible:
						view.cockpit.knee_map.zoom_map()
					elif display.map_open:
						display.zoom_map()
				KEY_F8:
					view.cockpit.toggle_knee()
		if e.keycode == KEY_R and not net.is_client():
			# ускорение времени ×2 (весь мир: вертолёт, техника, снаряды, эффекты).
			# Респавн переехал в меню F1; клиенту ускорение приходит со снапшотами.
			time_k = 2.0 if time_k < 1.5 else 1.0
			Engine.time_scale = time_k
			view.hud.time_k = time_k
		elif e.keycode == KEY_F1 or e.keycode == KEY_ESCAPE:
			view.hud.toggle_menu()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if view.hud.menu_open else Input.MOUSE_MODE_CAPTURED
		elif e.keycode == KEY_C:
			view.reset_view()
		elif e.keycode == KEY_M:
			view.hud.toggle_terrain_map()
		elif e.keycode == KEY_N:
			view.toggle_fx()
		elif e.keycode == KEY_X:
			view.reset_head_stats()
		elif e.keycode == KEY_F4:
			view.hud.show_panel = not view.hud.show_panel
		elif e.keycode == KEY_F5 and net.is_solo():
			sim.respawn()
		elif e.keycode >= KEY_1 and e.keycode <= KEY_5 and OS.is_debug_build() and net.is_solo():
			# отладка боевой модели: 1—5 — урон узлам (ДВ ЛЕВ, ДВ ПРАВ, РОТОР, ХВОСТ, ТУРЕЛЬ)
			sim.heli.dmg.hit(e.keycode - KEY_1, 100.0)

# ---------------------------------------------------------------- шаги

func _physics_process(dt: float) -> void:
	# в соло меню ставит игру на паузу; меню хоста в коопе паузит всех (снапшоты стоят,
	# клиент замирает); своё меню клиента игру не останавливает — гасится только его локальный ввод
	if not started or menu.plan_open or (view.hud.menu_open and not net.is_client()):
		return
	if view.cockpit:
		view.cockpit.set_gun_pose(sim.weapons.gun_yaw, sim.weapons.gun_pitch)   # до step: пуля летит из дула текущей наводки
	# стабилизатор (T): только у стрелка и только в камере пушки; у пилота стабилизатора нет
	var stab_active: bool = roles.stab_on and not sim.heli.is_crashed \
		and view.seat == Roles.Seat.GUNNER and view.is_gun_sight()
	var stab_comp: Vector2 = view.stab_compensation(dt, stab_active)   # view нетипизирован — вывод типа недоступен, аннотация обязательна
	roles.add_stab(stab_comp)
	var actions: Dictionary = roles.actions(dt, view.seat, net.is_solo())
	if view.hud.menu_open and net.is_client():
		# меню открыто: локальный игрок ничего не делает, но сеть и накат снапшотов живут
		actions["pilot_active"] = false
		actions["rocket"] = false
		actions["cannon"] = false
		actions["reset_pad"] = false
		actions["aim"] = Vector2.ZERO
	net.step(dt, actions, sim)
	_war_ticks(dt)

# Такты войны (этап 1 плана global-campaign-plan.md): война идёт сама, пока идёт
# вылет — производство, казна, отдых полков и конвои без привязки к вылету.
# Считает только хост (клиент — авторитет снапшотов); новые конвои спавним в живой
# мир и уезжают клиенту событием "cv". В меню F1 симуляция стоит — такты тоже.
# Этапы 2–3: в такт уходят живые позиции полков и позиция игрока — стыки вдали
# от игрока решаются упрощённо, узлы дорог захватываются по живым позициям.
func _war_ticks(dt: float) -> void:
	if campaign == null or net.is_client() or not campaign.war_over().is_empty():
		return
	if menu != null and menu.plan_open:
		return   # меню планирования (этап 7): война на паузе — такты даёт кнопка ускорения
	for sp in campaign.war_tick(dt, sim.targets.clock, _war_live_regs(), _player_pos()):
		_spawn_convoy_spec(sp)
	# война кончилась на такте (этап 6): сейв и статус — один раз, дальше такты стоят
	_war_over_note()
	_push_campaign(_war_over_seen)

# Дельта карты войны клиенту (этап 12): вызывается после любого изменения
# состояния кампании — такты, приказы, конвои, итоги. Тяжёлого нет: net сам
# отбирает только изменившиеся ключи (push_campaign).
func _push_campaign(immediate := true) -> void:
	if campaign == null or net.is_client():
		return
	# Обновляем сводку по изменению кампании, не затираем брифинг на паузе.
	if menu != null and menu.plan_open:
		menu.set_plan_data(campaign.state, campaign.summary(true))
	net.push_campaign(campaign.map_view, immediate)

# Клиент: применена дельта карты войны — обновить открытое планирование
func _on_campaign_changed() -> void:
	if menu != null and menu.plan_open:
		menu.set_plan_data(net.campaign_view,
			tr("Карта войны от хоста · ") + str(net.campaign_view.get("sum", "")))

# Приказ клиента-наблюдателя (этап 12): хост применяет у себя и отвечает дельтой
func _on_remote_order(kind: String, uid: int, order, goal) -> void:
	match kind:
		"order":
			_on_commander_order(uid, str(order), goal)
		"prio":
			_on_supply_prio(uid)
		"depot":
			_on_depot_requested(uid)
	_push_campaign()

# Живые позиции полков текущего вылета для тактов войны/планирования ({uid, x, y})
func _war_live_regs() -> Array:
	var live_regs: Array = []
	for reg in sim.targets.regiments:
		if int(reg.uid) >= 0 and reg.alive_now:
			live_regs.append({"uid": int(reg.uid), "x": reg.center.x, "y": reg.center.y})
	return live_regs

func _player_pos():
	if sim.heli == null:
		return null
	return Vector2(sim.heli.pos.x, sim.heli.pos.z)

# Новый конвой такта войны: в живой мир + клиенту событием "cv"
func _spawn_convoy_spec(sp: Dictionary) -> void:
	sim.targets.spawn_convoy(sp)
	net.send_convoy(sp)
	_update_world_info()

# Повторяем только запись на диск, не подводим итоги ещё раз.
func _on_save_finished(ok: bool) -> void:
	# Сохраняются только завершённые минуты. Продолжение должно совпадать с загрузкой.
	if ok and menu.plan_open:
		_ff_acc = 0.0
	# В полёте повтор находится в самом окне. После отмены вылет продолжается.
	menu.retry_save.visible = not ok and not (started and campaign.sortie_pending)

func _retry_save() -> void:
	if campaign != null and not net.is_client() and _save_before_leaving():
		if menu.plan_open:
			menu.plan_info.text = tr("сохранено") + " · " + campaign.summary(true)
		menu.set_status(tr("сохранено"))
		menu.after_retry()

# Конец войны (этап 6): первый такт/ускорение с итогом — автосейв и статус
func _war_over_note() -> void:
	if campaign == null or net.is_client() or _war_over_seen:
		return
	if campaign.war_over().is_empty():
		return
	_war_over_seen = true
	_finish_sortie()
	_normal_time()
	menu._ff_reset()
	_ff_acc = 0.0
	var ok: bool = campaign.save()
	menu.set_status(campaign.war_over_text(campaign.state, true) + (" · " + tr("сохранено") if ok else " · " + tr("НЕ сохранено")))

var _war_over_seen := false       # конец войны уже отмечен (сейв и статус)

# Капитуляция с карты войны (hud.sur_btn, только хост кампании): добровольное поражение
func campaign_surrender() -> void:
	if campaign == null or net.is_client() or not campaign.war_over().is_empty():
		return
	campaign.surrender()
	_war_over_note()
	_push_campaign()

# Возврат в планирование из вылета (этап 7, hud.plan_btn): проверка «не под огнём
# и на своей территории», перегон вертолёта на ближайшую дружественную базу без
# симуляции полёта (war_clock идёт, такты пачкой), затем снова меню планирования
func campaign_return_to_planning() -> void:
	if not started or menu.plan_open:
		return
	if campaign == null or net.is_client() or not campaign.war_over().is_empty():
		return
	if sim.heli == null or sim.heli.is_crashed:
		menu.set_status(tr("Возврат недоступен: вертолёт разбит"))
		return
	var hp: Vector2 = _player_pos()
	if not campaign.can_plan(hp, _war_live_regs()):
		menu.set_status(tr("Возврат недоступен: вражеская территория или по вертолёту ведут огонь"))
		return
	# Завершаем вылет в памяти до перегона. Запись на диск остаётся явной.
	_finish_sortie()
	var dest: Vector2 = campaign.transit_dest(hp)
	for sp in campaign.transit_home(hp):
		_spawn_convoy_spec(sp)
	sim.heli.reset(Vector3(dest.x, sim.heli.SPAWN.y, dest.y))
	_war_over_note()
	campaign.refresh_tasks()
	_push_campaign()
	_planning_ui(true)
	menu.show_plan(campaign.state, tr("Вертолёт на базе. ") + campaign.summary(true))

var _menu_t := 0.0                 # накопитель: карта/журнал в меню обновляются 5 раз/с
var _ff_acc := 0.0                 # накопитель ускорения войны (этап 7): 64 такта/с реального времени

func _watch_flight(i: int, road := false) -> void:
	if watch != null or not menu.plan_open or not menu.training or not menu.visible:
		return
	watch = preload("res://courier/watch.gd").new() if road else preload("res://training_watch.gd").new()
	add_child(watch)
	watch.closed.connect(func(): watch = null)
	_idle.bind_watch(watch)
	watch.open(i, menu, world, view.cam, [view.cockpit, sim.targets, world._structs_root])

func _process(d: float) -> void:
	if watch != null:
		return
	if not menu.visible:
		view.update(d)
		if menu.training:
			var state: Dictionary = net.campaign_view if net.is_client() else (campaign.state if campaign else {})
			traffic.follow(state, view.cam, net.is_client(), d)
	# стриминг рельефа (этап 11): чанки строятся/выгружаются вокруг игрока
	if world != null and sim != null and sim.heli != null:
		var center: Vector3 = view.obs_pos if view.seat == Roles.Seat.OBSERVER else sim.heli.pos
		world.stream(Vector2(center.x, center.z))
	# потеря вертолёта в кампании: через пару секунд после крушения — возврат
	# на карту планирования (итог вылета записывается, машина перегоняется на базу)
	if started and not menu.plan_open and not view.hud.menu_open and campaign != null and not net.is_client() and sim != null and sim.heli != null:
		if sim.heli.is_crashed and campaign.war_over().is_empty():
			_crash_t += d
			if _crash_t >= 2.0:
				_crash_t = 0.0
				_lost_return()
		else:
			_crash_t = 0.0
	# планирование: ускорение войны и карта/сводка в меню F1
	_plan_tick(d)
	_menu_ui_tick(d)

var _crash_t := 0.0             # секунды с момента крушения

# Возврат в планирование после потери вертолёта: итог записывается сразу,
# перегон на ближайшую свою базу — без симуляции (машина разбита)
func _lost_return() -> void:
	if campaign == null or net.is_client() or not campaign.war_over().is_empty():
		return
	_finish_sortie()
	campaign.save()
	_war_over_note()
	campaign.refresh_tasks()
	var dest: Vector2 = campaign.transit_dest(_player_pos())
	sim.heli.reset(Vector3(dest.x, sim.heli.SPAWN.y, dest.y))
	_apply_world(campaign.build_specs(), campaign.ammo_factors())
	_planning_ui(true)
	menu.show_plan(campaign.state, tr("Вертолёт потерян. ") + campaign.summary(true))

# Планирование: такты ускорения (этап 7, «＋ ускорить» ×2…×64) и обновление
# карты/сводки 5 раз/с; вызывается из _process
func _plan_tick(d: float) -> void:
	# Географический обзор сохраняет выбранную скорость и долю текущего такта.
	if menu == null or not menu.plan_open or menu.balkans or campaign == null or net.is_client() or not campaign.war_over().is_empty():
		return
	var mult: int = menu.ff_mult if menu.ff_mult > 1 else 0
	if mult > 0:
		_ff_acc = GameClock.advance(_ff_acc, d, mult)
		var ticks := int(_ff_acc)
		if ticks > 0:
			_ff_acc -= float(ticks)
			for sp in campaign.fast_forward(ticks):
				_spawn_convoy_spec(sp)
			_war_over_note()
			_push_campaign(_war_over_seen)

# Живая карта войны в меню F1 (шаг 5): хост читает campaign.state,
# клиент-наблюдатель — вид карты от хоста (этап 12)
func _menu_ui_tick(d: float) -> void:
	_menu_t -= d
	if _menu_t > 0.0:
		return
	_menu_t = 0.2
	# статус коопа на странице коопа главного меню
	if menu.visible and not started:
		var st: String = net.status_text()
		if net.ping_ms >= 0:
			st += tr("  ·  пинг %d мс") % net.ping_ms
		menu.set_coop_status(st)
	if view.hud.menu_open:
		if campaign != null and not net.is_client():
			# хардкор (шаг 6): карта в режиме разведки — враги только там, где их видят союзники
			var spotted: Array = []
			if hardcore:
				spotted = sim.targets.spot_enemies(sim.targets.SPOT_RANGE)
			var live: Array = []
			for reg in sim.targets.regiments:
				live.append({"uid": int(reg.uid), "center": [reg.center.x, reg.center.y],
					"goal": ([reg.goal.x, reg.goal.y] if reg.has_goal else null),
					"order": str(reg.order)})
			view.hud.set_map_data(campaign.state, campaign.summary(true), hardcore, spotted, live,
				campaign.war_over().is_empty() and campaign.can_plan(_player_pos(), _war_live_regs()))
			view.hud.set_log_data(campaign.log_text(), campaign.state)
		elif not net.campaign_view.is_empty():
			# клиент-наблюдатель (этап 12): карта войны и журнал приходят дельтами "cm"
			view.hud.set_map_data(net.campaign_view, tr("Карта войны от хоста (только чтение)"))
			view.hud.set_log_data(str(net.campaign_view.get("log", "")), net.campaign_view)
		else:
			view.hud.set_map_data({}, tr("Кампания не ведётся — карта войны доступна хосту кампании."))
			view.hud.set_log_data(tr("Журнал войны доступен хосту кампании."))
