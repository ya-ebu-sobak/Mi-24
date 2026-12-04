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
#   seed     — общий seed мира (WORLD_SEED)
#   created  — unix-время создания (часть имени файла)
#   sorties  — число записанных вылетов
#   ledger   — журнал истощения: последние LEDGER_MAX записей вылетов
#              [{n, losses: {opfor, ally}, spent: {opfor, ally}}]
#   regiments: [{uid, side, type, center: [x, y], ammo: 0..1, losses: int,
#                units: [{uid, kind, alive}]}]
#
# Боезапас (шаг 2): у каждого полка пул б/к ammo (1.0 — полный боекомплект). Хост считает
# выстрелы полка за вылет (opfor.take_shots(), только местная стрельба ИИ) и record_outcome
# списывает из пула; пустой пул — полк молчит (opfor.ammo_factor). Восполнение — базовый
# RESUPPLY за вылет, логистика депо/конвоев (шаг 3) заменит его.

const Targets = preload("res://targets.gd")

const SAVE_DIR := "user://campaigns"
const VERSION := 2
const POOL_BULLET := 1500.0     # полный б/к полка: столько пуль списывают 1.0 пула
const POOL_ROCKET := 90.0       # ... столько снарядов/РПГ/снарядов арты
const RESUPPLY := 0.15          # базовое восполнение б/к за записанный вылет (до шага 3)
const LEDGER_MAX := 20

var state := {}

func new_campaign(seed: int) -> void:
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
			"ammo": 1.0, "losses": 0, "units": units})
	state = {"version": VERSION, "seed": seed, "created": Time.get_unix_time_from_system(),
		"sorties": 0, "ledger": [], "regiments": regs}

# Миграция старых сейвов: v1 (без б/к и журнала) — v2
func _migrate() -> void:
	if int(state.get("version", 0)) >= VERSION:
		return
	for reg in state.get("regiments", []):
		if not reg.has("ammo"):
			reg["ammo"] = 1.0
		if not reg.has("losses"):
			reg["losses"] = 0
	if not state.has("ledger"):
		state["ledger"] = []
	state["version"] = VERSION

# Фактор б/к для opfor.ammo_factor: {uid юнита: 0..1} — темп огня полка от остатка пула
func ammo_factors() -> Dictionary:
	var out := {}
	for reg in state.get("regiments", []):
		var a: float = clampf(float(reg.get("ammo", 1.0)), 0.0, 1.0)
		for u in reg["units"]:
			if bool(u["alive"]):
				out[int(u["uid"])] = a
	return out

# Спеки для targets.spawn(): только живые юниты; полк без живых не спавнится вовсе
func build_specs() -> Array:
	var specs: Array = []
	for reg in state.get("regiments", []):
		var units: Array = []
		for u in reg["units"]:
			if bool(u["alive"]):
				units.append({"uid": int(u["uid"]), "kind": str(u["kind"])})
		if units.is_empty():
			continue
		specs.append({"side": int(reg["side"]), "type": str(reg["type"]), "center": reg["center"], "units": units})
	return specs

# Записать итог вылета: сверить uid'ы выживших на поле с состоянием, списать б/к по счётчику
# выстрелов opfor (shots: {uid: {b, r}}). Возвращает суммарные потери обеих сторон.
func record_outcome(tg, shots: Dictionary = {}) -> int:
	var alive := {}
	for t in tg.targets:
		alive[int(t.uid)] = bool(t.alive)
	var losses := {"opfor": 0, "ally": 0}
	var spent := {"opfor": 0.0, "ally": 0.0}
	for reg in state.get("regiments", []):
		var side: String = "opfor" if int(reg["side"]) == Targets.Side.OPFOR else "ally"
		for u in reg["units"]:
			var uid := int(u["uid"])
			var now: bool = alive.get(uid, false)
			if bool(u["alive"]) and not now:
				reg["losses"] = int(reg.get("losses", 0)) + 1
				losses[side] += 1
			u["alive"] = now
		var f: float = 0.0
		for u2 in reg["units"]:
			var s: Dictionary = shots.get(int(u2["uid"]), {})
			f += float(s.get("b", 0)) / POOL_BULLET + float(s.get("r", 0)) / POOL_ROCKET
		spent[side] += f
		reg["ammo"] = clampf(float(reg.get("ammo", 1.0)) - f + RESUPPLY, 0.0, 1.0)
	state["sorties"] = int(state.get("sorties", 0)) + 1
	var ledger: Array = state.get("ledger", [])
	ledger.append({"n": int(state["sorties"]), "losses": losses, "spent": spent})
	while ledger.size() > LEDGER_MAX:
		ledger.pop_front()
	state["ledger"] = ledger
	return int(losses["opfor"]) + int(losses["ally"])

func title() -> String:
	return "вылетов: %d · живых юнитов: %d" % [int(state.get("sorties", 0)), _alive_count()]

# Сводка для меню: потери по сторонам и худший остаток б/к среди живых полков
func summary() -> String:
	var lo := 0
	var la := 0
	var min_a := 1.0
	for reg in state.get("regiments", []):
		var alive_any := false
		for u in reg["units"]:
			if bool(u["alive"]):
				alive_any = true
				break
		if alive_any:
			min_a = minf(min_a, float(reg.get("ammo", 1.0)))
		lo += int(reg.get("losses", 0)) if int(reg["side"]) == Targets.Side.OPFOR else 0
		la += int(reg.get("losses", 0)) if int(reg["side"]) == Targets.Side.ALLY else 0
	return "потерь враг/свои: %d/%d · худший б/к: %d%%" % [lo, la, roundi(min_a * 100.0)]

func _alive_count() -> int:
	var n := 0
	for reg in state.get("regiments", []):
		for u in reg["units"]:
			if bool(u["alive"]):
				n += 1
	return n

func save_name() -> String:
	return "campaign_%d_%d" % [int(state.get("seed", 0)), int(state.get("created", 0))]

func save() -> bool:
	var d := DirAccess.open("user://")
	if d == null:
		return false
	d.make_dir_recursive("campaigns")
	var f := FileAccess.open(SAVE_DIR + "/" + save_name() + ".json", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(state))
	f.close()
	return true

func load_save(sname: String) -> bool:
	var f := FileAccess.open(SAVE_DIR + "/" + sname + ".json", FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	state = parsed
	if int(state.get("version", 0)) > VERSION:
		return false
	_migrate()
	return true

static func list_saves() -> Array:
	var out: Array = []
	var d := DirAccess.open(SAVE_DIR)
	if d == null:
		return out
	for fname in d.get_files():
		if fname.ends_with(".json"):
			out.append(fname.get_basename())
	out.sort()
	return out
