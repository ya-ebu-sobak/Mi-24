extends RefCounted
# Шаг 0 кампании (по мотивам кампании BMS Falcon): сохраняющееся состояние войны.
# Пока это каркас: составы полков и уцелевшие юниты; логистика/мораль/усталость/экономика
# лягут сюда же позже (счётчики ресурсов рядом с regiments в state).
#
# Правила коопа (см. AGENTS.md): кампания НЕ входит в посекундный снапшот. Хост —
# авторитет состояния; клиенту мир (список полков/юнитов) приходит надёжным событием "w"
# (net.gd) перед спавном. Итог вылета записывает только хост: record_outcome(sim.targets)
# + save() — из меню кампании. Возрождения юнитов нет: погибший в вылете юнит остаётся
# мёртвым в следующих (uid постоянные); уцелевшие между вылетами чинятся до полного HP
# (спавн всегда создаёт их с полным здоровьем).
#
# Схема состояния (JSON в user://campaigns/<имя>.json):
#   version  — версия формата
#   player_faction — выбранные название и эмблема игрока (необязательное поле)
#   seed     — общий seed мира (WORLD_SEED)
#   created  — unix-время создания (часть имени файла)
#   sorties  — число записанных вылетов
#   war_clock — суммарное игровое время войны, сек (такты войны, этап 1 плана)
#   tick_n   — число исполненных тактов войны
#   conv_n   — счётчик конвоев за войну (uid конвоя = 9000 + conv_n)
#   ledger   — журнал истощения: последние LEDGER_MAX записей вылетов
#              [{n, losses: {opfor, ally}, spent: {opfor, ally}}]
#   regiments: [{uid, side, type, center: [x, y], ammo: 0..1, fuel: 0..1, morale: 0..1,
#                fatigue: 0..1, losses: int, units: [{uid, kind, alive}]}]
#   structures: [{uid, side, kind: depot|factory, center: [x, y], alive, stock}]
#   convoys   — конвои войны в пути (транзиентно): запускаются тактами войны
#               (war_tick → _launch_convoys), доехавший/уничтоженный убирается;
#               недоезжевший к концу вылета продолжает в следующем (t0 = 0)
#
# Боезапас (шаг 2): у каждого полка пул б/к ammo (1.0 — полный боекомплект). Хост считает
# выстрелы полка за вылет (opfor.take_shots(), только местная стрельба ИИ) и record_outcome
# списывает из пула; пустой пул — полк молчит (opfor.ammo_factor).
#
# Логистика (шаг 3): цепочка завод → (конвой) → депо → (конвой) → полки, всё уничтожаемо.
# Завод производит PRODUCTION за такт войны (war_tick), депо хранит склад; конвои запускает
# такт войны (_launch_convoys, груз списывается при отправке), спавнит их в живой мир
# main.gd через targets.spawn_convoy (клиенту — событие "cv"); доставка — в момент прибытия
# конвоя (targets.supply_arrived): deliver_depot/deliver_regiment. Сбитый конвой = потерянный
# груз (convoy_lost сразу, не в конце вылета). Топливо полка: расход по пройденному пути (FUEL_PER_M), меньше топлива —
# полк медленнее маневрирует; пополняется конвоями вместе с б/к.
#
# Мораль и усталость (шаг 4): мораль падает за потери вылета (MORALE_PER_LOSS),
# восстанавливается за вылет (MORALE_REST), подвоз б/к поднимает (MORALE_SUPPLY);
# ниже ROUTE полк сломлен — отступает (targets.ROUTE_MORALE), темп огня ниже
# (ammo_factors). Усталость копится от маршей (FATIGUE_PER_M), отдыхает за вылет
# (FATIGUE_REST); усталый полк медленнее (targets.FATIGUE_SLOW) и слабее огонь
# (FATIGUE_FIRE). Оба параметра едут в спеках — детерминировано у всех клиентов.

const Targets = preload("res://targets.gd")

const SAVE_DIR := "user://campaigns"
const LOG_DIR := "user://logs"
# v11 (этап 9 плана global-campaign-plan.md): авиация обеих сторон (§12) —
# звенья налётов в упрощённом слое (state.airs, чистая функция war_clock),
# удар по объекту с шансом, ПВО у цели сбивает звено, игрок перехватывает
# вражеское звено в радиусе от вертолёта; миграция v10 добавляет airs/air_n.
# v12 (этап 10 плана global-campaign-plan.md): командирская карта (§6) —
# приказы командира полкам (player_order, штаб их не трогает), приоритет
# подвоза (supply_prio), закладка складов за казну; миграция v11 проставляет
# поля полкам.
const VERSION := 12
const Factions = preload("res://factions.gd")
const POOL_BULLET := 1500.0     # полный б/к полка: столько пуль списывают 1.0 пула
const POOL_ROCKET := 90.0       # ... столько снарядов/РПГ/снарядов арты
const LEDGER_MAX := 20
# Такт войны (этап 1 плана global-campaign-plan.md): война идёт сама, пока идёт
# вылет — раз в TICK секунд игрового времени хост исполняет такт: производство,
# доход казны, отдых полков; волна конвоев — раз в CONVOY_EVERY тактов.
# war_clock — суммарное игровое время войны (сек), живёт в сейве.
const TICK := 60.0
const CONVOY_EVERY := 3         # волна конвоев раз в 3 такта (3 мин войны)
const CONVOY_DELAY := 5.0       # конвой выезжает через 5 с после такта (запас на рассылку)
# Экономика (шаг 6): казна у каждой стороны; доход идёт каждый такт войны
# (war_tick), командир покупает пополнения и новые полки между вылетами
# (_command_phase в build_specs, только хост)
const MONEY_START := 12.0
const MONEY_INCOME := 0.5        # базовый доход за такт войны
const MONEY_PER_FACTORY := 0.25  # надбавка за каждый работающий завод за такт
const COST := {"tank": 3.0, "brdm": 1.5, "truck": 1.0, "squad": 1.0, "aa": 2.5, "arty": 2.5}
const NEW_REG_COST := 14.0       # сформировать новый полк (сокращённый состав)
const NEW_DEPOT_COST := 20.0     # заложить новый склад за казну (этап 10)
# Мягкий распад (§9): потеря последнего депо не убивает сторону мгновенно —
# отсрочка на несколько тактов (успеют отбить/отстроить), дальше по одному
# полку за такт сдаётся в плен.
const COLLAPSE_GRACE := 4        # тактов без живого депо до начала сдачи в плен
const COLLAPSE_EVERY := 2        # один полк сдаётся раз в N тактов
const NEW_REG_CAP := 6           # максимум живых полков у стороны
const NEW_REG_COMPOSITION := [["tank", 2], ["brdm", 3], ["truck", 4], ["squad", 4]]
# Журнал войны (шаг 6): state.log (последние LOG_MAX) + файл user://logs/<save>.log
const LOG_MAX := 200
# Логистика (шаг 3): завод → (конвой) → депо → (конвой) → полки; всё уничтожаемо
const DEPOT_CENTER := Vector2(5800, -800)     # депо в тылу (зеркалится для другой стороны)
const FACTORY_CENTER := Vector2(6900, -900)   # завод в глубоком тылу, у дороги-тупика (7→17 / 8→18)
const DEPOT_START := 1.5        # склад депо на начало войны (в пулах б/к полка)
const DEPOT_CAP := 3.0
const FACTORY_START := 1.0
const FACTORY_CAP := 5.0
const PRODUCTION := 0.1         # завод производит за такт войны
const CONVOY_CARGO := 0.5       # завод → депо за рейс
const REG_DELIVERY := 0.3       # депо → полк за рейс (б/к)
const REG_FUEL := 0.25          # ... и топливо едет вместе с б/к
const FUEL_PER_M := 1.0 / 30000.0   # полный бак ≈ 30 км марша
# Мораль (шаг 4): 1.0 — боевой дух, 0.0 — разбит
const MORALE_PER_LOSS := 0.04   # падение духа за потерю юнита за вылет
const MORALE_REST := 0.01       # восстановление духа за такт войны (отдых)
const MORALE_SUPPLY := 0.10     # подъём духа от прибывшего конвоя с б/к
const ROUTE := 0.3              # ниже — полк сломлен: отступает (см. targets.ROUTE_MORALE)
const MORALE_FIRE := 0.6        # нижняя граница темпа огня от духа (0.6 при духе 0)
# Усталость (шаг 4): 0.0 — свежие, 1.0 — измотаны
const FATIGUE_PER_M := 1.0 / 60000.0   # марш 30 км → усталость 0.5
const FATIGUE_REST := 0.03      # отдых за такт войны
const FATIGUE_FIRE := 0.5       # макс. штраф темпа огня от усталости
# Фронт и узлы (этап 2 плана §5): узлы дорог — «города» командирской карты.
# Полк, простоявший NODE_HOLD_TICKS тактов в радиусе NODE_CAP_RADIUS от узла
# без врагов поблизости, объявляет узел своим. Владение узлами хранится в
# state.nodes (по индексам Terrain.ROAD_NODES: -1 — ничей, 0/1 — сторона).
const Terrain = preload("res://terrain.gd")
const NODE_CAP_RADIUS := 900.0     # радиус захвата узла полком
const NODE_ENEMY_RADIUS := 2200.0  # враги в этом радиусе не дают захватить узел
const NODE_HOLD_TICKS := 5         # тактов удержания до захвата (5 мин войны)
# Линия фронта (этап 2): вычисляется из позиций живых полков (compute_front).
const FRONT_BAND := 1500.0      # шаг полос y при вычислении фронта
const FRONT_HALF := 1100.0      # полудиапазон полосы y
const FRONT_EXT_Y := 6000.0     # предел по y (за ним — фланги без полков)
# Упрощённые стыки (этап 3 плана §3): вероятностные бои вдали от игрока.
# Пара вражеских полков ближе SKIRMISH_RANGE и оба дальше FULL_SIM_RADIUS от
# вертолёта игрока — стык решается расчётом на такте войны, а не полной симуляцией.
const SKIRMISH_RANGE := 2600.0
const FULL_SIM_RADIUS := 4000.0
const SKIRMISH_LOSS := 0.06     # шанс потери юнита за такт при равных силах
const SKIRMISH_AMMO := 0.004    # расход б/к полка за такт стыка
# Штаб сторон (этап 4 плана §7): решения раз в STAFF_EVERY тактов, по устаревшей
# разведке — штаб видит позиции STAFF_DELAY тактов назад и реагирует с запаздыванием.
const STAFF_EVERY := 4
const STAFF_DELAY := 3
const CONCENTRATE_RATIO := 1.2   # нужный перевес живых юнитов для наступления
const CONCENTRATE_BACK := 800.0  # исходная позиция сбора за своим фронтом
const RESERVE_DEPTH := 5000.0    # дальше от врага — полк считается резервом
const WITHDRAW_UNITS := 0.3      # доля живых юнитов ниже — отвод в тыл
const WITHDRAW_MORALE := 0.25    # ... или дух ниже — отвод в тыл
const POCKET_RADIUS := 2600.0    # радиус смыкания клещей (котёл)
const POCKET_MORALE := 0.02      # дух тает у полка в котле за такт
const POCKET_AMMO := 0.002       # снабжение котла прекращено — б/к тает
# Слой целей (этап 5 плана §8): аэродромы и склады — захватываемые объекты;
# разрушенное восстанавливается инженерами за казну (занимает такты).
const CAPTURE_RADIUS := 900.0    # радиус захвата структуры полком
const REPAIR_COST := 10.0        # цена восстановления структуры из казны
const REPAIR_TICKS := 10         # тактов работы инженеров до восстановления
# Условия победы (этап 6 плана §9): война кончается не только истреблением.
# Столицы — узлы дорог в глубоком тылу (state.key_nodes, индексы ROAD_NODES):
# захват чужой столицы — победа. Военное поражение: нет живых полков, или нет
# ни заводов, ни складов при среднем духе ниже MIL_BREAK_MORALE — воевать нечем.
# Распад: у стороны не осталось ни одного живого депо — полки по одному за такт
# сдаются в плен (юниты исчезают без вертолёта на месте). Плюс добровольная
# капитуляция с командирской карты (surrender, кнопка в карте войны меню F1).
const MIL_BREAK_MORALE := 0.2    # средний дух живых полков ниже — армия небоеспособна
# Меню планирования (этап 7 плана §10): оперативные задачи штаба с наградой из
# казны, ускорение войны пачками тактов и перегон вертолёта на ближайшую
# дружественную базу без симуляции полёта (возврат в планирование из вылета).
const TASKS_MAX := 3             # активных оперативных задач не больше
const TASK_REWARD := {"airbase": 8.0, "factory": 7.0, "depot": 6.0}   # награда за объект
const TASK_REWARD_CONV := 4.0    # награда за перехват конвоя
const TRANSIT_SPEED := 60.0      # скорость перегона вертолёта на базу, м/с
const PLANNING_ENEMY_RADIUS := 2500.0   # враги ближе — по вертолёту ведут огонь, возврата нет
const PLANNING_FRIEND_RADIUS := 4000.0  # свои ближе — дружественная территория
# Стартовые условия (этап 8 плана §11): ползунки усиления −5…+5 создают реальные
# эффекты, а не скрытые баффы: экономика — лишние завод/склад у стороны (плюс —
# у союзников, минус — у противника), армии — резервные полки в тылу / часть
# стартовых полков убирается, территория — ближние к фронту узлы дорог переходят
# под контроль (длиннее снабжение против короче подлёта врага к базам).
const REAR_SPOT_GAP := 1200.0    # новые структуры в тылу не ближе этого к чужим
const ARMY_MIN_LINE := 1         # при минусе у союзников остаётся хотя бы 1 линейный полк
# Авиация сторон (этап 9 плана §12): звенья налётов — упрощённый слой на такте
# войны. Полёт — чистая функция war_clock (from → to, ETA), результат удара и
# работа ПВО — вероятностные. Живой модели авиации противника нет, поэтому
# перехват игроком считается расчётом: вражеское звено, оказавшееся в такт
# в радиусе AIR_INTERCEPT_RADIUS от вертолёта, сбито (награда в казну).
const AIR_EVERY := 6             # волна налётов раз в 6 тактов войны
const AIR_LAUNCH_CHANCE := 0.5   # шанс запуска звена стороной за волну
const AIR_SPEED := 120.0         # скорость звена, м/с
const AIR_STRIKE_P := 0.35       # шанс разрушить объект ударом звена
const AIR_AA_RADIUS := 2200.0    # живой ПВО-полк ближе — прикрывает объект
const AIR_AA_P := 0.5            # шанс ПВО сбить звено
const AIR_INTERCEPT_RADIUS := 2500.0  # игрок ближе — звено перехвачено
const AIR_INTERCEPT_REWARD := 2.0     # награда за перехват (казна союзников)

var state := {}
var _saved_digest := ""
var _hold_journal := false
var _held_lines: Array[String] = []
# Только для текущего сеанса. Повторная запись на диск не завершает второй вылет.
var sortie_pending := false
var last_losses := 0
var _tick_acc := 0.0             # накопитель игрового времени до следующего такта
var _conv_lost := 0              # конвои, потерянные с последнего record_outcome (для ledger)

func new_campaign(world_seed: int, eco := 0, army := 0, terr := 0, player_faction := Factions.COAST) -> void:
	_saved_digest = ""
	sortie_pending = false
	last_losses = 0
	var uid := 0
	var regs: Array = []
	for entry in Targets.REG_LAYOUT:
		var units: Array = []
		for comp in Targets.REG_COMPOSITION[entry[1]]:
			for k in int(comp[1]):
				units.append({"uid": uid, "kind": comp[0], "alive": true})
				uid += 1
		var c: Vector2 = entry[2]
		regs.append({"uid": regs.size(), "side": entry[0], "type": entry[1], "center": [c.x, c.y],
			"ammo": 1.0, "fuel": 1.0, "morale": 1.0, "fatigue": 0.0, "losses": 0, "units": units})
	state = {"version": VERSION, "seed": world_seed, "created": _free_timestamp(world_seed, int(Time.get_unix_time_from_system())),
		"player_faction": Factions.normalize(player_faction),
		"sorties": 0, "ledger": [], "money": [MONEY_START, MONEY_START], "log": [], "log_n": 0,
		"war_clock": 0.0, "tick_n": 0, "conv_n": 0, "nodes": _default_nodes(),
		"key_nodes": _default_key_nodes(), "over": {}, "tasks": [], "task_n": 0,
		"eco": eco, "army": army, "terr": terr, "airs": [], "air_n": 0,
		"regiments": regs, "structures": _default_structures(), "convoys": []}
	_tick_acc = 0.0
	_conv_lost = 0
	_apply_start_sliders(eco, army, terr)
	log_event("Война началась. Полки заняли позиции на границе.")

# Структуры логистики на начало войны: у каждой стороны депо в тылу и далёкий завод
func _default_structures() -> Array:
	var out: Array = []
	var uid := 8000
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		var sx := 1.0 if side == Targets.Side.OPFOR else -1.0
		out.append({"uid": uid, "side": side, "kind": "depot",
			"center": [DEPOT_CENTER.x * sx, DEPOT_CENTER.y * sx], "alive": true, "stock": DEPOT_START})
		uid += 1
		# запасное депо глубже в тылу: потеря переднего склада больше не означает
		# мгновенный распад стороны (налёт или захват успевают отыграть)
		out.append({"uid": uid, "side": side, "kind": "depot",
			"center": [(DEPOT_CENTER.x + 1700.0) * sx, (DEPOT_CENTER.y + 900.0) * sx], "alive": true, "stock": DEPOT_START * 0.6})
		uid += 1
		out.append({"uid": uid, "side": side, "kind": "factory",
			"center": [FACTORY_CENTER.x * sx, FACTORY_CENTER.y * sx], "alive": true, "stock": FACTORY_START})
		uid += 1
	# аэродромы подскока (этап 5): Terrain.AIRBASES — у союзников, зеркальный — у OPFOR
	out.append_array(_default_airbases(uid))
	return out

# Аэродромы: настоящие из Terrain.AIRBASES (запад — союзники) + зеркальный первым
# для OPFOR — стороны стартуют с одним аэродромом подскока у каждой.
func _default_airbases(uid_from: int) -> Array:
	var out: Array = []
	var uid := maxi(uid_from, 8010)
	out.append({"uid": uid, "side": Targets.Side.OPFOR, "kind": "airbase",
		"center": [-Terrain.AIRBASES[0].x, Terrain.AIRBASES[0].y], "alive": true, "stock": 0.0})
	uid += 1
	for ab in Terrain.AIRBASES:
		out.append({"uid": uid, "side": Targets.Side.ALLY, "kind": "airbase",
			"center": [ab.x, ab.y], "alive": true, "stock": 0.0})
		uid += 1
	return out

# Владение узлами дорог на начало войны: фронт — по середине карты,
# чей берег — тот и владелец (OPFOR — восток +x, ALLY — запад −x)
func _default_nodes() -> Array:
	var out: Array = []
	for n in Terrain.ROAD_NODES:
		out.append(Targets.Side.OPFOR if n.x > 0.0 else Targets.Side.ALLY)
	return out

# Столицы (этап 6 плана §9): критические территории — узлы дорог в глубоком тылу.
# OPFOR — самый восточный узел, ALLY — самый западный (детерминировано по графе).
func _default_key_nodes() -> Dictionary:
	var opfor := 0
	var ally := 0
	for i in Terrain.ROAD_NODES.size():
		if Terrain.ROAD_NODES[i].x > Terrain.ROAD_NODES[opfor].x:
			opfor = i
		if Terrain.ROAD_NODES[i].x < Terrain.ROAD_NODES[ally].x:
			ally = i
	return {"opfor": opfor, "ally": ally, "cities": [4, 14]}

# ------------------------------------------------- стартовые условия (этап 8, §11)
# Ползунки меняют сам мир, а не формулы: раскладка видна в брифинге и на карте.
func _apply_start_sliders(eco: int, army: int, terr: int) -> void:
	if eco != 0:
		# экономика: +1 шаг — лишний завод и склад у союзников в тылу,
		# −1 — лишний завод и склад у противника (разница реальна и видна)
		var side := Targets.Side.ALLY if eco > 0 else Targets.Side.OPFOR
		var spots := _rear_spots(side, 2 * absi(eco))
		var uid := _struct_uid_next()
		var si := 0
		for i in absi(eco):
			if si >= spots.size():
				break
			(state["structures"] as Array).append({"uid": uid, "side": side, "kind": "depot",
				"center": [spots[si].x, spots[si].y], "alive": true, "stock": DEPOT_START})
			uid += 1
			si += 1
			if si >= spots.size():
				break
			(state["structures"] as Array).append({"uid": uid, "side": side, "kind": "factory",
				"center": [spots[si].x, spots[si].y], "alive": true, "stock": FACTORY_START})
			uid += 1
			si += 1
	if army > 0:
		# стартовые армии: резерв — дополнительные полки в тылу у своего депо
		for i in army:
			_add_new_regiment(Targets.Side.ALLY)
	elif army < 0:
		# минус: часть стартовых линейных полков союзников убирается (с конца)
		var remove := mini(-army, _start_line_count(Targets.Side.ALLY) - ARMY_MIN_LINE)
		var regs: Array = state["regiments"]
		for ri in range(regs.size() - 1, -1, -1):
			if remove <= 0:
				break
			var reg: Dictionary = regs[ri]
			if int(reg["side"]) == Targets.Side.ALLY and str(reg["type"]) == "line":
				regs.remove_at(ri)
				remove -= 1
	if terr != 0:
		# территория: ближние к фронту узлы дорог переходят под контроль —
		# плюс: свои (снабжение длиннее), минус: чужие (враг у баз)
		var nodes: Array = state["nodes"]
		var cand: Array = []
		for i in Terrain.ROAD_NODES.size():
			var x: float = Terrain.ROAD_NODES[i].x
			if (terr > 0 and x > 0.0) or (terr < 0 and x < 0.0):
				cand.append([absf(x), i])
		cand.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
		for k in mini(absi(terr), cand.size()):
			nodes[int(cand[k][1])] = Targets.Side.ALLY if terr > 0 else Targets.Side.OPFOR

# Свободные точки для структур в тылу стороны: свои узлы дорог, самые глубокие
# сначала; узлы ближе REAR_SPOT_GAP к уже стоящим структурам пропускаются
func _rear_spots(side: int, count: int) -> Array:
	var out: Array = []
	var cand: Array = []
	for i in Terrain.ROAD_NODES.size():
		var n: Vector2 = Terrain.ROAD_NODES[i]
		var rear := n.x < 0.0 if side == Targets.Side.ALLY else n.x > 0.0
		if rear:
			cand.append([absf(n.x), n])
	cand.sort_custom(func(a, b): return float(a[0]) > float(b[0]))
	for c in cand:
		var p: Vector2 = c[1]
		var busy := false
		for st in state.get("structures", []):
			if _center2(st["center"]).distance_to(p) < REAR_SPOT_GAP:
				busy = true
				break
		if not busy:
			out.append(p)
		if out.size() >= count:
			break
	return out

func _struct_uid_next() -> int:
	var max_uid := 7999
	for st in state.get("structures", []):
		max_uid = maxi(max_uid, int(st.get("uid", 0)))
	return max_uid + 1

func _start_line_count(side: int) -> int:
	var n := 0
	for reg in state.get("regiments", []):
		if int(reg["side"]) == side and str(reg["type"]) == "line":
			n += 1
	return n

# Брифинг раскладки (§11): «у тебя на 2 завода больше, но фронт ближе к базе»
func start_brief() -> String:
	var eco := int(state.get("eco", 0))
	var army := int(state.get("army", 0))
	var terr := int(state.get("terr", 0))
	if eco == 0 and army == 0 and terr == 0:
		return tr("Стороны стартуют равными.")
	var parts: Array = []
	if eco > 0:
		parts.append(tr("заводов и складов у тебя на %d больше") % eco)
	elif eco < 0:
		parts.append(tr("заводов и складов у противника на %d больше") % -eco)
	if army > 0:
		parts.append(tr("в твоём тылу резерв: +%d полк(а)") % army)
	elif army < 0:
		parts.append(tr("твоих стартовых полков на %d меньше") % -army)
	if terr > 0:
		parts.append(tr("тыл глубже: %d ближних узлов твои, снабжение длиннее") % terr)
	elif terr < 0:
		parts.append(tr("тыл короче: %d твоих узлов занял противник") % -terr)
	return tr("Раскладка: ") + "; ".join(parts) + "."

# Миграция старых сейвов: v1 (без б/к и журнала) и v2 (без логистики) — v3,
# v3 (без экономики и журнала) — v5, v5 (без тактов войны) — v6,
# v6 (без узлов дорог) — v7, v7 (без столиц и итога войны) — v8,
# v8 (без задач штаба) — v9, v9 (без раскладки ползунков и городов) — v10,
# v10 (без звеньев авиации) — v11, v11 (без командирских приказов в полках) — v12
func _migrate() -> void:
	# В том числе для кампаний версии 12 до появления выбора стороны.
	state["player_faction"] = Factions.normalize(state.get("player_faction"))
	if int(state.get("version", 0)) >= VERSION:
		return
	for reg in state.get("regiments", []):
		if not reg.has("ammo"):
			reg["ammo"] = 1.0
		if not reg.has("losses"):
			reg["losses"] = 0
		if not reg.has("fuel"):
			reg["fuel"] = 1.0
		if not reg.has("morale"):
			reg["morale"] = 1.0
		if not reg.has("fatigue"):
			reg["fatigue"] = 0.0
	if not state.has("ledger"):
		state["ledger"] = []
	if not state.has("structures") or (state["structures"] as Array).is_empty():
		state["structures"] = _default_structures()
	else:
		# v7: в старых сейвах нет аэродромов — дописываем (этап 5)
		var has_ab := false
		var max_uid := 0
		for st in state["structures"]:
			if str(st.get("kind", "")) == "airbase":
				has_ab = true
			max_uid = maxi(max_uid, int(st.get("uid", 0)))
		if not has_ab:
			(state["structures"] as Array).append_array(_default_airbases(max_uid + 1))
	if not state.has("convoys"):
		state["convoys"] = []
	if not state.has("money") or not (state["money"] is Array) or (state["money"] as Array).size() < 2:
		state["money"] = [MONEY_START, MONEY_START]
	if not state.has("war_clock"):
		state["war_clock"] = 0.0
	if not state.has("tick_n"):
		state["tick_n"] = 0
	if not state.has("conv_n"):
		state["conv_n"] = 0
	if not state.has("nodes") or not (state["nodes"] is Array) \
			or (state["nodes"] as Array).size() > Terrain.ROAD_NODES.size():
		state["nodes"] = _default_nodes()
	# этап 11: дорожный граф расширен новыми узлами в конце — владение
	# существующих узлов сохраняем, новым присваиваем по берегам (x знак)
	elif (state["nodes"] as Array).size() < Terrain.ROAD_NODES.size():
		var nodes: Array = state["nodes"]
		for i in range(nodes.size(), Terrain.ROAD_NODES.size()):
			nodes.append(Targets.Side.OPFOR if Terrain.ROAD_NODES[i].x > 0.0 else Targets.Side.ALLY)
	# v8: столицы и итог войны (этап 6)
	if not state.has("key_nodes") or not (state["key_nodes"] is Dictionary):
		state["key_nodes"] = _default_key_nodes()
	if not state.has("over") or not (state["over"] is Dictionary):
		state["over"] = {}
	# v9: задачи штаба (этап 7)
	if not state.has("tasks") or not (state["tasks"] is Array):
		state["tasks"] = []
	if not state.has("task_n"):
		state["task_n"] = 0
	# v10: раскладка ползунков и крупные города (этап 8)
	for key in ["eco", "army", "terr"]:
		if not state.has(key):
			state[key] = 0
	if not (state["key_nodes"] as Dictionary).has("cities"):
		state["key_nodes"]["cities"] = _default_key_nodes()["cities"]
	# v11: звенья авиации (этап 9)
	if not state.has("airs") or not (state["airs"] is Array):
		state["airs"] = []
	if not state.has("air_n"):
		state["air_n"] = 0
	# v12: командирская карта (этап 10) — поля полкам: приказ командира и приоритет подвоза
	for reg in state.get("regiments", []):
		if not reg.has("player_order"):
			reg["player_order"] = false
		if not reg.has("supply_prio"):
			reg["supply_prio"] = false
	state["version"] = VERSION

# Фактор б/к для opfor.ammo_factor: {uid юнита: 0..1} — темп огня полка от остатка пула
# Темп огня юнита: остаток б/к полка × дух (шаг 4: MORALE_FIRE..1) × усталость
# (1 - FATIGUE_FIRE·усталость). Клиенту фактор приходит со спеками/доставками.
func ammo_factors() -> Dictionary:
	var out := {}
	for reg in state.get("regiments", []):
		var a: float = clampf(float(reg.get("ammo", 1.0)), 0.0, 1.0)
		a *= MORALE_FIRE + (1.0 - MORALE_FIRE) * float(reg.get("morale", 1.0))
		a *= 1.0 - FATIGUE_FIRE * float(reg.get("fatigue", 0.0))
		for u in reg["units"]:
			if bool(u["alive"]):
				out[int(u["uid"])] = a
	return out

# Спеки для targets.spawn(): только живые юниты; полк без живых не спавнится вовсе.
# Только хост: командирская фаза и спеки полков/структур; производство и новые конвои
# живут в тактах войны (war_tick), сюда входят лишь недоезжевшие конвои прошлого
# вылета (продолжают маршрут с начала вылета). Клиент получает готовые спеки событием "w".
func build_specs() -> Array:
	_command_phase()   # командиры сторон: покупки пополнений и приказы полкам (только хост)
	var specs: Array = []
	for reg in state.get("regiments", []):
		var units: Array = []
		for u in reg["units"]:
			if bool(u["alive"]):
				units.append({"uid": int(u["uid"]), "kind": str(u["kind"])})
		if units.is_empty():
			continue
		var sp := {"side": int(reg["side"]), "type": str(reg["type"]), "center": reg["center"],
			"units": units, "uid": int(reg["uid"]), "fuel": float(reg.get("fuel", 1.0)),
			"morale": float(reg.get("morale", 1.0)), "fatigue": float(reg.get("fatigue", 0.0)),
			"order": str(reg.get("order", ""))}
		if reg.has("goal"):
			sp["goal"] = reg["goal"]
		specs.append(sp)
	# недоезжевшие конвои прошлого вылета: едут дальше с начала этого (t0 уже переставлен)
	for cv in state.get("convoys", []):
		specs.append(cv)
	for st in state.get("structures", []):
		if bool(st["alive"]):
			specs.append({"uid": int(st["uid"]), "side": int(st["side"]), "kind": str(st["kind"]), "center": st["center"]})
	return specs

# ---------------------------------------------------------------- такты войны
# Этап 1 плана global-campaign-plan.md: война не останавливается на время вылета.
# Хост копит игровое время (dt физики = время симуляции, ускорение R работает само),
# раз в TICK секунд исполняет такт: производство заводов, доход казны, отдых полков,
# а раз в CONVOY_EVERY тактов — волну конвоев. Конвои больше не привязаны к вылету:
# спавнятся в живой мир (targets.spawn_convoy) и уезжают клиенту событием "cv".
# Возвращает спеки новых конвоев (спавнит их вызывающий — main.gd).
# live_regs — живые позиции полков текущего вылета [{uid, x, y}] (main.gd читает
# их из sim.targets.regiments; между вылетами берутся центры из state);
# player_pos — позиция вертолёта игрока (XZ) или null: стыки в радиусе
# FULL_SIM_RADIUS от игрока не считаются — там работает полный уровень симуляции.
func war_tick(dt: float, sim_clock: float, live_regs: Array = [], player_pos = null) -> Array:
	var launched: Array = []
	if state.is_empty() or not war_over().is_empty():
		return launched
	state["war_clock"] = float(state.get("war_clock", 0.0)) + dt
	_tick_acc += dt
	# На границе минуты два счётчика могут разойтись на долю микросекунды.
	# Лишь у самой границы убираем погрешность, сохраняя настоящий остаток.
	if absf(_tick_acc - TICK) <= 0.000001:
		_tick_acc = TICK
		var clock := float(state["war_clock"])
		var boundary := snappedf(clock, TICK)
		if absf(clock - boundary) <= 0.000001:
			state["war_clock"] = boundary
	while _tick_acc >= TICK and war_over().is_empty():
		_tick_acc -= TICK
		launched.append_array(_run_tick(sim_clock + CONVOY_DELAY, _positions(live_regs), player_pos))
	return launched

func _run_tick(sim_t0: float, positions: Dictionary = {}, player_pos = null) -> Array:
	var tick := int(state.get("tick_n", 0)) + 1
	state["tick_n"] = tick
	# производство: завод за такт делает новую продукцию (было — за вылет)
	var factories := {}
	for st in state.get("structures", []):
		if str(st["kind"]) == "factory" and bool(st["alive"]):
			st["stock"] = minf(float(st.get("stock", 0.0)) + PRODUCTION, FACTORY_CAP)
			factories[int(st["side"])] = int(factories.get(int(st["side"]), 0)) + 1
	# казна: доход за такт — базовый + надбавка за каждый работающий завод
	var mon: Array = state["money"]
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		var inc := MONEY_INCOME + MONEY_PER_FACTORY * float(int(factories.get(side, 0)))
		mon[side] = _money(side) + inc
	# отдых: дух и усталость выравниваются каждый такт (было — за вылет)
	for reg in state.get("regiments", []):
		if not _reg_has_alive(reg):
			continue
		reg["morale"] = clampf(float(reg.get("morale", 1.0)) + MORALE_REST, 0.0, 1.0)
		reg["fatigue"] = clampf(float(reg.get("fatigue", 0.0)) - FATIGUE_REST, 0.0, 1.0)
	# упрощённые стыки вдали от игрока (этап 3): вероятностные потери и расход б/к
	_skirmish_phase(positions, player_pos)
	# котлы (этап 4): полк, охваченный с двух сторон, теряет дух и б/к без снабжения
	_pocket_phase(positions)
	# захват узлов дорог (этап 2): полк у узла без врагов объявляет узел своим
	_capture_phase(positions)
	# штаб сторон (этап 4): главный удар, резервы, концентрация, отводы
	_staff_phase(tick, positions)
	# слой целей (этап 5): захват структур полками и восстановление за казну
	_objectives_phase(positions)
	# авиация сторон (этап 9): волна налётов раз в AIR_EVERY тактов + ход полётов
	if tick % AIR_EVERY == 0:
		_air_launch()
	_air_phase(player_pos)
	# распад (этап 6): сторона без единого живого депо теряет полки — сдаются в плен
	_collapse_phase()
	# условия победы (этап 6): столица, военное поражение — после всех фаз такта
	if _victory_phase():
		return []
	# волна конвоев раз в CONVOY_EVERY тактов
	if tick % CONVOY_EVERY == 0:
		return _launch_convoys(sim_t0)
	return []

func _launch_convoys(sim_t0: float) -> Array:
	var out: Array = []
	var n := int(state.get("conv_n", 0))
	var convoys: Array = state["convoys"]
	for st in state.get("structures", []):
		if str(st["kind"]) != "factory" or not bool(st["alive"]):
			continue
		# груз завода — на самый пустой живой склад своей стороны (этап 10: раскладка снабжения)
		var depot: Dictionary = {}
		var depot_s := INF
		for d in state.get("structures", []):
			if int(d["side"]) != int(st["side"]) or str(d["kind"]) != "depot" or not bool(d["alive"]):
				continue
			var s := float(d.get("stock", 0.0))
			if s < depot_s:
				depot_s = s
				depot = d
		var stock := float(st.get("stock", 0.0))
		if depot.is_empty() or stock < 0.1:
			continue
		var cargo: float = minf(stock, CONVOY_CARGO)
		st["stock"] = stock - cargo
		n += 1
		var cv := {"uid": 9000 + n, "side": int(st["side"]), "kind": "convoy",
			"from": st["center"], "to": depot["center"], "t0": sim_t0,
			"ammo": cargo, "fuel": 0.0, "dest_reg": -1, "dest_depot": int(depot["uid"])}
		convoys.append(cv)
		out.append(cv)
	for st in state.get("structures", []):
		if str(st["kind"]) != "depot" or not bool(st["alive"]):
			continue
		var avail := float(st.get("stock", 0.0))
		if avail < 0.1:
			continue
		# подвоз: полки с приоритетом командира (этап 10) обслуживаются первыми,
		# затем — самый пустой по б/к живой полк своей стороны
		var best: Dictionary = {}
		var best_a := 1.1
		var best_p := false
		for reg in state.get("regiments", []):
			if int(reg["side"]) != int(st["side"]) or not _reg_has_alive(reg):
				continue
			var a := float(reg.get("ammo", 1.0))
			var p := bool(reg.get("supply_prio", false))
			if p and not best_p:
				best_p = true
				best_a = a
				best = reg
			elif p == best_p and a < best_a:
				best_a = a
				best = reg
		if best.is_empty():
			continue
		var cargo2 := minf(avail, REG_DELIVERY)
		st["stock"] = avail - cargo2
		n += 1
		var cv2 := {"uid": 9000 + n, "side": int(st["side"]), "kind": "convoy",
			"from": st["center"], "to": best["center"], "t0": sim_t0,
			"ammo": cargo2, "fuel": REG_FUEL, "dest_reg": int(best["uid"]), "dest_depot": -1}
		convoys.append(cv2)
		out.append(cv2)
	state["conv_n"] = n
	if not out.is_empty():
		log_event("Отправлено конвоев с грузом: %d" % out.size())
	return out

# Конвой доехал (supply_arrived, только хост) — уходит из списка конвоев войны
func convoy_done(uid: int) -> void:
	if not war_over().is_empty():
		return
	_drop_convoy(uid)

# Конвой уничтожен вживую (targets.destroyed, только хост): груз потерян сразу,
# не ждать конца вылета
func convoy_lost(uid: int) -> void:
	if not war_over().is_empty():
		return
	for cv in state.get("convoys", []):
		if int(cv["uid"]) == uid:
			_conv_lost += 1
			_drop_convoy(uid)
			log_event("Конвой %s уничтожен — груз потерян" % _side_name(int(cv["side"])))
			if int(cv["side"]) == Targets.Side.OPFOR:
				_complete_task("convoy", uid)
			return

func _drop_convoy(uid: int) -> void:
	var kept: Array = []
	for cv in state.get("convoys", []):
		if int(cv["uid"]) != uid:
			kept.append(cv)
	state["convoys"] = kept

# ------------------------------------------------- упрощённые стыки (этап 3)
# Пары вражеских полков в радиусе SKIRMISH_RANGE друг от друга и дальше
# FULL_SIM_RADIUS от игрока решаются расчётом: шанс потери юнита пропорционален
# силе противника (правило «кто кого» — вес вида COST), расход б/к, дух падает
# за потери. Живые юниты и в живом симе не воскресают: record_outcome больше
# не оживляет записей, которых уже нет в состоянии.
func _skirmish_phase(positions: Dictionary, player_pos) -> void:
	var regs: Array = []
	for reg in state.get("regiments", []):
		if _reg_has_alive(reg) and positions.has(int(reg["uid"])):
			regs.append(reg)
	for i in regs.size():
		for j in range(i + 1, regs.size()):
			var a: Dictionary = regs[i]
			var b: Dictionary = regs[j]
			if int(a["side"]) == int(b["side"]):
				continue
			var pa: Vector2 = positions[int(a["uid"])]
			var pb: Vector2 = positions[int(b["uid"])]
			if pa.distance_to(pb) > SKIRMISH_RANGE:
				continue
			# рядом с игроком — полный уровень симуляции (targets/opfor), стык не считаем
			if _near_player(pa, player_pos) or _near_player(pb, player_pos):
				continue
			_skirmish_pair(a, b)
			_skirmish_pair(b, a)

# Один такт стыка для полка reg против foe: возможная потеря юнита (гибнут
# первыми дешёвые/мягкие — пехота и грузовики, танки — последними), расход б/к,
# удар по духу. Полная гибель полка — запись в журнал.
func _skirmish_pair(reg: Dictionary, foe: Dictionary) -> void:
	var foe_n := _reg_alive_count(foe)
	var own_n := _reg_alive_count(reg)
	if foe_n <= 0 or own_n <= 0:
		return
	var p := clampf(SKIRMISH_LOSS * float(foe_n) / maxf(1.0, float(own_n + foe_n)), 0.0, 0.5)
	if randf() < p:
		var alive_u: Array = []
		for u in reg["units"]:
			if bool(u["alive"]):
				alive_u.append(u)
		alive_u.sort_custom(func(x, y): return float(COST.get(str(x["kind"]), 1.0)) < float(COST.get(str(y["kind"]), 1.0)))
		alive_u[0]["alive"] = false
		reg["losses"] = int(reg.get("losses", 0)) + 1
		reg["morale"] = clampf(float(reg.get("morale", 1.0)) - MORALE_PER_LOSS, 0.0, 1.0)
		if _reg_alive_count(reg) == 0:
			log_event("Полк %d %s уничтожен в бою (вдали от игрока)" % [int(reg["uid"]), _side_name(int(reg["side"]))])
	reg["ammo"] = clampf(float(reg.get("ammo", 1.0)) - SKIRMISH_AMMO, 0.0, 1.0)

func _reg_alive_count(reg: Dictionary) -> int:
	var n := 0
	for u in reg["units"]:
		if bool(u["alive"]):
			n += 1
	return n

func _near_player(p: Vector2, player_pos) -> bool:
	return player_pos != null and Vector2(player_pos).distance_to(p) <= FULL_SIM_RADIUS

# ------------------------------------------------- фронт и узлы (этап 2)
# Позиции полков для тактов: живые данные вылета ({uid, x, y} из sim.targets),
# для полков вне вылета — центры из state.
func _positions(live_regs: Array) -> Dictionary:
	var out := {}
	for lr in live_regs:
		out[int(lr["uid"])] = Vector2(float(lr["x"]), float(lr["y"]))
	for reg in state.get("regiments", []):
		if _reg_has_alive(reg) and not out.has(int(reg["uid"])):
			out[int(reg["uid"])] = _center2(reg["center"])
	return out

# Захват узлов дорог: полк стороны, простоявший NODE_HOLD_TICKS тактов подряд
# в радиусе NODE_CAP_RADIUS от узла (врагов в NODE_ENEMY_RADIUS нет), объявляет
# узел своим. Прерванное удержание сбрасывается. Событие — в журнал войны.
func _capture_phase(positions: Dictionary) -> void:
	var nodes: Array = state.get("nodes", [])
	if nodes.size() < Terrain.ROAD_NODES.size():
		return
	var regs: Array = []
	for reg in state.get("regiments", []):
		if _reg_has_alive(reg) and positions.has(int(reg["uid"])):
			regs.append(reg)
	for i in Terrain.ROAD_NODES.size():
		var node: Vector2 = Terrain.ROAD_NODES[i]
		for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
			var holder := false
			var enemy_near := false
			for reg in regs:
				var d: float = positions[int(reg["uid"])].distance_to(node)
				if int(reg["side"]) == side:
					if d <= NODE_CAP_RADIUS:
						holder = true
						break
				elif d <= NODE_ENEMY_RADIUS:
					enemy_near = true
			var key := "%d:%d" % [i, side]
			if enemy_near:
				_node_hold[key] = 0
			elif holder:
				_node_hold[key] = int(_node_hold.get(key, 0)) + 1
			else:
				_node_hold[key] = 0
			if holder and not enemy_near and int(_node_hold[key]) >= NODE_HOLD_TICKS \
					and int(nodes[i]) != side:
				nodes[i] = side
				_node_hold[key] = 0
				log_event("Узел дорог %d занят %s" % [i, _side_name(side)])

var _node_hold := {}   # ключ "индекс:сторона" → тактов удержания (транзиентно, не в сейве)

# Линия фронта (этап 2): полилиния по полосам y — середина между самой
# передовой живой позицией каждой стороны в полосе. Для карты войны и будущей
# командирской карты. Статическая: работает и без экземпляра кампании (map.gd).
static func compute_front(st: Dictionary) -> Array:
	var out: Array = []
	var y := -FRONT_EXT_Y
	while y <= FRONT_EXT_Y:
		var ax := -INF
		var ox := INF
		for reg in st.get("regiments", []):
			var c: Array = reg["center"]
			if absf(float(c[1]) - y) > FRONT_HALF:
				continue
			var any_alive := false
			for u in reg.get("units", []):
				if bool(u.get("alive", true)):
					any_alive = true
					break
			if not any_alive:
				continue
			if int(reg["side"]) == Targets.Side.ALLY:
				ax = maxf(ax, float(c[0]))
			else:
				ox = minf(ox, float(c[0]))
		var fx := -INF
		if ax > -INF and ox < INF:
			fx = (ax + ox) * 0.5
		elif ax > -INF:
			fx = ax
		elif ox < INF:
			fx = ox
		if fx > -INF:
			out.append([fx, y])
		y += FRONT_BAND
	return out

func front_line() -> Array:
	if state.is_empty():
		return []
	return compute_front(state)

# ------------------------------------------------- штаб сторон (этап 4)
# Высшее управление стороной — фаза командования на такте войны (раз в
# STAFF_EVERY тактов, по разведке STAFF_DELAY-тактовой давности): главный удар,
# переброска резервов на угрожаемые участки, концентрация перед наступлением,
# отвод потрёпанных полков, приоритет целей (аэродромы, склады, узлы).
var _intel_hist: Array = []   # история позиций для задержки разведки штаба
var _withdrawn := {}          # uid полков, отвод которых уже в журнале
var _effort := {}             # "сторона" → полоса y главного удара
var _tasks := {}              # "полк:цель" — задачи штаба без спама в журнале

func _staff_phase(tick: int, positions: Dictionary) -> void:
	_intel_hist.append(positions.duplicate(true))
	while _intel_hist.size() > STAFF_DELAY + 1:
		_intel_hist.pop_front()
	if tick % STAFF_EVERY != 0 or _intel_hist.is_empty():
		return
	var intel: Dictionary = _intel_hist[0]   # штаб видит мир с задержкой
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		var foe: int = 1 - side
		var own: Array = []
		var enemy: Array = []
		for reg in state.get("regiments", []):
			if not _reg_has_alive(reg) or not intel.has(int(reg["uid"])):
				continue
			if int(reg["side"]) == side:
				own.append(reg)
			else:
				enemy.append(reg)
		if own.is_empty():
			continue
		# угрожаемая полоса: где противник продвинулся сильнее всего за STAFF_DELAY тактов
		var threat: Dictionary = {}
		var worst := 0.0
		var now_f := _band_fronts(positions, foe)
		var old_f := _band_fronts(intel, foe)
		for i in now_f.size():
			for j in old_f.size():
				if int(now_f[i][0]) != int(old_f[j][0]):
					continue
				var adv := (float(now_f[i][1]) - float(old_f[j][1])) * (1.0 if side == Targets.Side.OPFOR else -1.0)
				if adv > worst:
					worst = adv
					threat = {"y": float(now_f[i][0]), "x": float(now_f[i][1])}
		# главный удар: полоса с самой слабой плотностью врага у своей линии фронта
		var effort: Dictionary = {}
		var best_d := INF
		for bf in _band_fronts(positions, foe):
			var density := 0
			var by := float(bf[0])
			for reg in enemy:
				var c: Vector2 = intel[int(reg["uid"])]
				if absf(c.y - by) <= FRONT_HALF:
					density += _reg_alive_count(reg)
			if float(density) < best_d:
				best_d = float(density)
				effort = {"y": by, "x": float(bf[1])}
		if not effort.is_empty() and int(_effort.get(str(side), -99)) != int(effort["y"]):
			_effort[str(side)] = int(effort["y"])
			log_event("Штаб %s: главный удар — полоса y=%d" % [_side_name(side), int(effort["y"])])
		# резервы: тыловые полки в обороне идут на угрожаемый участок
		if not threat.is_empty():
			for reg in own:
				if bool(reg.get("player_order", false)):
					continue   # приказ командира (этап 10) старше штаба
				var c: Vector2 = intel[int(reg["uid"])]
				if _nearest_enemy_dist(c, enemy, intel) > RESERVE_DEPTH:
					var gx := float(threat["x"]) + (600.0 if side == Targets.Side.OPFOR else -600.0)
					reg["order"] = "defend"
					reg["goal"] = [gx, float(threat["y"])]
		# приказы боевых полков: цель — враг, или объект (этап 5), или сбор перед ударом
		var depot = _find_structure(side, "depot")
		var obj := _staff_objective(side, foe, intel)
		var n := 0
		for reg in own:
			if bool(reg.get("player_order", false)):
				continue   # приказ командира (этап 10) старше штаба
			if str(reg["type"]) != "line":
				continue
			var c: Vector2 = intel[int(reg["uid"])]
			var weak := _reg_alive_count(reg) <= WITHDRAW_UNITS * float((reg["units"] as Array).size()) \
				or float(reg.get("morale", 1.0)) < WITHDRAW_MORALE
			if weak:
				# отвод потрёпанных в тыл: маршевый маршрут к своему депо
				var dc: Vector2 = _center2(depot["center"]) if depot != null else Vector2(-c.x, c.y)
				reg["order"] = "defend"
				reg["goal"] = [dc.x, dc.y]
				if not _withdrawn.has(int(reg["uid"])):
					_withdrawn[int(reg["uid"])] = true
					log_event("Штаб %s: полк %d отведён в тыл на пополнение" % [_side_name(side), int(reg["uid"])])
				continue
			var gt := Vector2.ZERO
			if n % 2 == 0 and not obj.is_empty():
				gt = obj["pos"]   # каждый второй полк — на объект противника
			elif not effort.is_empty():
				gt = Vector2(float(effort["x"]) + (300.0 if side == Targets.Side.OPFOR else -300.0), float(effort["y"]))
			elif not enemy.is_empty():
				gt = _nearest_enemy_pos(c, enemy, intel)
			else:
				continue
			# концентрация: в атаку только при местном перевесе, иначе сбор за своим фронтом
			var own_s := _strength_near(positions, side, c)
			var foe_s := _strength_near(positions, foe, gt)
			if foe_s > 0 and float(own_s) < CONCENTRATE_RATIO * float(foe_s):
				var back: Vector2 = c + (Vector2(-1.0, 0.0) if side == Targets.Side.OPFOR else Vector2(1.0, 0.0)) * CONCENTRATE_BACK
				reg["order"] = "concentrate"
				reg["goal"] = [back.x, back.y]
			else:
				reg["order"] = "attack"
				reg["goal"] = [gt.x, gt.y]
			n += 1

# Объект противника для удара (этап 5): аэродром важнее склада, склад — завода.
func _staff_objective(side: int, foe: int, intel: Dictionary) -> Dictionary:
	var prio := {"airbase": 0, "depot": 1, "factory": 2}
	var best: Dictionary = {}
	var best_p := 99
	var c := Vector2.ZERO
	var regs: Array = state.get("regiments", [])
	for reg in regs:
		if int(reg["side"]) == side and _reg_has_alive(reg) and intel.has(int(reg["uid"])):
			c = intel[int(reg["uid"])]
			break
	for st in state.get("structures", []):
		if not bool(st.get("alive", true)) or int(st["side"]) != foe:
			continue
		var p := int(prio.get(str(st["kind"]), 5))
		if p < best_p:
			best_p = p
			var sc := _center2(st["center"])
			if c.distance_to(sc) > 9000.0:
				continue   # слишком далеко — не в этом наступлении
			var kind_name: String = {"airbase": "аэродром", "depot": "склад", "factory": "завод"}.get(str(st["kind"]), "объект")
			var key := "%s:%d" % [side, int(st["uid"])]
			if not _tasks.has(key):
				_tasks[key] = true
				log_event("Штаб %s: задача — взять/разрушить %s" % [_side_name(side), kind_name])
			best = {"pos": sc}
	return best

func _nearest_enemy_dist(c: Vector2, enemy: Array, intel: Dictionary) -> float:
	var d := INF
	for reg in enemy:
		d = minf(d, c.distance_to(intel[int(reg["uid"])]))
	return d

func _nearest_enemy_pos(c: Vector2, enemy: Array, intel: Dictionary) -> Vector2:
	var best: Vector2 = c
	var bd := INF
	for reg in enemy:
		var p: Vector2 = intel[int(reg["uid"])]
		var d := c.distance_to(p)
		if d < bd:
			bd = d
			best = p
	return best

# Живая сила стороны в радиусе 3200 от точки (для расчёта перевеса)
func _strength_near(positions: Dictionary, side: int, at: Vector2) -> int:
	var n := 0
	for reg in state.get("regiments", []):
		if int(reg["side"]) != side or not _reg_has_alive(reg) or not positions.has(int(reg["uid"])):
			continue
		if positions[int(reg["uid"])].distance_to(at) <= 3200.0:
			n += _reg_alive_count(reg)
	return n

# Передовые x стороны по полосам y (для штаба): [[y, x], ...]
func _band_fronts(positions: Dictionary, side: int) -> Array:
	var out: Array = []
	var y := -FRONT_EXT_Y
	while y <= FRONT_EXT_Y:
		var fx := -INF
		for reg in state.get("regiments", []):
			if int(reg["side"]) != side or not _reg_has_alive(reg) or not positions.has(int(reg["uid"])):
				continue
			var c: Vector2 = positions[int(reg["uid"])]
			if absf(c.y - y) > FRONT_HALF:
				continue
			var x := c.x if side == Targets.Side.ALLY else -c.x
			fx = maxf(fx, x)
		if fx > -INF:
			out.append([y, fx if side == Targets.Side.ALLY else -fx])
		y += FRONT_BAND
	return out

# Котёл (этап 4): полк, охваченный двумя полками противника с противоположных
# сторон, отрезан от снабжения — дух и б/к тают каждый такт, выход боем.
func _pocket_phase(positions: Dictionary) -> void:
	for reg in state.get("regiments", []):
		if not _reg_has_alive(reg) or not positions.has(int(reg["uid"])):
			continue
		var c: Vector2 = positions[int(reg["uid"])]
		var flankers: Array = []
		for foe in state.get("regiments", []):
			if int(foe["side"]) == int(reg["side"]) or not _reg_has_alive(foe) or not positions.has(int(foe["uid"])):
				continue
			var fc: Vector2 = positions[int(foe["uid"])]
			if fc.distance_to(c) <= POCKET_RADIUS:
				flankers.append(fc)
		var pocket := false
		if flankers.size() >= 2:
			var v1: Vector2 = (Vector2(flankers[0]) - c).normalized()
			var v2: Vector2 = (Vector2(flankers[1]) - c).normalized()
			pocket = v1.dot(v2) < -0.5   # клещи сомкнулись с противоположных сторон
		if pocket:
			reg["morale"] = clampf(float(reg.get("morale", 1.0)) - POCKET_MORALE, 0.0, 1.0)
			reg["ammo"] = clampf(float(reg.get("ammo", 1.0)) - POCKET_AMMO, 0.0, 1.0)
			if not _pocketed.has(int(reg["uid"])):
				_pocketed[int(reg["uid"])] = true
				log_event("Полк %d %s попал в котёл" % [int(reg["uid"]), _side_name(int(reg["side"]))])
		else:
			_pocketed.erase(int(reg["uid"]))

var _pocketed := {}   # uid полков в котле (для журнала, транзиентно)

# ------------------------------------------------- слой целей (этап 5)
# Захват структур: полк в CAPTURE_RADIUS от живого объекта при отсутствии
# защитников меняет его владельца (склад отдаёт половину запаса). Разрушенное
# восстанавливают инженеры: REPAIR_TICKS тактов, затем списание казны.
func _objectives_phase(positions: Dictionary) -> void:
	for st in state.get("structures", []):
		if not bool(st.get("alive", true)):
			continue
		var sc := _center2(st["center"])
		var attackers := 0
		var defenders := 0
		for reg in state.get("regiments", []):
			if not _reg_has_alive(reg) or not positions.has(int(reg["uid"])):
				continue
			if positions[int(reg["uid"])].distance_to(sc) <= CAPTURE_RADIUS:
				if int(reg["side"]) == int(st["side"]):
					defenders += 1
				else:
					attackers += 1
		if attackers > 0 and defenders == 0:
			st["side"] = 1 - int(st["side"])
			st["stock"] = float(st.get("stock", 0.0)) * 0.5
			log_event("%s захвачен %s" % [_struct_name(st), _side_name(int(st["side"]))])
	for st in state.get("structures", []):
		if bool(st.get("alive", true)):
			continue
		var side := int(st["side"])
		if _money(side) < REPAIR_COST:
			continue
		st["repair"] = int(st.get("repair", 0)) + 1
		if int(st["repair"]) >= REPAIR_TICKS:
			st["repair"] = 0
			st["alive"] = true
			st["stock"] = (DEPOT_START if str(st["kind"]) == "depot" else FACTORY_START) * 0.5
			var mon: Array = state["money"]
			mon[side] = _money(side) - REPAIR_COST
			log_event("%s восстановлен %s" % [_struct_name(st), _side_name(side)])

func _struct_name(st: Dictionary) -> String:
	return {"depot": "Склад", "factory": "Завод", "airbase": "Аэродром"}.get(str(st["kind"]), "Объект")

# ------------------------------------------------- конец войны (этап 6 плана §9)
# Условия проверяются на каждом такте после всех фаз: захват столицы противника
# (критическая территория — узел дорог в глубоком тылу), военное поражение
# (нет полков; или нет ни заводов, ни складов при сломленном духе). Распад:
# сторона без единого живого депо теряет по полку за такт — сдача в плен.
# Итог хранится в state.over {winner, reason}: такты войны останавливаются,
# карта и журнал показывают экран окончания войны.
func _victory_phase() -> bool:
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		var foe: int = 1 - side
		var kn: Dictionary = state.get("key_nodes", {})
		var cap_i := int(kn.get("opfor" if side == Targets.Side.OPFOR else "ally", -1))
		var nodes: Array = state.get("nodes", [])
		if cap_i >= 0 and cap_i < nodes.size() and int(nodes[cap_i]) == foe:
			_end_war(foe, "capital")
			return true
		var army := 0
		var morale_sum := 0.0
		for reg in state.get("regiments", []):
			if int(reg["side"]) != side or not _reg_has_alive(reg):
				continue
			army += 1
			morale_sum += float(reg.get("morale", 1.0))
		if army == 0:
			_end_war(foe, "no-army")
			return true
		var factories := 0
		var depots := 0
		for st in state.get("structures", []):
			if int(st["side"]) != side or not bool(st["alive"]):
				continue
			if str(st["kind"]) == "factory":
				factories += 1
			elif str(st["kind"]) == "depot":
				depots += 1
		if factories == 0 and depots == 0 and morale_sum / float(army) < MIL_BREAK_MORALE:
			_end_war(foe, "military")
			return true
	return false

# Распад: ни одного живого депо — снабжения нет, полки сдаются по одному за такт
func _collapse_phase() -> void:
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		if not war_over().is_empty():
			return
		var alive_depo := false
		for st0 in state.get("structures", []):
			if int(st0.get("side", -1)) == side and str(st0.get("kind", "")) == "depot" and bool(st0.get("alive", false)):
				alive_depo = true
				break
		var col: Dictionary = state.get("collapse", {})
		var key := str(side)
		if alive_depo:
			if col.has(key):
				col.erase(key)
				state["collapse"] = col
			continue
		# отсрочка: сторона без депо держится COLLAPSE_GRACE тактов (починка депо
		# за казну сбрасывает счётчик), дальше по одному полку за COLLAPSE_EVERY
		var n := int(col.get(key, 0)) + 1
		col[key] = n
		state["collapse"] = col
		if n < COLLAPSE_GRACE or (n - COLLAPSE_GRACE) % COLLAPSE_EVERY != 0:
			continue
		for reg in state.get("regiments", []):
			if int(reg["side"]) != side or not _reg_has_alive(reg):
				continue
			var cnt := _reg_alive_count(reg)
			for u in reg["units"]:
				u["alive"] = false
			reg["losses"] = int(reg.get("losses", 0)) + cnt
			log_event("Полк %d %s сдался в плен: снабжение потеряно" % [int(reg["uid"]), _side_name(side)])
			break
		var left := 0
		for reg2 in state.get("regiments", []):
			if int(reg2["side"]) == side and _reg_has_alive(reg2):
				left += 1
		if left == 0:
			_end_war(1 - side, "collapse")
		return

# Добровольная капитуляция (командирская карта, только хост): поражение своего альянса
func surrender() -> void:
	if state.is_empty() or not war_over().is_empty():
		return
	_end_war(Targets.Side.OPFOR, "surrender")

func _end_war(winner: int, reason: String) -> void:
	if not war_over().is_empty():
		return
	state["over"] = {"winner": winner, "reason": reason}
	log_event(war_over_text(state))

func war_over() -> Dictionary:
	var over = state.get("over", {})
	return over if over is Dictionary else {}

# Этап 12 плана (§13 сеть): компактный JSON-вид карты войны для клиента —
# уезжает событием "cm" (net.gd) вместо полной пересдачи "w". Содержит только
# то, что рисуют map.gd и меню планирования: полки (юниты сжаты в строку
# '0'/'1' в прежнем порядке — основная масса данных), структуры, конвои,
# авиазвенья, узлы дорог, столицы, задачи, итог войны, сводка и журнал.
func map_view() -> Dictionary:
	var regs: Array = []
	for reg in state.get("regiments", []):
		var un := ""
		for u in reg.get("units", []):
			un += "1" if bool(u.get("alive", true)) else "0"
		var r: Dictionary = {"uid": int(reg["uid"]), "side": int(reg["side"]), "type": str(reg["type"]),
			"center": reg["center"], "ammo": float(reg.get("ammo", 1.0)), "fuel": float(reg.get("fuel", 1.0)),
			"morale": float(reg.get("morale", 1.0)), "fatigue": float(reg.get("fatigue", 0.0)),
			"order": str(reg.get("order", "")), "player_order": bool(reg.get("player_order", false)),
			"supply_prio": bool(reg.get("supply_prio", false)), "units": un}
		if reg.has("goal"):
			r["goal"] = reg["goal"]
		regs.append(r)
	return {"war_clock": float(state.get("war_clock", 0.0)), "money": state.get("money", []),
		"player_faction": Factions.normalize(state.get("player_faction")),
		"nodes": state.get("nodes", []), "key_nodes": state.get("key_nodes", {}),
		"regiments": regs, "structures": state.get("structures", []),
		"convoys": state.get("convoys", []), "airs": state.get("airs", []),
		"tasks": state.get("tasks", []), "over": state.get("over", {}),
		"sum": summary(), "log": _log_tail(8)}

# Короткий хвост журнала для дельт карты: полный журнал тяжело слать каждый такт
func _log_tail(n: int) -> String:
	var entries: Array = state.get("log", [])
	var lines: Array = []
	for e in entries.slice(maxi(0, entries.size() - n), entries.size()):
		lines.append("#%d [%s] %s" % [int(e["n"]), str(e.get("t", "")), str(e["text"])])
	return "\n".join(lines)

# Текст экрана окончания войны по любому state (карта и меню читают без экземпляра)
static func war_over_text(st: Dictionary, localized := false) -> String:
	var over = st.get("over", {})
	if over == null or not (over is Dictionary) or (over as Dictionary).is_empty():
		return ""
	var o: Dictionary = over
	var who := "противника" if int(o.get("winner", 0)) == Targets.Side.OPFOR else "союзников"
	var why: String = {
		"capital": "взята столица",
		"no-army": "армия уничтожена",
		"military": "воевать нечем — заводы и склады потеряны, дух сломлен",
		"collapse": "снабжение потеряно, полки сдались в плен",
		"surrender": "командование объявило капитуляцию",
	}.get(str(o.get("reason", "")), "война окончена")
	var pattern := "ВОЙНА ОКОНЧЕНА: победа %s — %s"
	# В журнал и сетевую сводку по-прежнему попадает исходный текст.
	if localized:
		return str(TranslationServer.translate(pattern)) % [TranslationServer.translate(who), TranslationServer.translate(why)]
	return pattern % [who, why]

# ------------------------------------------------- меню планирования (этап 7)
# Оперативные задачи (§8/§10): штаб ставит игроку удар по объекту противника
# (аэродром > склад > завод) и перехват вражеского конвоя, с наградой из казны.
# Обновление — между вылетами (_command_phase) и при открытии меню планирования
# (refresh_tasks, только хост). Невыполнимые задачи (объект разрушен, конвой
# доехал/пропал) убираются. Выполнение засчитывает record_outcome (объект
# разрушен в вылете) и convoy_lost (конвой перехвачен).
func refresh_tasks() -> void:
	if state.is_empty() or not war_over().is_empty():
		return
	var tasks: Array = []
	for t in state.get("tasks", []):
		if bool(t.get("done", false)):
			continue
		if str(t["kind"]) == "strike":
			var st = _find_structure_uid(int(t["target"]))
			if st == null or not bool(st["alive"]) or int(st["side"]) != Targets.Side.OPFOR:
				continue
		else:
			var found := false
			for cv in state.get("convoys", []):
				if int(cv["uid"]) == int(t["target"]):
					found = true
					break
			if not found:
				continue
		tasks.append(t)
	var n := int(state.get("task_n", 0))
	var have := {}
	for t2 in tasks:
		have[str(t2["kind"]) + ":" + str(t2["target"])] = true
	if tasks.size() < TASKS_MAX:
		# задача-удар: важнейший живой объект противника (аэродром > склад > завод)
		var prio := {"airbase": 0, "depot": 1, "factory": 2}
		var best: Dictionary = {}
		var best_p := 99
		for st2 in state.get("structures", []):
			if int(st2["side"]) != Targets.Side.OPFOR or not bool(st2["alive"]):
				continue
			var p := int(prio.get(str(st2["kind"]), 5))
			if p < best_p and not have.has("strike:" + str(st2["uid"])):
				best_p = p
				best = st2
		if not best.is_empty():
			n += 1
			var text := "Ударить по %s противника" % _struct_name(best).to_lower()
			tasks.append({"uid": n, "kind": "strike", "target": int(best["uid"]),
				"text": text, "reward": float(TASK_REWARD.get(str(best["kind"]), 5.0)), "done": false})
			log_event("Штаб: новая задача — %s (награда %d)" % [text, roundi(float(TASK_REWARD.get(str(best["kind"]), 5.0)))])
	if tasks.size() < TASKS_MAX:
		# перехват: вражеский конвой в пути
		for cv in state.get("convoys", []):
			if int(cv["side"]) != Targets.Side.OPFOR or have.has("convoy:" + str(cv["uid"])):
				continue
			n += 1
			tasks.append({"uid": n, "kind": "convoy", "target": int(cv["uid"]),
				"text": "Перехватить конвой %d" % int(cv["uid"]), "reward": TASK_REWARD_CONV, "done": false})
			log_event("Штаб: новая задача — перехватить конвой %d (награда %d)" % [int(cv["uid"]), roundi(TASK_REWARD_CONV)])
			break
	state["tasks"] = tasks
	state["task_n"] = n

func _find_structure_uid(uid: int) -> Variant:
	for st in state.get("structures", []):
		if int(st["uid"]) == uid:
			return st
	return null

# Задача выполнена: награда — в казну союзников, запись в журнал
func _complete_task(kind: String, target: int) -> void:
	for t in state.get("tasks", []):
		if bool(t.get("done", false)) or str(t["kind"]) != kind or int(t["target"]) != target:
			continue
		t["done"] = true
		var reward := float(t.get("reward", 0.0))
		var mon: Array = state["money"]
		mon[Targets.Side.ALLY] = _money(Targets.Side.ALLY) + reward
		log_event("Задача выполнена: %s (награда %d в казну)" % [str(t.get("text", "")), roundi(reward)])
		return

# Ускорение войны (§10): такты исполняются пачкой без полной симуляции sim —
# позиции полков из state (центры), игрока «в мире» нет. war_clock идёт на
# время тактов. Конвои, запущенные вне вылета, стартуют с начала следующего
# (t0 = 0, как у недоезжевших). Возвращает спеки новых конвоев: вызывающий
# спавнит их в живой мир, когда он есть (не больше 64 тактов за вызов).
func fast_forward(ticks: int) -> Array:
	return _advance_ticks(mini(ticks, 64), TICK)

# При перегоне первый такт может быть уже частично пройден в полёте.
func _advance_ticks(ticks: int, first_step: float) -> Array:
	var launched: Array = []
	if state.is_empty() or ticks <= 0 or not war_over().is_empty():
		return launched
	for i in ticks:
		state["war_clock"] = float(state.get("war_clock", 0.0)) + (first_step if i == 0 else TICK)
		launched.append_array(_run_tick(0.0, {}, null))
		if not war_over().is_empty():
			break
	for cv in state.get("convoys", []):
		cv["t0"] = 0.0
	return launched

# Точка перегона: ближайшая дружественная база — своя (Terrain.BASE) или живой
# союзный аэродром подскока
func transit_dest(heli_pos: Vector2) -> Vector2:
	var dest := Vector2(Terrain.BASE_X, Terrain.BASE_Z)
	var bd := heli_pos.distance_to(dest)
	for st in state.get("structures", []):
		if str(st["kind"]) != "airbase" or int(st["side"]) != Targets.Side.ALLY or not bool(st["alive"]):
			continue
		var d := heli_pos.distance_to(_center2(st["center"]))
		if d < bd:
			bd = d
			dest = _center2(st["center"])
	return dest

# Возврат в планирование (§10): вертолёт «сам» перегоняется на базу — без
# симуляции полёта, но со временем войны: war_clock идёт на время перегона,
# такты исполняются пачкой. Возвращает спеки конвоев (см. fast_forward).
func transit_home(heli_pos: Vector2) -> Array:
	if state.is_empty() or not war_over().is_empty():
		return []
	var dest := transit_dest(heli_pos)
	var secs := heli_pos.distance_to(dest) / TRANSIT_SPEED
	# Полные такты уже входят во время перегона. Учитываем и остаток вылета.
	var total := secs + _tick_acc
	var ticks := int(total / TICK)
	var launched := _advance_ticks(ticks, TICK - _tick_acc)
	if not war_over().is_empty():
		_tick_acc = 0.0
		return launched
	_tick_acc = total - ticks * TICK
	state["war_clock"] = float(state["war_clock"]) + (_tick_acc if ticks > 0 else secs)
	return launched


# Разрешён ли возврат в планирование: вертолёт на дружественной территории
# (свои полки/структуры в PLANNING_FRIEND_RADIUS) и не под огнём (враги дальше
# PLANNING_ENEMY_RADIUS). Позиции — живые данные вылета, между вылетами — центры state.
func can_plan(heli_pos: Vector2, live_regs: Array = []) -> bool:
	var positions := _positions(live_regs)
	var enemy := false
	var friend := false
	for reg in state.get("regiments", []):
		if not _reg_has_alive(reg) or not positions.has(int(reg["uid"])):
			continue
		var d: float = positions[int(reg["uid"])].distance_to(heli_pos)
		if int(reg["side"]) == Targets.Side.OPFOR:
			if d <= PLANNING_ENEMY_RADIUS:
				enemy = true
		elif d <= PLANNING_FRIEND_RADIUS:
			friend = true
	for st in state.get("structures", []):
		if bool(st["alive"]) and int(st["side"]) == Targets.Side.ALLY \
				and _center2(st["center"]).distance_to(heli_pos) <= PLANNING_FRIEND_RADIUS:
			friend = true
	return friend and not enemy

# ------------------------------------------------- авиация сторон (этап 9, §12)
# Запуск звена налёта: важнейший живой объект противника (склад > завод >
# аэродром), вылет со своего аэродрома/депо/базы. Полёт — чистая функция
# war_clock, результат — на прибытии (_air_phase).
func _air_launch() -> void:
	if randf() > AIR_LAUNCH_CHANCE:
		return
	var wc := float(state.get("war_clock", 0.0))
	var airs: Array = state.get("airs", [])
	var n := int(state.get("air_n", 0))
	# налёты: сперва фронтовые аэродромы и завод, депо — в последнюю очередь.
	# Раньше депо выгорало за пару волн, и сторона мгновенно теряла снабжение:
	# вся армия сдавалась в плен, война не успевала начаться
	var prio := {"airbase": 0, "factory": 1, "depot": 2}
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		var foe: int = 1 - side
		var best: Dictionary = {}
		var best_p := 99
		for st in state.get("structures", []):
			if int(st["side"]) != foe or not bool(st["alive"]):
				continue
			var p := int(prio.get(str(st["kind"]), 5))
			if p < best_p:
				best_p = p
				best = st
		if best.is_empty():
			continue
		var home := _air_home(side)
		var to := _center2(best["center"])
		var dist := home.distance_to(to)
		if dist < 1000.0:
			continue
		n += 1
		airs.append({"uid": 10000 + n, "side": side, "kind": "raid",
			"from": [home.x, home.y], "to": [to.x, to.y],
			"t0": wc, "eta": wc + dist / AIR_SPEED, "target": int(best["uid"])})
		log_event("Звено %s вылетело: цель — %s" % [_side_name(side), _struct_name(best).to_lower()])
	state["airs"] = airs
	state["air_n"] = n

func _air_home(side: int) -> Vector2:
	for st in state.get("structures", []):
		if int(st["side"]) == side and str(st["kind"]) == "airbase" and bool(st["alive"]):
			return _center2(st["center"])
	var depot = _find_structure(side, "depot")
	if depot != null and bool(depot["alive"]):
		return _center2(depot["center"])
	return Vector2(Terrain.BASE_X, Terrain.BASE_Z) if side == Targets.Side.ALLY \
		else Vector2(-Terrain.BASE_X, Terrain.BASE_Z)

# Позиция звена в полёте — чистая функция war_clock
func _air_pos(air: Dictionary, wc: float) -> Vector2:
	var from := _center2(air["from"])
	var to := _center2(air["to"])
	var dur := maxf(1.0, float(air["eta"]) - float(air["t0"]))
	return from.lerp(to, clampf((wc - float(air["t0"])) / dur, 0.0, 1.0))

# Ход полётов на такте: перехват игроком (вражеское звено в радиусе от вертолёта),
# на прибытии — ПВО у цели с шансом сбивает звено, иначе шанс разрушить объект
func _air_phase(player_pos) -> void:
	var wc := float(state.get("war_clock", 0.0))
	var kept: Array = []
	for air in state.get("airs", []):
		var pos := _air_pos(air, wc)
		if int(air["side"]) == Targets.Side.OPFOR and player_pos != null \
				and pos.distance_to(Vector2(player_pos)) <= AIR_INTERCEPT_RADIUS:
			var mon: Array = state["money"]
			mon[Targets.Side.ALLY] = _money(Targets.Side.ALLY) + AIR_INTERCEPT_REWARD
			log_event("Звено противника перехвачено вашим огнём (награда %d в казну)" % roundi(AIR_INTERCEPT_REWARD))
			continue
		if wc < float(air["eta"]):
			kept.append(air)
			continue
		var tgt = _find_structure_uid(int(air["target"]))
		if tgt != null and bool(tgt["alive"]):
			var tc := _center2(tgt["center"])
			var guarded := false
			for reg in state.get("regiments", []):
				if str(reg["type"]) == "aa" and int(reg["side"]) == int(tgt["side"]) \
						and _reg_has_alive(reg) and _center2(reg["center"]).distance_to(tc) <= AIR_AA_RADIUS:
					guarded = true
					break
			if guarded and randf() < AIR_AA_P:
				log_event("ПВО %s сбила звено налёта у %s" % [_side_name(int(tgt["side"])), _struct_name(tgt).to_lower()])
			elif randf() < AIR_STRIKE_P:
				tgt["alive"] = false
				log_event("Налёт %s: %s разрушен" % [_side_name(int(air["side"])), _struct_name(tgt).to_lower()])
				if int(air["side"]) == Targets.Side.ALLY:
					_complete_task("strike", int(air["target"]))
			else:
				log_event("Налёт %s отбит: %s уцелел" % [_side_name(int(air["side"])), _struct_name(tgt).to_lower()])
	state["airs"] = kept

# ------------------------------------------------- командирская карта (этап 10, §6)
# Приказ командира полку союзников (клик по карте войны в планировании).
# order: "attack" (цель — точка/враг), "move" (выдвижение и удержание точки),
# "retreat" (отход к своему складу), "auto" (вернуть полк под управление штаба).
# Приказ командира старше штаба: _staff_phase и _command_phase его не перебивают.
# Возвращает "" при успехе, иначе текст ошибки для строки статуса меню.
func commander_order(uid: int, order: String, goal) -> String:
	if not war_over().is_empty():
		return "Война окончена"
	for reg in state.get("regiments", []):
		if int(reg["uid"]) != uid or int(reg["side"]) != Targets.Side.ALLY or not _reg_has_alive(reg):
			continue
		if order == "auto":
			reg["player_order"] = false
			log_event("Командир: полк %d возвращён под управление штаба" % uid)
			return ""
		var g := _center2(goal) if goal != null else Vector2.ZERO
		if order == "attack" and goal == null:
			return "Цель атаки не выбрана"
		var title := str({"attack": "атаковать", "move": "выдвижение", "retreat": "отход к складу"}.get(order, order))
		if order == "retreat":
			var depot = _find_structure(Targets.Side.ALLY, "depot")
			if depot == null or not bool(depot["alive"]):
				return "Нет живого склада для отхода"
			g = _center2(depot["center"])
			order = "move"
		if order == "move":
			order = "defend"
		reg["order"] = order
		reg["goal"] = [g.x, g.y]
		reg["player_order"] = true
		log_event("Командир: полк %d — %s (%d, %d)" % [uid, title, roundi(g.x), roundi(g.y)])
		return ""
	return "Полк не найден"

# Приоритет подвоза полку: конвои со склада идут к нему первыми
func toggle_supply_prio(uid: int) -> String:
	if not war_over().is_empty():
		return "Война окончена"
	for reg in state.get("regiments", []):
		if int(reg["uid"]) == uid and int(reg["side"]) == Targets.Side.ALLY:
			reg["supply_prio"] = not bool(reg.get("supply_prio", false))
			log_event("Командир: полк %d — приоритет подвоза %s" % [uid, "включён" if bool(reg["supply_prio"]) else "снят"])
			return ""
	return "Полк не найден"

# Проверка места под новый склад: свой узел дорог, рядом нет живых структур,
# казна не пуста. Возвращает "" или текст ошибки
func can_build_depot(node_idx: int) -> String:
	if not war_over().is_empty():
		return "Война окончена"
	if node_idx < 0 or node_idx >= Terrain.ROAD_NODES.size():
		return "Это не узел дорог"
	var nodes: Array = state.get("nodes", [])
	if node_idx >= nodes.size() or int(nodes[node_idx]) != Targets.Side.ALLY:
		return "Узел не наш"
	var p: Vector2 = Terrain.ROAD_NODES[node_idx]
	for st in state.get("structures", []):
		if bool(st.get("alive", true)) and _center2(st["center"]).distance_to(p) < REAR_SPOT_GAP:
			return "Рядом уже есть структура"
	if _money(Targets.Side.ALLY) < NEW_DEPOT_COST:
		return "Нужно %d в казне" % roundi(NEW_DEPOT_COST)
	return ""

# Закладка нового склада за казну (клик по своему узлу дорог на карте)
func build_depot(node_idx: int) -> String:
	var err := can_build_depot(node_idx)
	if err != "":
		return err
	var p: Vector2 = Terrain.ROAD_NODES[node_idx]
	(state["structures"] as Array).append({"uid": _struct_uid_next(), "side": Targets.Side.ALLY,
		"kind": "depot", "center": [p.x, p.y], "alive": true, "stock": 0.0})
	var mon: Array = state["money"]
	mon[Targets.Side.ALLY] = _money(Targets.Side.ALLY) - NEW_DEPOT_COST
	log_event("Командир: заложен новый склад (узел %d) за %d" % [node_idx, roundi(NEW_DEPOT_COST)])
	return ""

func _find_structure(side: int, kind: String) -> Variant:
	for st in state.get("structures", []):
		if int(st["side"]) == side and str(st["kind"]) == kind:
			return st
	return null

func _reg_has_alive(reg: Dictionary) -> bool:
	for u in reg["units"]:
		if bool(u["alive"]):
			return true
	return false

# Доставка конвоя в депо (сигнал targets.supply_arrived, только хост)
func deliver_depot(uid: int, ammo: float) -> void:
	if not war_over().is_empty():
		return
	for st in state.get("structures", []):
		if int(st["uid"]) == uid and bool(st["alive"]) and str(st["kind"]) == "depot":
			st["stock"] = minf(float(st.get("stock", 0.0)) + ammo, DEPOT_CAP)
			log_event("Конвой доставил груз на склад %s" % _side_name(int(st["side"])))
			return

# Доставка конвоя в полк (только хост); б/к и топливо — в пулы полка, подвоз поднимает дух
func deliver_regiment(uid: int, ammo: float, fuel: float) -> void:
	if not war_over().is_empty():
		return
	for reg in state.get("regiments", []):
		if int(reg["uid"]) == uid:
			reg["ammo"] = clampf(float(reg.get("ammo", 0.0)) + ammo, 0.0, 1.0)
			reg["fuel"] = clampf(float(reg.get("fuel", 0.0)) + fuel, 0.0, 1.0)
			if ammo > 0.0:
				reg["morale"] = clampf(float(reg.get("morale", 1.0)) + MORALE_SUPPLY, 0.0, 1.0)
				reg["fatigue"] = clampf(float(reg.get("fatigue", 0.0)) - MORALE_SUPPLY * 0.5, 0.0, 1.0)
				log_event("Конвой доставил б/к полку %d (%s)" % [uid, _side_name(int(reg["side"]))])
			return

# Записать итог вылета: сверить uid'ы выживших на поле с состоянием, списать б/к по счётчику
# выстрелов opfor (shots: {uid: {b, r}}), топливо — по пройденному пути, живучесть депо/заводов
# и потерянные конвои — с поля. Возвращает суммарные потери обеих сторон (юниты полков).
func record_outcome(tg, shots: Dictionary = {}) -> int:
	var alive := {}
	for t in tg.targets:
		alive[int(t.uid)] = bool(t.alive)
	var losses := {"opfor": 0, "ally": 0}
	var spent := {"opfor": 0.0, "ally": 0.0}
	var marched := {}
	var centers := {}
	for r in tg.regiments:
		if int(r.uid) >= 0:
			marched[int(r.uid)] = float(r.marched)   # метры — топливо и усталость от пути
			centers[int(r.uid)] = [r.center.x, r.center.y]   # фронт сдвинулся — запоминаем позиции полков
	for reg in state.get("regiments", []):
		var side: String = "opfor" if int(reg["side"]) == Targets.Side.OPFOR else "ally"
		var lost := 0
		for u in reg["units"]:
			var uid := int(u["uid"])
			var now: bool = alive.get(uid, false)
			if bool(u["alive"]) and not now:
				reg["losses"] = int(reg.get("losses", 0)) + 1
				losses[side] += 1
				lost += 1
			# оживления нет: юнит, погибший в стыке вдали от игрока (этап 3),
			# остаётся мёртвым, даже если в живом симе его запись ещё жива
			if not now:
				u["alive"] = false
		var f: float = 0.0
		for u2 in reg["units"]:
			var s: Dictionary = shots.get(int(u2["uid"]), {})
			f += float(s.get("b", 0)) / POOL_BULLET + float(s.get("r", 0)) / POOL_ROCKET
		spent[side] += f
		reg["ammo"] = clampf(float(reg.get("ammo", 1.0)) - f, 0.0, 1.0)
		var m: float = float(marched.get(int(reg["uid"]), 0.0))
		reg["fuel"] = clampf(float(reg.get("fuel", 1.0)) - m * FUEL_PER_M, 0.0, 1.0)
		# мораль: потери ломают дух (отдых и усталость ведутся тактами войны, war_tick)
		reg["morale"] = clampf(float(reg.get("morale", 1.0)) - MORALE_PER_LOSS * lost, 0.0, 1.0)
		reg["fatigue"] = clampf(float(reg.get("fatigue", 0.0)) + m * FATIGUE_PER_M, 0.0, 1.0)
		if centers.has(int(reg["uid"])):
			reg["center"] = centers[int(reg["uid"])]
	for st in state.get("structures", []):
		var was: bool = bool(st["alive"])
		st["alive"] = bool(alive.get(int(st["uid"]), was))
		if was and not bool(st["alive"]):
			log_event("Уничтожен %s: %s" % [{"depot": "склад", "factory": "завод", "airbase": "аэродром"}.get(str(st["kind"]), "объект"), _side_name(int(st["side"]))])
			if int(st["side"]) == Targets.Side.OPFOR:
				_complete_task("strike", int(st["uid"]))
	var conv_lost := _conv_lost
	# конвои: уничтоженные уже выброшены (convoy_lost), недоезжевшие продолжат
	# в следующем вылете — выезд в его начале (t0 = 0)
	var flown: Array = []
	for cv in state.get("convoys", []):
		if bool(alive.get(int(cv["uid"]), true)):
			cv["t0"] = 0.0
			flown.append(cv)
	state["convoys"] = flown
	_conv_lost = 0
	state["sorties"] = int(state.get("sorties", 0)) + 1
	var ledger: Array = state.get("ledger", [])
	ledger.append({"n": int(state["sorties"]), "losses": losses, "spent": spent, "convoys": conv_lost})
	while ledger.size() > LEDGER_MAX:
		ledger.pop_front()
	state["ledger"] = ledger
	return int(losses["opfor"]) + int(losses["ally"])

# В JSON номера читаются как float. Принимаем точно представимые целые числа.
static func _log_number(value: Variant) -> int:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and value >= 0 and value < 9007199254740991 and value == floor(value):
		return int(value)
	return 0

# Журнал необязателен. Сохраняем последние читаемые записи и общий счётчик.
func _restore_log() -> void:
	var source = state.get("log")
	var entries: Array = []
	var counter := _log_number(state.get("log_n"))
	if source is Array:
		for i in range(source.size() - 1, -1, -1):
			var entry = source[i]
			if not entry is Dictionary or not entry.get("text") is String:
				continue
			var number := _log_number(entry.get("n"))
			if number == 0:
				continue
			entries.append(entry)
			counter = maxi(counter, number)
			if entries.size() == LOG_MAX:
				break
		entries.reverse()
	state["log"] = entries
	state["log_n"] = counter

# Журнал войны (шаг 6): запись в state.log (последние LOG_MAX) и дописывание в файл
# user://logs/<save>.log — файл живёт отдельно от сейва и читается даже вне игры.
func log_event(text: String) -> void:
	if state.is_empty():
		return
	var entries: Array = state.get("log", [])
	var n := int(state.get("log_n", 0)) + 1
	state["log_n"] = n
	var stamp := Time.get_datetime_string_from_system()
	entries.append({"n": n, "t": stamp, "text": text})
	while entries.size() > LOG_MAX:
		entries.pop_front()
	state["log"] = entries
	var line := "#%d [%s] %s" % [n, stamp, text]
	if _hold_journal:
		_held_lines.append(line)
	else:
		_append_to_journal(line)

func _append_to_journal(line: String) -> void:
	var path := LOG_DIR + "/" + save_name() + ".log"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(line)
	f.close()

# Текст журнала для меню (в хронологическом порядке)
func log_text() -> String:
	var lines: Array = []
	for e in state.get("log", []):
		lines.append("#%d [%s] %s" % [int(e["n"]), str(e.get("t", "")), str(e["text"])])
	return "\n".join(lines)

func _money(side: int) -> float:
	var m: Array = state.get("money", [MONEY_START, MONEY_START])
	return float(m[side]) if side < m.size() else MONEY_START

func _side_name(side: int) -> String:
	return "противника" if side == Targets.Side.OPFOR else "союзников"

func _center2(c) -> Vector2:
	if c is Vector2:
		return c
	return Vector2(float(c[0]), float(c[1]))

# Командиры сторон (шаг 6, только хост, между вылетами): покупки пополнений,
# формирование новых полков и приказы полкам на следующий вылет. Марш к цели
# в бою считает targets.gd как чистую функцию общего clock — у клиента так же.
func _command_phase() -> void:
	refresh_tasks()   # задачи штаба обновляются между вылетами (только хост)
	for side in [Targets.Side.OPFOR, Targets.Side.ALLY]:
		var money := _money(side)
		var regs: Array = []
		for reg in state.get("regiments", []):
			if int(reg["side"]) == side:
				regs.append(reg)
		# 1) пополнение: восстанавливаем погибшие юниты в полках (дешёвые сначала)
		var bought := 0
		var spent := 0.0
		for reg in regs:
			if not _reg_has_alive(reg):
				continue
			var dead: Array = []
			for u in reg["units"]:
				if not bool(u["alive"]):
					dead.append(u)
			dead.sort_custom(func(a, b): return float(COST.get(str(a["kind"]), 1.0)) < float(COST.get(str(b["kind"]), 1.0)))
			for u in dead:
				var cost := float(COST.get(str(u["kind"]), 1.0))
				if money < cost:
					break
				money -= cost
				spent += cost
				u["alive"] = true
				bought += 1
		var mon: Array = state["money"]
		mon[side] = money
		if bought > 0:
			log_event("Командир %s: куплено пополнение — %d юнитов за %d" % [_side_name(side), bought, roundi(spent)])
		# 2) новый полк, если казна позволяет и полков меньше лимита
		var alive_regs := 0
		for reg in regs:
			if _reg_has_alive(reg):
				alive_regs += 1
		if money >= NEW_REG_COST and alive_regs < NEW_REG_CAP and _add_new_regiment(side):
			var mon2: Array = state["money"]
			mon2[side] = money - NEW_REG_COST
			money -= NEW_REG_COST
			log_event("Командир %s: сформирован новый полк" % _side_name(side))
		# 2b) закладка склада за казну (этап 10): складов меньше двух — штаб строит в тылу,
		#     деньги копит сверх резерва на новый полк
		var depots := 0
		for st in state.get("structures", []):
			if int(st["side"]) == side and str(st["kind"]) == "depot" and bool(st["alive"]):
				depots += 1
		var spots := _rear_spots(side, 1)
		if money >= NEW_REG_COST + NEW_DEPOT_COST and depots < 2 and not spots.is_empty():
			var sp: Vector2 = spots[0]
			(state["structures"] as Array).append({"uid": _struct_uid_next(), "side": side,
				"kind": "depot", "center": [sp.x, sp.y], "alive": true, "stock": 0.0})
			money -= NEW_DEPOT_COST
			var mon3: Array = state["money"]
			mon3[side] = money
			log_event("Командир %s: заложен новый склад в тылу" % _side_name(side))
		# 3) приказы: здоровые линейные полки — в атаку (к ближайшему живому вражескому полку,
		#    без живых врагов — к вражескому складу); ослабленные духом/б/к/усталостью — в оборону;
		#    артиллерия и ПВО держат позиции
		var enemy_regs: Array = []
		for reg in state.get("regiments", []):
			if int(reg["side"]) != side and _reg_has_alive(reg):
				enemy_regs.append(reg)
		var n_attack := 0
		var n_defend := 0
		for reg in regs:
			if not _reg_has_alive(reg):
				continue
			if bool(reg.get("player_order", false)):
				continue   # приказ командира (этап 10) старше штаба
			var c := _center2(reg["center"])
			var weak: bool = float(reg.get("morale", 1.0)) < 0.5 or float(reg.get("ammo", 1.0)) < 0.35 \
				or float(reg.get("fatigue", 0.0)) > 0.6
			if str(reg["type"]) != "line" or weak:
				reg["order"] = "defend"
				var depot = _find_structure(side, "depot")
				var dc: Vector2 = _center2(depot["center"]) if depot != null else Vector2.ZERO
				var back := c + (dc - c).normalized() * 700.0
				reg["goal"] = [back.x, back.y]
				n_defend += 1
				continue
			var best: Dictionary = {}
			var bd := INF
			for e in enemy_regs:
				var d := c.distance_to(_center2(e["center"]))
				if d < bd:
					bd = d
					best = e
			var gt := Vector2.ZERO
			if not best.is_empty():
				gt = _center2(best["center"])
			else:
				var edepot = _find_structure(1 - side, "depot")
				gt = _center2(edepot["center"]) if edepot != null else Vector2(-c.x, c.y)
			reg["order"] = "attack"
			reg["goal"] = [gt.x, gt.y]
			n_attack += 1
		if n_attack + n_defend > 0:
			log_event("Командир %s: приказы — в атаку %d, в оборону %d" % [_side_name(side), n_attack, n_defend])

# Новый полк сокращённого состава у своего склада (uid юнитов и полка — свежие)
func _add_new_regiment(side: int) -> bool:
	var depot = _find_structure(side, "depot")
	if depot == null or not bool(depot["alive"]):
		return false
	var dc := _center2(depot["center"])
	var c := dc + Vector2(-600.0 if side == Targets.Side.OPFOR else 600.0, 250.0)
	var max_reg := -1
	var max_unit := -1
	for reg in state.get("regiments", []):
		max_reg = maxi(max_reg, int(reg["uid"]))
		for u in reg["units"]:
			max_unit = maxi(max_unit, int(u["uid"]))
	var units: Array = []
	for comp in NEW_REG_COMPOSITION:
		for k in int(comp[1]):
			max_unit += 1
			units.append({"uid": max_unit, "kind": comp[0], "alive": true})
	(state["regiments"] as Array).append({"uid": max_reg + 1, "side": side, "type": "line",
		"center": [c.x, c.y], "ammo": 1.0, "fuel": 1.0, "morale": 1.0, "fatigue": 0.0,
		"losses": 0, "units": units})
	return true

func title() -> String:
	return tr("вылетов: %d · живых юнитов: %d") % [int(state.get("sorties", 0)), _alive_count()]

# Сводка для меню: потери по сторонам, худший б/к и топливо живых полков, целость логистики
func summary(localized := false) -> String:
	var lo := 0
	var la := 0
	var min_a := 1.0
	var min_f := 1.0
	var min_m := 1.0
	var max_t := 0.0
	for reg in state.get("regiments", []):
		var alive_any := false
		for u in reg["units"]:
			if bool(u["alive"]):
				alive_any = true
				break
		if alive_any:
			min_a = minf(min_a, float(reg.get("ammo", 1.0)))
			min_f = minf(min_f, float(reg.get("fuel", 1.0)))
			min_m = minf(min_m, float(reg.get("morale", 1.0)))
			max_t = maxf(max_t, float(reg.get("fatigue", 0.0)))
		lo += int(reg.get("losses", 0)) if int(reg["side"]) == Targets.Side.OPFOR else 0
		la += int(reg.get("losses", 0)) if int(reg["side"]) == Targets.Side.ALLY else 0
	var f_ok := 0
	var d_ok := 0
	for st in state.get("structures", []):
		if not bool(st["alive"]):
			continue
		if str(st["kind"]) == "factory":
			f_ok += 1
		elif str(st["kind"]) == "depot":
			d_ok += 1
	var pattern := "потерь враг/свои: %d/%d · война: %s · худший б/к: %d%% · топливо: %d%% · дух: %d%% · усталость: %d%% · заводы %d/2 · депо %d/2 · казна %d/%d"
	return (tr(pattern) if localized else pattern) \
		% [lo, la, _war_time(localized), roundi(min_a * 100.0), roundi(min_f * 100.0), roundi(min_m * 100.0), roundi(max_t * 100.0), f_ok, d_ok,
		roundi(_money(Targets.Side.OPFOR)), roundi(_money(Targets.Side.ALLY))] \
		+ ("" if war_over().is_empty() else " · " + war_over_text(state, localized))

# Игровое время войны (war_clock): «3 д. 07:25»
func _war_time(localized := false) -> String:
	var wc := maxf(0.0, float(state.get("war_clock", 0.0)))
	var days := int(wc / 86400.0)
	var hh := int(fmod(wc, 86400.0) / 3600.0)
	var mm := int(fmod(wc, 3600.0) / 60.0)
	var pattern := "%d д. %02d:%02d"
	return (tr(pattern) if localized else pattern) % [days, hh, mm]

func _alive_count() -> int:
	var n := 0
	for reg in state.get("regiments", []):
		for u in reg["units"]:
			if bool(u["alive"]):
				n += 1
	return n

# Имя файла хранит время с точностью до секунды. Не занимаем чужое
# имя даже при наличии только резервной копии или журнала.
static func _free_timestamp(world_seed: int, stamp: int) -> int:
	while true:
		var slot := "campaign_%d_%d" % [world_seed, stamp]
		var path := SAVE_DIR + "/" + slot + ".json"
		if not (FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak") \
				or FileAccess.file_exists(path + ".tmp") or FileAccess.file_exists(LOG_DIR + "/" + slot + ".log")):
			break
		stamp += 1
	return stamp

func save_name() -> String:
	return "campaign_%d_%d" % [int(state.get("seed", 0)), int(state.get("created", 0))]

# Старые сохранения могут не содержать казны или счётчиков. Проверяем те
# значения, которые миграция перенесёт в следующий файл без изменений.
static func _valid_progress(data: Dictionary) -> bool:
	var current: bool = data.get("version", 0) == VERSION
	if current and not data.has("war_clock"):
		return false
	var clock = data.get("war_clock", 0)
	if typeof(clock) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(clock) or clock < 0:
		return false
	if not data.get("ledger", []) is Array:
		return false
	for key in ["tick_n", "sorties"]:
		var count = data.get(key, 0)
		if typeof(count) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(count) or count < 0 or count != floor(count):
			return false
	var funds = data.get("money")
	if not funds is Array or funds.size() < 2:
		return not current
	for i in 2:
		if typeof(funds[i]) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(funds[i]):
			return false
	return true

# Пустой словарь означает повреждённый файл. Новые версии не откатываем к резервной копии.
static func _read_save(path: String, info: Dictionary = {}) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		info["failed"] = FileAccess.file_exists(path)
		return {}
	var length := f.get_length()
	var bytes := f.get_buffer(length)
	if bytes.size() != length:
		info["failed"] = true
		return {}
	info["bytes"] = bytes
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	var version = data.get("version", 0)
	if typeof(version) not in [TYPE_INT, TYPE_FLOAT]:
		return {}
	if version > VERSION:
		return data
	if not is_finite(version) or version < 0 or version != floor(version):
		return {}
	if not data.has_all(["seed", "created", "regiments"]):
		return {}
	for key in ["seed", "created"]:
		var number = data[key]
		if typeof(number) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(number) or number != floor(number):
			return {}
	if not _valid_progress(data):
		return {}
	for key in ["regiments", "structures", "convoys"]:
		if not data.get(key, []) is Array:
			return {}
		for item in data.get(key, []):
			if not item is Dictionary:
				return {}
	# Состав нужен и в старых сейвах. Иначе файл пройдёт загрузку, а при
	# следующей записи вытеснит исправную резервную копию.
	for reg in data["regiments"]:
		if not reg.get("units") is Array:
			return {}
		for unit in reg["units"]:
			if not unit is Dictionary or typeof(unit.get("uid")) not in [TYPE_INT, TYPE_FLOAT] \
					or not unit.get("kind") is String or not unit.get("alive") is bool:
				return {}
	return data

signal save_finished(ok: bool)

# Сравниваем только перед переходом в чужую игру, без сериализации каждый кадр.
func has_unsaved_changes() -> bool:
	return sortie_pending or _saved_digest.is_empty() or JSON.stringify(state).sha256_text() != _saved_digest

# Пока идёт вылет, окно можно отменить даже после ошибки записи.
# Считаем итог на копии и дописываем журнал только после замены файла.
func save_before_leaving(targets, totals: Dictionary) -> bool:
	if not sortie_pending:
		return save()
	var previous := state
	var previous_count := _conv_lost
	state = state.duplicate(true)
	_hold_journal = true
	var result := record_outcome(targets, totals)
	_hold_journal = false
	var ok := _write_save()
	if ok:
		sortie_pending = false
		last_losses = result
		for line in _held_lines:
			_append_to_journal(line)
	else:
		state = previous
		_conv_lost = previous_count
	_held_lines.clear()
	save_finished.emit(ok)
	return ok

func save() -> bool:
	var ok := _write_save()
	if not ok:
		_saved_digest = ""
	save_finished.emit(ok)
	return ok

func _write_save() -> bool:
	if state.is_empty() or not _valid_progress(state) or DirAccess.make_dir_recursive_absolute(SAVE_DIR) != OK:
		return false
	var path := SAVE_DIR + "/" + save_name() + ".json"
	var tmp := path + ".tmp"
	var backup := path + ".bak"
	var info := {}
	var previous := _read_save(path, info)
	if info.get("failed", false) or previous.get("version", 0) > VERSION:
		return false
	var backup_info := {}
	if _read_save(backup, backup_info).get("version", 0) > VERSION or backup_info.get("failed", false):
		return false
	var root := DirAccess.open("user://")
	if not root:
		return false
	for name in [path, backup, tmp]:
		if root.is_link(name) or root.dir_exists(name):
			return false
	if FileAccess.file_exists(tmp):
		var status := {}
		var pending := _read_save(tmp, status)
		if status.get("failed", false) or pending.get("version", 0) > VERSION:
			return false
		# Целую временную запись сначала переносим в резервную копию.
		if not pending.is_empty() and not _occupied(root, path) and not _occupied(root, backup):
			if _orphan(save_name(), pending).is_empty() or DirAccess.rename_absolute(tmp, backup) != OK:
				return false
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	var text := JSON.stringify(state)
	var written := f.store_string(text)
	f.close()
	if not written or FileAccess.get_file_as_string(tmp) != text:
		return false
	# Не заменяем исправную копию повреждённым файлом.
	var rotated := previous.is_empty() or DirAccess.rename_absolute(path, backup) == OK
	if not rotated or DirAccess.rename_absolute(tmp, path) != OK:
		if rotated and not previous.is_empty():
			DirAccess.rename_absolute(backup, path)
		# В Windows при занятом исходнике rename может удалить назначение
		# ещё до отказа. Возвращаем прежнюю копию только на свободное место.
		if backup_info.has("bytes") and not _occupied(root, backup):
			var restore := FileAccess.open(backup, FileAccess.WRITE)
			if restore:
				restore.store_buffer(backup_info.bytes)
				restore.close()
		return false
	_saved_digest = text.sha256_text()
	return true

func load_save(sname: String, for_planning := false) -> bool:
	if sname.is_empty() or sname != sname.get_file():
		return false
	var path := SAVE_DIR + "/" + sname + ".json"
	var info := {}
	var parsed := _read_save(path, info)
	# Занятый основной файл может быть новее копии. Предлагаем повторить загрузку.
	if info.get("failed", false):
		return false
	var recovered := parsed.is_empty()
	if recovered:
		parsed = _read_save(path + ".bak")
		if parsed.is_empty():
			parsed = _orphan(sname)
	if parsed.is_empty() or parsed.get("version", 0) > VERSION:
		return false
	state = parsed
	# У ручной копии внутри осталось имя другого слота. Не трогаем ни этот
	# слот, ни его журнал, ни саму копию. При записи появится новая кампания.
	var imported := sname != save_name()
	if imported:
		var now := int(Time.get_unix_time_from_system())
		if now == int(state["created"]):
			now += 1
		state["created"] = _free_timestamp(int(state["seed"]), now)
	sortie_pending = false
	last_losses = 0
	_conv_lost = 0
	var ticks = parsed.get("tick_n")
	_migrate()
	_restore_log()
	# Вблизи границы минуты округление общего времени может перенести
	# ещё не выполненный такт на минуту вперёд или повторить уже выполненный.
	var clock := float(state["war_clock"])
	_tick_acc = fposmod(clock, TICK)
	if typeof(ticks) in [TYPE_INT, TYPE_FLOAT] and ticks >= 0 and ticks == floor(ticks):
		var elapsed := clock - float(ticks) * TICK
		# Для старых сохранений с несогласованными счётчиками оставляем остаток.
		if elapsed >= -0.000001 and elapsed <= TICK + 0.000001:
			_tick_acc = clampf(elapsed, 0.0, TICK)
	# Стартовое заполнение плана относится к загрузке, а не к действиям игрока.
	# Просмотр журнала и карты ничего не добавляет. Ручные копии и восстановленные
	# файлы по-прежнему требуют явной записи в свой слот.
	if for_planning and war_over().is_empty():
		refresh_tasks()
	_saved_digest = "" if imported or recovered else JSON.stringify(state).sha256_text()
	return true

# Удаляем только имена, которые могла создать сама игра (см. save_name).
static func _game_slot(slot: String) -> bool:
	var parts := slot.split("_")
	if parts.size() != 3 or parts[0] != "campaign":
		return false
	for i in [1, 2]:
		if not parts[i].is_valid_int() or str(parts[i].to_int()) != parts[i]:
			return false
	# За пределами 1970–9999 считаем имя ручной копией и не удаляем её.
	var stamp := parts[2].to_int()
	return stamp >= 0 and stamp <= 253402300799

# Время создания зашито в имени. В списке не читаем содержимое каждой кампании.
static func created_at(slot: String) -> int:
	return slot.get_slice("_", 2).to_int() if _game_slot(slot) else -1

# Если первая запись прервалась после закрытия файла, но до переименования,
# показываем только целый игровой слот. Чтение списка, карты и журнала ничего не меняет.
static func _orphan(slot: String, data: Dictionary = {}) -> Dictionary:
	if not _game_slot(slot):
		return {}
	var path := SAVE_DIR + "/" + slot + ".json"
	var d := DirAccess.open("user://")
	if not d or d.is_link(SAVE_DIR) or _occupied(d, path) or _occupied(d, path + ".bak") \
			or d.is_link(path + ".tmp") or not d.file_exists(path + ".tmp"):
		return {}
	if data.is_empty():
		data = _read_save(path + ".tmp")
	# Временные файлы появились в версии 12. До неё загружаем только записи .json и .bak.
	if data.get("version", 0) < 12 or data.version > VERSION or not data.has("sorties"):
		return {}
	return data if slot == "campaign_%d_%d" % [int(data.seed), int(data.created)] else {}

static func list_saves(include_manual := true) -> Array:
	var out: Array = []
	var d := DirAccess.open(SAVE_DIR)
	if d == null:
		return out
	for fname in d.get_files():
		var slot: String
		if fname.ends_with(".json"):
			slot = fname.get_basename()
		elif fname.ends_with(".json.bak") and not d.file_exists(fname.trim_suffix(".bak")):
			slot = fname.trim_suffix(".json.bak")
		elif fname.ends_with(".json.tmp"):
			slot = fname.trim_suffix(".json.tmp")
			if _orphan(slot).is_empty():
				continue
		else:
			continue
		# Переименованную вручную кампанию можно открыть, но не удалять автоматически.
		if not _game_slot(slot):
			if not include_manual:
				continue
			var path := SAVE_DIR + "/" + slot + ".json"
			var data := _read_save(path)
			if data.is_empty():
				data = _read_save(path + ".bak")
			if not data.has_all(["seed", "created", "regiments"]):
				continue
		out.append(slot)
	out.sort()
	return out

static func _occupied(d: DirAccess, path: String) -> bool:
	return d.is_link(path) or d.file_exists(path) or d.dir_exists(path)

# В Windows открытый файл может разрешать запись, но запрещать переименование.
# Не удаляем ничего, пока не удалось перенести весь слот, включая журнал.
static func _delete_slot(d: DirAccess, paths: Array) -> bool:
	const PENDING := ".deleting"
	for path: String in paths:
		if d.is_link(path) or not d.file_exists(path) or _occupied(d, path + PENDING) \
				or FileAccess.open(path, FileAccess.READ_WRITE) == null:
			return false
	var moved := []
	for path: String in paths:
		if d.rename(path, path + PENDING) != OK:
			break
		moved.append(path)
	if moved.size() == paths.size():
		while not moved.is_empty() and d.remove(moved.back() + PENDING) == OK:
			moved.pop_back()
		if moved.is_empty():
			return true
	# При отказе возвращаем файлы, не затирая появившиеся за это время.
	for path: String in moved:
		if not _occupied(d, path):
			d.rename(path + PENDING, path)
	return false

# Удаляем только игровые имена. Ручные копии и посторонние файлы не трогаем.
static func delete_all_saves(failed: Array = [], removed: Array = []) -> int:
	var root := DirAccess.open("user://")
	var slots := {}
	for folder: String in [SAVE_DIR, LOG_DIR]:
		if root == null or root.is_link(folder) or root.file_exists(folder):
			failed.append(folder)
			return 0
		if not root.dir_exists(folder):
			continue
		var d := DirAccess.open(folder)
		if d == null:
			failed.append(folder)
			return 0
		d.include_hidden = true
		var suffixes := [".json", ".json.bak", ".json.tmp"] if folder == SAVE_DIR else [".log"]
		for name in d.get_files() + d.get_directories():
			var slot := name.get_slice(".", 0)
			if _game_slot(slot) and name.trim_prefix(slot) in suffixes:
				slots.get_or_add(slot, []).append(folder + "/" + name)
	var count := 0
	for slot: String in slots:
		var primary := SAVE_DIR + "/" + slot + ".json"
		var listed: bool = primary in slots[slot] or primary + ".bak" in slots[slot] \
			or (primary + ".tmp" in slots[slot] and not _orphan(slot).is_empty())
		if not _delete_slot(root, slots[slot]):
			failed.append(slot)
		elif listed:
			removed.append(slot)
			count += 1
	return count
