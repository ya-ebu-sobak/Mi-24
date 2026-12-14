extends SceneTree

# Запускать только с отдельным профилем. Пример для Linux:
# tmp=$(mktemp -d) && XDG_DATA_HOME="$tmp" MI24_TEST_DIR="$tmp" godot --headless --quit-after 10 -s tests/save_integrity.gd
const Campaign = preload("res://campaign.gd")

# Тестовая запись в журнал позволяет проверить откат, не запуская мир.
class Session extends "res://campaign.gd":
	func record_outcome(_targets, _totals: Dictionary = {}) -> int:
		state.sorties += 1
		log_event("Итог вылета")
		return 1

func _initialize() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or not Campaign.list_saves().is_empty():
		quit(2)
		return
	var c := Campaign.new()
	c.new_campaign(123)
	var slot := c.save_name()
	var path := Campaign.SAVE_DIR + "/" + slot + ".json"
	assert(c.save())
	var stamp := int(c.state.created)
	assert(Campaign._free_timestamp(123, stamp) == stamp + 1)
	assert(Campaign._free_timestamp(124, stamp) == stamp)
	var first := FileAccess.get_file_as_string(path)
	c.state.sorties = 2
	assert(c.save())
	var second := FileAccess.get_file_as_string(path)
	# Переименованная старая копия не может откатить более новый файл и журнал.
	var manual := Campaign.SAVE_DIR + "/copy.json"
	var original_log := Campaign.LOG_DIR + "/" + slot + ".log"
	assert(DirAccess.make_dir_recursive_absolute(Campaign.LOG_DIR) == OK)
	_write(original_log, "original")
	_write(manual, first)
	var imported := Campaign.new()
	assert(imported.load_save("copy") and imported.has_unsaved_changes())
	assert(imported.load_save("copy", true) and imported.has_unsaved_changes())
	var other := imported.save_name()
	assert(other != slot and not Campaign.list_saves().has(other))
	imported.log_event("Копия")
	assert(imported.save() and not imported.has_unsaved_changes())
	assert(imported.load_save(other) and imported.save_name() == other and not imported.has_unsaved_changes())
	assert(imported.state.sorties == 0 and FileAccess.get_file_as_string(manual) == first)
	assert(FileAccess.get_file_as_string(path) == second and FileAccess.get_file_as_string(path + ".bak") == first)
	assert(FileAccess.get_file_as_string(original_log) == "original")
	assert(FileAccess.get_file_as_string(Campaign.LOG_DIR + "/" + other + ".log").contains("Копия"))
	assert(DirAccess.remove_absolute(manual) == OK)
	assert(DirAccess.remove_absolute(Campaign.SAVE_DIR + "/" + other + ".json") == OK)
	assert(not c.has_unsaved_changes())
	# Отмена после ошибки оставляет вылет открытым и журнал на диске целым.
	var live := Session.new()
	assert(live.load_save(slot))
	live.sortie_pending = true
	var live_state := live.state
	assert(DirAccess.make_dir_absolute(path + ".tmp") == OK)
	for i in 2:
		assert(not live.save_before_leaving(null, {}))
		assert(is_same(live.state, live_state) and live.state.sorties == 2)
		assert(live.sortie_pending and live.last_losses == 0)
		assert(FileAccess.get_file_as_string(original_log) == "original")
		assert(FileAccess.get_file_as_string(path) == second)
	assert(not c.save())
	assert(FileAccess.get_file_as_string(path) == second)
	assert(DirAccess.remove_absolute(path + ".tmp") == OK)
	assert(live.save_before_leaving(null, {}) and not live.sortie_pending)
	assert(live.last_losses == 1 and live.state.sorties == 3)
	assert(live.save_before_leaving(null, {}) and live.state.sorties == 3)
	assert(FileAccess.get_file_as_string(original_log).count("Итог вылета") == 1)
	assert(live.load_save(slot) and live.log_text().count("Итог вылета") == 1)
	_write(path, second)
	_write(path + ".bak", first)
	# Корректный JSON с повреждённым составом не должен вытеснить рабочую копию.
	var damaged: Dictionary = JSON.parse_string(second)
	for units in [null, {}, [null], [{}], [{"uid": [], "kind": "truck", "alive": true}],
			[{"uid": 1, "alive": true}], [{"uid": 1, "kind": "truck", "alive": "false"}]]:
		damaged.regiments[0].units = units
		_write(path, JSON.stringify(damaged))
		assert(c.load_save(slot) and c.state.sorties == 0)
		assert(c.save())
		assert(FileAccess.get_file_as_string(path + ".bak") == first)
	_write(path, JSON.stringify(damaged))
	_write(path + ".bak", JSON.stringify(damaged))
	assert(not c.load_save(slot) and c.state.sorties == 0)
	_write(path + ".bak", first)
	_write(path, second)
	assert(c.load_save(slot))
	# Не откатываем прогресс из-за повреждённого журнала.
	var journal: Dictionary = JSON.parse_string(second)
	journal.log = [{"n": 8, "text": "A"}, null, {}, {"n": [], "text": "B"},
		{"n": 10, "text": null}, {"n": 12, "text": "C"},
		{"n": 12.5, "text": "?"}, {"n": -1, "text": "?"}]
	journal.log_n = {}
	_write(path, JSON.stringify(journal))
	assert(c.load_save(slot) and c.state.sorties == 2)
	assert(c.log_text() == "#8 [] A\n#12 [] C" and c._log_tail(1) == "#12 [] C")
	c.log_event("D")
	assert(c.state.log_n == 13 and c._log_tail(1).begins_with("#13 ["))
	assert(c.save() and c.load_save(slot) and c.state.log.size() == 3)
	journal.log = "?"
	journal.log_n = 17
	_write(path, JSON.stringify(journal))
	assert(c.load_save(slot) and c.log_text().is_empty())
	c.log_event("E")
	assert(c.state.log_n == 18)
	journal.log = []
	for n in range(1, Campaign.LOG_MAX + 4):
		journal.log.append({"n": n, "text": "OK"})
	journal.erase("log_n")
	_write(path, JSON.stringify(journal))
	assert(c.load_save(slot) and c.state.log.size() == Campaign.LOG_MAX)
	assert(c.state.log[0].n == 4 and c.state.log_n == Campaign.LOG_MAX + 3)
	journal.erase("log")
	_write(path, JSON.stringify(journal))
	assert(c.load_save(slot) and c.state.log.is_empty() and c.state.log_n == 0)
	_write(path + ".bak", first)
	_write(path, second)
	assert(c.load_save(slot))
	var future := JSON.stringify({"version": Campaign.VERSION + 1})
	_write(path, future)
	assert(not c.load_save(slot))
	assert(c.state.get("sorties") == 2)
	assert(not c.save())
	assert(FileAccess.get_file_as_string(path) == future)
	assert(FileAccess.get_file_as_string(path + ".bak") == first)
	_write(path, "{")
	assert(c.load_save(slot, true) and c.state.sorties == 0 and c.has_unsaved_changes())
	assert(c.load_save(slot) and c.state.sorties == 0)
	assert(c.save())
	assert(FileAccess.get_file_as_string(path + ".bak") == first)
	c.state.sorties = 3
	assert(c.save())
	assert(c.load_save(slot) and c.state.sorties == 3)
	assert(DirAccess.remove_absolute(path) == OK)
	_write(path + ".tmp", second.left(10))
	assert(Campaign.list_saves() == [slot])
	assert(c.load_save(slot) and c.state.sorties == 0)
	assert(Campaign.delete_all_saves() == 1)
	assert(DirAccess.open(Campaign.SAVE_DIR).get_files().is_empty())
	var legacy: Dictionary = JSON.parse_string(first)
	legacy.version = 5
	legacy.erase("war_clock")
	_write(path, JSON.stringify(legacy))
	assert(c.load_save(slot) and c.state.version == Campaign.VERSION and c.state.war_clock == 0.0)
	# Сторонние файлы и ручную копию не удаляем вместе с игровыми слотами.
	var keep := ["notes.json", "photo.json.bak", "settings.json.tmp", "campaign_notes.json", "campaign_1_02.json"]
	keep.append_array(["campaign_1_-1.json", "campaign_1_253402300800.json", "campaign_1_9223372036854775807.json"])
	assert(Campaign.created_at("campaign_1_0") == 0)
	assert(Campaign.created_at("campaign_-2_253402300799") == 253402300799)
	for name in keep:
		_write(Campaign.SAVE_DIR + "/" + name, "{}")
	_write(Campaign.SAVE_DIR + "/copy.json", first)
	assert(DirAccess.make_dir_recursive_absolute(Campaign.LOG_DIR) == OK)
	var other_log := Campaign.LOG_DIR + "/campaign_debug.log"
	_write(other_log, "test")
	var tmp := Campaign.SAVE_DIR + "/campaign_-4_123.json.tmp"
	var log_path := Campaign.LOG_DIR + "/campaign_-4_123.log"
	_write(tmp, "tmp")
	_write(log_path, "log")
	assert(Campaign.list_saves() == [slot, "copy"])
	assert(Campaign.delete_all_saves() == 1)
	assert(not FileAccess.file_exists(tmp) and not FileAccess.file_exists(log_path))
	assert(Campaign.list_saves() == ["copy"] and c.load_save("copy"))
	assert(FileAccess.get_file_as_string(other_log) == "test")
	for name in keep:
		assert(FileAccess.get_file_as_string(Campaign.SAVE_DIR + "/" + name) == "{}")
	print("SAVE_OK")
	quit()

func _write(path: String, data: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	assert(f.store_string(data))
	f.close()
