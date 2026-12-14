extends RefCounted

const Campaign = preload("res://campaign.gd")

# Сначала новые кампании, затем ручные копии по имени. Внутренний порядок
# списка файлов и имена для загрузки, журнала и возврата фокуса прежние.
static func ordered(slots: Array) -> Array:
	var times := {}
	for slot: String in slots:
		times[slot] = Campaign.created_at(slot)
	slots.sort_custom(func(a, b): return times[a] > times[b] if times[a] != times[b] else a < b)
	return slots

static func _stamp(created: int) -> String:
	return Time.get_datetime_string_from_unix_time(created, true) + " UTC"

static func _name(slot: String) -> String:
	return str(TranslationServer.translate("Кампания ")) + slot.get_slice("_", 1)

static func full(slot: String) -> String:
	var created := Campaign.created_at(slot)
	return _name(slot) + " · " + _stamp(created) if created >= 0 else slot

static func prepare(button: Button, slot: String) -> void:
	button.tooltip_text = slot
	var created := Campaign.created_at(slot)
	if created < 0:
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		return
	button.text = ""
	button.accessibility_name = full(slot)
	# Время видно даже с длинным номером кампании. Одна кнопка занимает
	# одну остановку при навигации, нажатие по дате тоже открывает сейв.
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -12
	row.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = _name(slot)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_font_size_override("font_size", 15)
	row.add_child(title)
	var stamp := Label.new()
	stamp.text = _stamp(created)
	stamp.add_theme_font_size_override("font_size", 14)
	stamp.add_theme_color_override("font_color", Color("a9ccc5"))
	row.add_child(stamp)
