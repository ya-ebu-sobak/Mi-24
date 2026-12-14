extends RefCounted
# Реестр играемых машин (подготовка к Су-25СМ3 и Су-30): id, название, число мест,
# пути к моделям в assets и режимы. Симуляция и view читают отсюда — добавление
# новой машины не должно трогать код меню/сети.
#
# Статус:
#   mi24  — полностью реализована (cockpit.gd, Ми-35М из assets/mi-35m);
#   su25  — доступен осмотр модели с кабиной. Летать на ней пока нельзя.
#   su30  — доступен осмотр снаружи и из обеих кабин исходной модели. Летать на нём пока нельзя.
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
		"models": ["res://assets/su-25/source/Su-25SM3.zip"],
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

# Загружаем файлы проекта по требованию. В Windows можно использовать
# неизменённую папку assets рядом с игрой. В самом EXE остаются эскизы.
static func showroom(id: int) -> String:
	var folder := "" if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	return _showroom_path(info(id), folder)

static func _showroom_path(entry: Dictionary, folder: String) -> String:
	if not entry.has("showroom"):
		return ""
	var path: String = entry.models[0]
	# В копии проекта рядом с EXE могут лежать gallery.tscn и .import
	# без кэша редактора. В сборке читаем только сам ZIP или GLB.
	if not folder.is_empty():
		var file := folder.path_join(path.trim_prefix("res://"))
		return file if FileAccess.file_exists(file) else entry.showroom
	if entry.has("asset_showroom") and ResourceLoader.exists(entry.asset_showroom) and ResourceLoader.exists(path):
		return entry.asset_showroom
	if path.ends_with(".zip") and FileAccess.file_exists(path):
		return path
	return entry.showroom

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
