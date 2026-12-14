extends SceneTree

const Overview = preload("res://balkans/overview.gd")
const Places = preload("res://balkans/places.gd")

func _initialize() -> void:
	call_deferred("_run")

func _check(chart: Overview, selected: int) -> void:
	var frame := chart.map_rect()
	chart._ensure_layout(frame)
	var seen := {}
	var areas: Array[Rect2] = []
	for item in chart._layout.items:
		if item.index >= 0:
			assert(not seen.has(item.index))
			seen[item.index] = true
			assert(item.text == Places.label(item.index))
			assert(item.selected == (item.index == selected))
		for box: Rect2 in item.areas:
			assert(frame.encloses(box) and not box.intersects(chart._layout.arrow))
			for old in areas:
				assert(not box.intersects(old))
		# Части одной наклонной подписи могут пересекаться между собой.
		areas.append_array(item.areas)
	assert(seen.has(selected) and seen.size() > Places.PRIMARY)
	for i in Places.PRIMARY:
		assert(seen.has(i))

func _run() -> void:
	var chart := Overview.new()
	# Для замеров нужен шрифт, но загружать изображение карты не требуется.
	chart.hide()
	root.add_child(chart)
	chart.size = Vector2(618, 624)
	var locale := TranslationServer.get_locale()
	for language in ["ru", "en"]:
		TranslationServer.set_locale(language)
		for i in Places.COUNT:
			var p := Places.point(i)
			if i == Places.PRIMARY:
				# Выбор из поиска рядом с текущим видом должен обновлять подпись.
				chart.set_view(p + Vector2(0.02, 0), 75.0)
				chart._ensure_layout(chart.map_rect())
			chart.set_view(p, 75.0)
			assert(chart.location_at(chart.point_for(p)).distance_to(p) < 0.00001)
			_check(chart, i)
		# При движении булавки не перекладываем остальные подписи и не меняем вид.
		var first := chart._layout.items[0]
		chart.cursor.show()
		for i in Places.PRIMARY:
			chart.cursor.point = Places.point(i)
			chart._place_cursor()
			chart._ensure_layout(chart.map_rect())
			assert(is_same(chart._layout.items[0], first))
			var obstacles := chart.cursor.obstacles()
			for item in chart._layout.items:
				if item.index == i:
					assert(item.hidden)
				if not item.hidden:
					for area: Rect2 in item.areas:
						for box in obstacles:
							assert(not area.intersects(box))
		chart.cursor.reset(chart._location)
		chart._pin_changed()
		for item in chart._layout.items:
			assert(not item.hidden)
	TranslationServer.set_locale(locale)
	chart.free()
	print("ATLAS_LABELS_OK")
	quit()
