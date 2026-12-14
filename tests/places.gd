extends SceneTree

const Places = preload("res://balkans/places.gd")
const Journey = preload("res://balkans/journey.gd")
const Relief = preload("res://balkans/relief.gd")

func _initialize() -> void:
	assert(Places.COUNT == 243 and Places.PRIMARY == 11)
	assert(Places.point(0) == Vector2(16.37, 48.21) and Places.point(6) == Vector2(16.44, 43.51))
	var positions := {}
	for i in Places.COUNT:
		var p := Places.point(i)
		assert(p.is_finite() and not positions.has(p))
		positions[p] = true
		assert(p.y == Journey.latitude(p.y, Relief.BOUNDS))
		assert(p.x == Journey.longitude(p.x, p.y, Relief.BOUNDS))
		assert(Places.nearest(p, 0.0) == i)
		if i > Places.PRIMARY:
			assert(Places.rank(i) >= Places.rank(i - 1))
		for lang in ["ru", "en"]:
			var text := Places.label(i, lang)
			assert(not text.is_empty() and i in Places.search(text.to_upper(), lang))
	var sorted_ru := Places.search("", "ru")
	var sorted_en := Places.search("", "en")
	assert(sorted_en != sorted_ru)
	for order in [sorted_ru, sorted_en]:
		assert(order.size() == Places.COUNT)
		order.sort()
		for i in Places.COUNT:
			assert(order[i] == i)
	for pair in [["вЕНа", "Vienna"], [" WIEN ", "Vienna"], ["bEOGRad", "Belgrade"],
			["КИШИНЕВ", "Chișinău"], ["CHISINAU", "Chișinău"], ["Chişinău", "Chișinău"],
			["IZMIR", "İzmir"], ["București", "Bucharest"], ["CLUJ NAPOCA", "Cluj-Napoca"],
			["SiBENiK", "Šibenik"], ["shkodër", "Shkodër"], ["Pecs", "Pécs"],
			["L'Aquila", "L’Aquila"], ["TARGU MURES", "Târgu Mureș"], ["IZMI\u0307R", "İzmir"],
			["cacak", "Čačak"], ["  Roma  ", "Rome"], ["КиШиНёВ", "Chișinău"]]:
		for lang in ["en", "ru"]:
			var hits := Places.search(pair[0], lang)
			assert(not hits.is_empty() and Places.label(hits[0], "en") == pair[1], pair[0])
	var duplicate := Places.search("Печ", "ru")
	assert(duplicate.size() >= 2 and Places.label(duplicate[0], "ru") == "Печ")
	assert(Places.label(duplicate[1], "ru") == "Печ" and duplicate[0] != duplicate[1])
	assert(Places.search("нет такого названия").is_empty())
	assert(Places.search("sakarya") == Places.search("Adapazari"))
	assert(Places.search("Печ").size() == 2)
	assert(Places.label(0, "EN") == "Vienna" and Places.label(0, "ru_RU") == "Вена")
	assert(Places.search("Ath", "ru")[0] == 10)
	assert(Places.nearest(Places.point(6)) == 6)
	assert(Places.nearest(Places.point(0) + Vector2(0, 0.01), 1.0) == -1)
	assert(Places.nearest(Places.point(0) + Vector2(0, 0.01), 1.2) == 0)
	assert(Places.nearest(Vector2.INF) == -1 and Places.nearest(Places.point(0), -1.0) == -1)
	var locale := TranslationServer.get_locale()
	for lang in ["en", "ru"]:
		TranslationServer.set_locale(lang)
		assert(Places.label(0) == ("Vienna" if lang == "en" else "Вена"))
		assert(Places.search("") == Places.search("", lang))
	TranslationServer.set_locale(locale)
	print("PLACES_OK")
	quit()
