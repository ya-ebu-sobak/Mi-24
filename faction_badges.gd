extends Control
# Общие обозначения на карте и в заголовке журнала.
const Factions = preload("res://factions.gd")
const ALLY := Color(0.35, 0.58, 0.95)
const OPPONENT := Color(0.92, 0.32, 0.26)
const WIDTH := 146.0
const HEIGHT := 40.0
var player := ""

func with_title(title: Label) -> HBoxContainer:
	var row := HBoxContainer.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	custom_minimum_size = Vector2(2 * WIDTH + 10, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	row.add_child(self)
	return row

func set_campaign(state: Dictionary) -> void:
	# Старые хосты не передают код стороны. В этом случае остаются обычные подписи.
	var id := Factions.normalize(state.player_faction) if state.has("player_faction") else ""
	if id != player:
		player = id
		visible = player != ""
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		queue_redraw()

func _draw() -> void:
	_badge(Vector2.ZERO, player, tr("СОЮЗНИКИ"), ALLY)
	_badge(Vector2(size.x - WIDTH, 0), Factions.other(player), tr("ПРОТИВНИК"), OPPONENT)

func _badge(pos: Vector2, id: String, role: String, color: Color) -> void:
	var ink := color.lerp(Color.WHITE, 0.44)
	draw_rect(Rect2(pos, Vector2(WIDTH, HEIGHT)), Color("10171e").lerp(color, 0.1))
	draw_rect(Rect2(pos, Vector2(3, HEIGHT)), color)
	draw_emblem(self, id, pos + Vector2(23, 20), 14, ink)
	var font := ThemeDB.fallback_font
	draw_string(font, pos + Vector2(45, 15), role, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ink)
	draw_string(font, pos + Vector2(45, 32), tr(Factions.name_key(id)), HORIZONTAL_ALIGNMENT_LEFT, -1, 15)

# Контуры различаются даже без цвета. Радиус исходного рисунка — 16.
static func draw_emblem(canvas: Control, id: String, center: Vector2, radius: float, ink: Color) -> void:
	var factor := radius / 16.0
	var drawing := Transform2D(0, Vector2.ONE * factor, 0, center)
	if id == Factions.HIGHLANDS:
		var rim := PackedVector2Array([Vector2(0, -16), Vector2(14, -8), Vector2(14, 8),
			Vector2(0, 16), Vector2(-14, 8), Vector2(-14, -8), Vector2(0, -16)])
		canvas.draw_polyline(drawing * rim, ink, 1.8 * factor, true)
		var peaks := PackedVector2Array([Vector2(-11, 6), Vector2(-3, -7), Vector2(2, 1),
			Vector2(6, -4), Vector2(11, 6)])
		canvas.draw_polyline(drawing * peaks, ink, 2.6 * factor, true)
		canvas.draw_line(drawing * Vector2(-5, 7), drawing * Vector2(5, 7), ink, 1.8 * factor, true)
	else:
		canvas.draw_arc(center, 15 * factor, 0, TAU, 64, ink, 1.8 * factor, true)
		canvas.draw_circle(drawing * Vector2(0, -5), 4.3 * factor, ink, true, -1, true)
		for y in [3, 8]:
			var wave := PackedVector2Array()
			for x in range(-9, 10):
				wave.append(Vector2(x, y + sin(x * PI / 9.0) * 1.4))
			canvas.draw_polyline(drawing * wave, ink, 2.0 * factor, true)
