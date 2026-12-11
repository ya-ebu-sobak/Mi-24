successfully downloaded text file (SHA: 059f50f4c2f78352b2b5c61a5ac86dc1d7bb74bf)extends RefCounted
# Реестр играемых машин (подготовка к Су-25СМ3 и Су-30): id, название, число мест,
# пути к моделям в assets и режимы. Симуляция и view читают отсюда — добавление
# новой машины не должно трогать код меню/сети.
#
# Статус:
#   mi24  — полностью реализована (cockpit.gd, Ми-35М из assets/mi-35m);
#   su25  — одноместный штурмовик; модели на ветке main (assets/su-25),
#           полётная модель и кабина — следующий шаг;
#   su30  — двухместный с кооп-экипажем (пилот + оператор); модели на main
#           (assets/su-30), полётная модель и кабина — следующий шаг.
#
# Выбор машины хранится статически (меню — единственный писатель, sim/view — читатели).

enum Id { MI24, SU25, SU30 }

const REGISTRY := {
	Id.MI24: {
		"title": "Ми-24 (Ми-35М)",
		"seats": 2,                       # пилот + стрелок (кооп на одном борту)
		"models": ["res://assets/mi-35m/source/Mi-35M.obj"],
		"ready": true,
		"hint": "",
	},
	Id.SU25: {
		"title": "Су-25СМ3 (одноместный)",
		"seats": 1,                       # только пилот, кооп-место стрелка нет
		"models": ["res://assets/su-25/source/Su-25SM3.obj"],
		"ready": false,                   # ждёт распаковки модели и полётной модели
		"hint": "Модель лежит в assets/su-25/source архивом — распаковать рядом и доработать полётную модель.",
	},
	Id.SU30: {
		"title": "Су-30 (двухместный, кооп)",
		"seats": 2,                       # пилот + оператор (кооп)
		"models": ["res://assets/su-30/source/what.glb"],
		"ready": false,
		"hint": "Модель assets/su-30/source/what.glb на ветке main — подтянется при слиянии; нужна полётная модель.",
	},
}

static var current: int = Id.MI24

static func info(id: int = -1) -> Dictionary:
	return REGISTRY[current if id < 0 else id]

static func title(id: int = -1) -> String:
	return str(info(id).get("title", "?"))

static func seats(id: int = -1) -> int:
	return int(info(id).get("seats", 2))

static func is_ready(id: int = -1) -> bool:
	return bool(info(id).get("ready", false))

static func select(id: int) -> void:
	if REGISTRY.has(id):
		current = id

# Список для меню: только названия (порядок = enum)
static func titles() -> Array:
	var out: Array = []
	for id in REGISTRY:
		out.append(str(REGISTRY[id]["title"]))
	return out
