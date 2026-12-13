extends Button
# Обычные кнопки одной группы. Выбор виден и по галочке, и по рамке.
const Factions = preload("res://factions.gd")
const Badges = preload("res://faction_badges.gd")
var id: String

func _init(faction: String, group: ButtonGroup) -> void:
	id = faction
	name = faction
	text = Factions.name_key(id)
	toggle_mode = true
	button_group = group
	button_pressed = id == Factions.COAST
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(280, 88)
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_theme_font_size_override("font_size", 19)
	_style("normal", "1c242a", "3c4850")
	_style("hover", "27333c", "738690")
	_style("pressed", "1b334d", "75adf0")
	_style("hover_pressed", "213e5b", "9dc9ff")

func _style(key: String, fill: Color, line: Color) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = line
	style.set_border_width_all(2 if key.ends_with("pressed") else 1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 86
	style.content_margin_top = 0
	style.content_margin_bottom = 20
	add_theme_stylebox_override(key, style)

func _draw() -> void:
	var ink := Color("acd2ff") if button_pressed else Color("bacad1")
	Badges.draw_emblem(self, id, Vector2(43, size.y / 2), 28, ink)
	var profile := tr("Долины и перевалы") if id == Factions.HIGHLANDS else tr("Порты и острова")
	draw_string(get_theme_font("font"), Vector2(86, size.y / 2 + 19), profile, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
	var mark := Vector2(size.x - 25, size.y / 2)
	draw_circle(mark, 10, ink, button_pressed, -1.0 if button_pressed else 1.5, true)
	if button_pressed:
		draw_polyline(PackedVector2Array([mark + Vector2(-5, 0), mark + Vector2(-1, 4),
			mark + Vector2(5, -4)]), Color("172d44"), 2.5, true)
