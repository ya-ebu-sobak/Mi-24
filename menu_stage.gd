extends Control

# Кадр из мира игры. Меню не создаёт второй мир, не двигает камеру
# и не требует отрисовки в простое. При переходе в полёт освобождаем кадр.
const WHITE := Color("f4f6f7")
const FAINT := Color("bed0db")
const GOLD := Color("ffc375")
const SKY := Color("83c9ec")
const INK := Color("10202c")
const PLATE := "res://assets/scenery/valley.webp"
const WIDTH := 468
# Рисуем знак один раз вместе с заголовком, в масштабе интерфейса.
class RotorMark extends Control:
	func _draw() -> void:
		var center := size * 0.5
		draw_arc(center, 22.0, 0.0, TAU, 80, Color("ffc375"), 1.7, true)
		for i in 5:
			var axis := Vector2.from_angle(TAU * i / 5 - 1.76)
			var side := Vector2(-axis.y, axis.x)
			var tip := center + axis * 18
			var base := center + axis * 4
			draw_colored_polygon(PackedVector2Array([base + side * 0.7, tip + side * 2.0,
				tip - side * 1.9, base - side * 1.35]), Color("ffc375"))
		draw_circle(center, 2.45, Color("ffc375"), true, -1.0, true)

var _photo := TextureRect.new()
var _film := ColorRect.new()
var _home := PanelContainer.new()
var _other := CenterContainer.new()

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_photo.mouse_filter = MOUSE_FILTER_IGNORE
	_photo.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_photo)
	_film.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_film.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_film)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	add_child(margin)
	_home.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_home.size_flags_vertical = SIZE_SHRINK_CENTER
	margin.add_child(_home)
	_other.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_other)
	visibility_changed.connect(_backdrop)
	_backdrop()

func _backdrop() -> void:
	_photo.texture = load(PLATE) if is_visible_in_tree() else null

func build(home: VBoxContainer, pages: VBoxContainer, palette: Theme) -> void:
	style(palette)
	_home.add_theme_stylebox_override("panel", frame(24, 20))
	_home.add_child(home)
	home.theme = palette
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel", frame(20, 9))
	_other.add_child(sheet)
	sheet.add_child(pages)
	pages.theme = palette

func select(home: bool) -> void:
	_home.visible = home
	_other.visible = not home
	_film.color = Color("081c2a18") if home else Color("08131fc2")

static func frame(x: int, y: int) -> StyleBoxFlat:
	var panel := _box(Color("0d1c28f2"), Color("7395aa94"), 2)
	panel.content_margin_left = x
	panel.content_margin_right = x
	panel.content_margin_top = y
	panel.content_margin_bottom = y
	panel.shadow_color = Color("03131f75")
	panel.shadow_size = 12
	panel.shadow_offset = Vector2(0, 4)
	return panel

static func _box(fill: Color, border: Color, weight := 1) -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.bg_color = fill
	panel.set_border_width_all(weight)
	panel.border_color = border
	panel.set_corner_radius_all(4)
	return panel

static func style(palette: Theme) -> void:
	var focus := _box(Color.TRANSPARENT, SKY, 2)
	focus.draw_center = false
	for type: String in ["Button", "OptionButton", "CheckBox", "CheckButton", "LineEdit"]:
		palette.set_stylebox("focus", type, focus)
		palette.set_color("font_color", type, WHITE)
		palette.set_color("font_disabled_color", type, Color("96acb9"))
		palette.set_color("font_focus_color", type, WHITE)
		palette.set_color("font_hover_color", type, Color.WHITE)
		var check := type == "CheckBox" or type == "CheckButton"
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var normal := state == "normal"
			var bg := Color("273d4e") if normal else Color("38586f")
			var frame := _box(bg, Color("526b7b") if normal else SKY)
			if check and (normal or state == "pressed"):
				frame.bg_color = Color("1e3140") if normal else Color("263e50")
				frame.border_color = Color("324958") if normal else Color("4e687b")
			frame.content_margin_left = 8
			frame.content_margin_right = 8
			frame.content_margin_top = 3
			frame.content_margin_bottom = 3
			palette.set_stylebox(state, type, frame)
	palette.set_color("font_color", "Label", WHITE)

static func row(groups: VBoxContainer) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 9)
	groups.add_child(box)
	return box

static func mode(parent: Control, button: Button, primary := false) -> void:
	button.custom_minimum_size = Vector2(0, 44)
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 17)
	if primary:
		for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(key, INK)
		button.add_theme_stylebox_override("normal", _box(GOLD, Color("ffd497")))
		button.add_theme_stylebox_override("hover", _box(Color("ffdaa3"), WHITE))
		button.add_theme_stylebox_override("pressed", _box(Color("e6a65b"), GOLD))
		button.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, WHITE, 2))
	parent.add_child(button)

static func heading(holder: HBoxContainer, label: Label) -> void:
	label.add_theme_color_override("font_color", WHITE)
	var type := FontVariation.new()
	type.base_font = ThemeDB.fallback_font
	type.variation_embolden = 0.52
	type.spacing_glyph = 2
	label.add_theme_font_override("font", type)
	var rotor := RotorMark.new()
	rotor.custom_minimum_size.x = 52
	rotor.mouse_filter = MOUSE_FILTER_IGNORE
	holder.add_child(rotor)
	holder.add_child(label)
	holder.add_spacer(false)

static func rule(holder: Control) -> void:
	var divide := ColorRect.new()
	divide.color = Color("486074")
	divide.custom_minimum_size.y = 1
	divide.mouse_filter = MOUSE_FILTER_IGNORE
	holder.add_child(divide)
