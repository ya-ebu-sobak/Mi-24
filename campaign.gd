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
#   regiments: [{uid, side, type, center: [x, y], units: [{uid, kind, alive}]}]

const Targets = preload("res://targets.gd")

const SAVE_DIR := "user://campaigns"
const VERSION := 1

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
		regs.append({"uid": regs.size(), "side": entry[0], "type": entry[1], "center": [c.x, c.y], "units": units})
	state = {"version": VERSION, "seed": seed, "created": Time.get_unix_time_from_system(), "sorties": 0, "regiments": regs}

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

# Записать итог вылета: сверить uid'ы выживших на поле с состоянием. Возвращает потери.
func record_outcome(tg) -> int:
	var alive := {}
	for t in tg.targets:
		alive[int(t.uid)] = bool(t.alive)
	var dead := 0
	for reg in state.get("regiments", []):
		for u in reg["units"]:
			var now: bool = alive.get(int(u["uid"]), false)
			if bool(u["alive"]) and not now:
				dead += 1
			u["alive"] = now
	state["sorties"] = int(state.get("sorties", 0)) + 1
	return dead

func title() -> String:
	return "вылетов: %d · живых юнитов: %d" % [int(state.get("sorties", 0)), _alive_count()]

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
	return int(state.get("version", 0)) == VERSION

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
