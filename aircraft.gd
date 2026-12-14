extends RefCounted
# Реестр играемых машин (подготовка к Су-25СМ3 и Су-30): id, название, число мест,
# пути к моделям в assets и режимы. Симуляция и view читают отсюда — добавление
# новой машины не должно трогать код меню/сети.
#
# Статус:
#   mi24  — полностью реализована (cockpit.gd, Ми-35М из assets/mi-35m);
#   su25  — доступен осмотр модели с кабиной. Летать на ней пока нельзя.
#   su30  — доступен осмотр снаружи. Летать на нём пока нельзя.
#
# Выбор машины хранится статически (меню — единственный писатель, sim/view — читатели).

enum Id { MI24, SU25, SU30 }

const REGISTRY := {
	Id.MI24: {
		"title": "Ми-24 (Ми-35М)",
		"seats": 2,                       # пилот + стрелок (кооп на одном борту)
		"models": ["res://assets/mi-35m/source/Mi-35M.obj"],
		"ready": true,
	},
	Id.SU25: {
		"preview_title": "Су-25СМ3 · Осмотр",
		"showroom": "res://showroom/viewer.tscn",
		"title": "Су-25СМ3 (одноместный)",
		"seats": 1,                       # только пилот, кооп-место стрелка нет
		"models": ["res://assets/su-25/source/Su-25SM3.obj"],
		"ready": false,
	},
	Id.SU30: {
		"preview_title": "Су-30 · Осмотр",
		"showroom": "res://showroom/display.tscn",
		"asset_showroom": "res://assets/su-30/gallery.tscn",
		"title": "Су-30 (двухместный, кооп)",
		"seats": 2,                       # пилот + оператор (кооп)
		"models": ["res://assets/su-30/source/what.glb"],
		"ready": false,
	},
}

static var current: int = Id.MI24

static func info(id: int = -1) -> Dictionary:
	return REGISTRY[current if id < 0 else id]

# Полная модель из проекта и выставочная модель для сборки подгружаются
# по отдельности. В экспорт не входят ни исходный GLB, ни его сцена.
static func showroom(id: int) -> String:
	var entry := info(id)
	var gallery: String = entry.get("asset_showroom", "")
	if not gallery.is_empty() and ResourceLoader.exists(gallery) and ResourceLoader.exists(entry.models[0]):
		return gallery
	return entry.get("showroom", "")

static func title(id: int = -1) -> String:
	return str(info(id).get("title", "?"))

static func seats(id: int = -1) -> int:
	return int(info(id).get("seats", 2))

static func is_ready(id: int = -1) -> bool:
	return bool(info(id).get("ready", false))

static func select(id: int) -> void:
	if REGISTRY.has(id) and is_ready(id):
		current = id

# Список для меню: только названия (порядок = enum)
static func titles() -> Array:
	var out: Array = []
	for id in REGISTRY:
		out.append(str(REGISTRY[id]["title"]))
	return out
