extends Control
# Стратегическая 2D-карта кампании (шаг 5): вся война с высоты — полки обеих сторон
# (состав, б/к, дух, усталость), депо/заводы со складами, маршруты конвоев, линия фронта.
# Модуль только читает state из campaign.gd и рисует; игровой логики не содержит и в
# кооп-синхронизацию не входит (кампания вне пер-тикового снапшота, карта — локальный UI).
# Владельцы: menu.gd (карта сохранения со стартового экрана) и hud.gd (живая карта в меню
# F1 во время вылета — данные туда пушит main.gd только для хоста кампании).

const Campaign = preload("res://campaign.gd")
const FactionBadges = preload("res://faction_badges.gd")
const Targets = preload("res://targets.gd")
const Terrain = preload("res://terrain.gd")
const Relief = preload("res://map_relief.gd")

const EXT_X := 12000.0           # половина ширины карты, м (завод стоит на ±10500)
const EXT_Y := 5600.0            # половина высоты карты, м
const COL_GRID := Color(1, 1, 1, 0.05)
const COL_FRONT := Color(1, 1, 1, 0.35)
const COL_TEXT := Color(0.75, 0.8, 0.7)
const COL_DEAD := Color(0.45, 0.45, 0.45)
const COL_OPFOR := FactionBadges.OPPONENT
const COL_ALLY := FactionBadges.ALLY
const COL_AMMO := Color(0.95, 0.8, 0.2)
const COL_MORALE := Color(0.3, 0.85, 0.35)
const COL_FATIG := Color(1.0, 0.55, 0.15)
const REG_TAG := {"line": "Т", "arty": "А", "aa": "В"}

# Буквы в легенде совпадают с обозначениями на карте на любом языке.
const LEGEND := [
	"Полк: Т — танковый, А — артиллерия, В — ПВО; крест — уничтожен, серый обод — сломлен (отступает).",
	"Д — депо, З — завод, АВ — аэродром (заливка — склад); пунктир — маршрут конвоя/звена авиации.",
	"Точка — узел дорог (цвет — владелец). Полосы под полком: б/к · дух · усталость.",
]

# Командирская карта (этап 10): в режиме редактирования клики отдают приказы —
# сигналы уходит владельцу (menu.gd → main.gd → campaign.gd), карта состояние не меняет
signal commander_order(uid: int, order: String, goal)
signal supply_prio(uid: int)
signal depot_requested(node_idx: int)

const Training = preload("res://training_flights.gd")
var state := {}
var planning := false
var _relief: Relief
var training: Training
var info := ""
var hardcore := false            # режим разведки (шаг 6): свои — только позиция, враги — если видны
var spotted: Array = []          # uid полков противника, видимых союзникам (main.gd, targets.spot_enemies)

var live: Array = []             # живые данные полков текущего вылета: центр, цель, приказ (main.gd)
var _mouse := Vector2.INF
var sides: FactionBadges

var editable := false            # командирская карта: клики — приказы (планирование, хост)
var _sel := -1                   # выбранный полк (uid)
var _mode := ""                  # выбранный приказ: attack/move/depot
var _btns: Array = []            # [{rect: Rect2, label: String, mode: String}]
var _sc := 1.0                   # масштаб и сдвиг последней отрисовки — обратное преобразование кликов
var _off := Vector2.ZERO
var _notice := ""                # подсказка/ошибка командирской карты
var _notice_t := 0.0

# Общая подложка карт. В сборке не пересчитываем 12 800 высот при первом открытии.
const Grid = preload("res://height_grid.gd")
const BACKGROUND_PATH := "res://initial_map.res"
const TERRAIN_W := 160
const TERRAIN_H := 80
static var _terrain_tex: ImageTexture = null

static func terrain_texture() -> ImageTexture:
	if _terrain_tex == null:
		var img: Image
		if ResourceLoader.exists(BACKGROUND_PATH, "Image"):
			img = ResourceLoader.load(BACKGROUND_PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
		_terrain_tex = ImageTexture.create_from_image(img if valid_background(img) else generate_background())
	return _terrain_tex

static func valid_background(img: Image) -> bool:
	if not img or img.get_size() != Vector2i(TERRAIN_W, TERRAIN_H) or img.has_mipmaps() or img.get_format() != Image.FORMAT_RGB8:
		return false
	# При запуске из исходников могла измениться высота или раскраска.
	for source in ["terrain", "map"]:
		var path := "res://%s.gd" % source
		if FileAccess.file_exists(path) and img.get_meta(source, "") != FileAccess.get_sha256(path):
			return false
	return img.get_meta("checksum", "") == Grid.digest(img.get_data())

static func generate_background() -> Image:
	var img := Image.create_empty(TERRAIN_W, TERRAIN_H, false, Image.FORMAT_RGB8)
	for py in TERRAIN_H:
		var wz := EXT_Y - (float(py) + 0.5) / float(TERRAIN_H) * 2.0 * EXT_Y   # верх — север (+Z)
		for px in TERRAIN_W:
			var wx := -EXT_X + (float(px) + 0.5) / float(TERRAIN_W) * 2.0 * EXT_X
			img.set_pixel(px, py, _land_col(Terrain.height(wx, wz)))
	return img

static func _land_col(h: float) -> Color:
	if h < Terrain.WATER_LEVEL + 0.3:
		return Color("1e3a4a")               # вода (море, реки, озёра)
	if h < 1.8:
		return Color("8a7a58")               # песок у воды
	if h < 30.0:
		return Color("4c5c38")               # зелень (низины)
	if h < 150.0:
		return Color("555f38")               # предгорья
	if h < 320.0:
		return Color("63604f")               # скалы
	if h < 500.0:
		return Color("6e6a5e")               # камень
	return Color("aab0b6")                   # снег

func _ready() -> void:
	_relief = Relief.new(Relief.Style.REGION)
	add_child(_relief)
	resized.connect(queue_redraw)

# Подписи живут в заголовке, чтобы не закрывать карту при малой ширине окна.
func with_title(title: Label) -> HBoxContainer:
	sides = FactionBadges.new()
	return sides.with_title(title)

func set_state(st: Dictionary, info_text: String, hc := false, spotted_uids := [], live_arr := []) -> void:
	state = st
	if sides:
		sides.set_campaign(st)
	info = info_text
	hardcore = hc
	spotted = spotted_uids
	live = live_arr
	queue_redraw()

func set_editable(on: bool) -> void:
	editable = on
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	_sel = -1
	_mode = ""
	queue_redraw()

func _process(_d: float) -> void:
	if state.is_empty() or not is_visible_in_tree():
		return
	if _notice_t > 0.0:
		_notice_t -= _d
		if _notice_t <= 0.0:
			_notice = ""
		queue_redraw()
	var mp := get_local_mouse_position()
	if mp != _mouse:
		_mouse = mp
		queue_redraw()

func side_col(side: int) -> Color:
	return COL_OPFOR if side == Targets.Side.OPFOR else COL_ALLY

func _v2(c) -> Vector2:
	if c is Vector2:
		return c
	return Vector2(float(c[0]), float(c[1]))

func _px(w: Vector2, sc: float, off: Vector2) -> Vector2:
	return off + Vector2(w.x * sc, -w.y * sc)

func _legend_height() -> float:
	return 72.0 if hardcore else 55.0

# В старых записях названия объектов стоят в именительном падеже.
const TASK_TITLES := {
	"Ударить по склад противника": "Удар по складу противника",
	"Ударить по завод противника": "Удар по заводу противника",
	"Ударить по аэродром противника": "Удар по аэродрому противника",
	"Ударить по объект противника": "Удар по объекту противника",
}

# Названия из старых сохранений и данные хоста остаются в исходном виде.
# Номер подставляем после перевода, только если совпал весь стандартный текст.
func _task_label(task: Dictionary) -> String:
	var label := str(task.get("text", ""))
	var number = task.get("target")
	if task.get("kind") == "convoy" and (number is int or number is float):
		if label == "Перехватить конвой %d" % int(number):
			return tr("Перехватить конвой %d", "campaign_task") % int(number)
	return tr(str(TASK_TITLES.get(label, label)), "campaign_task")

# Отдельная строка задач над картой. При нехватке места переносим всю задачу.
func _draw_tasks(f: Font, margin: float) -> float:
	var x := margin
	var y := 16.0
	for task in state.get("tasks", []):
		if bool(task.get("done", false)):
			continue
		var caption := tr("Задача: %s — награда %d") % [_task_label(task), roundi(float(task.get("reward", 0.0)))]
		var width := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		if x > margin and x + width > size.x - margin:
			x = margin
			y += 18.0
		draw_string(f, Vector2(x, y), caption, HORIZONTAL_ALIGNMENT_LEFT, size.x - 2 * margin, 13, COL_AMMO)
		x += width + 24.0
	return y + 8.0 if x > margin else 6.0

func _draw() -> void:
	var f := ThemeDB.fallback_font
	if state.is_empty() or not state.has("regiments"):
		_relief.hide()
		draw_string(f, Vector2(24, 44), tr("Карта войны недоступна: кампания не ведётся."), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, COL_TEXT)
		if info != "":
			draw_string(f, Vector2(24, 68), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_TEXT)
		return
	var m := 26.0
	var legend_h := _legend_height()
	# Подписи, команды и легенда не должны перекрывать саму карту.
	_relief.show()
	_relief.color = Color("171f22") if planning else Color.TRANSPARENT
	var ended := not Campaign.war_over_text(state).is_empty()
	var top := 58.0 if ended else _draw_tasks(f, m)
	var bottom := size.y - legend_h - (62.0 if editable else 8.0)
	var sc := minf((size.x - 2.0 * m) / (2.0 * EXT_X), maxf(0.1, bottom - top) / (2.0 * EXT_Y))
	var off := Vector2(size.x / 2.0, (top + bottom) / 2.0)
	_sc = sc
	_off = off
	# На карте те же координаты и высоты, что в основном мире.
	var frame := Rect2(_px(Vector2(-EXT_X, EXT_Y), sc, off), Vector2(2.0 * EXT_X * sc, 2.0 * EXT_Y * sc))
	if _relief.project(frame, sc):
		draw_mesh(_relief.roads, null)
	else:
		draw_texture_rect(terrain_texture(), frame, false)
	for gx in range(-4, 5):
		var wx := gx * 2000.0
		draw_line(_px(Vector2(wx, -EXT_Y), sc, off), _px(Vector2(wx, EXT_Y), sc, off), COL_GRID, 1.0)
	for gy in range(-1, 2):
		var wy := gy * 2000.0
		draw_line(_px(Vector2(-EXT_X, wy), sc, off), _px(Vector2(EXT_X, wy), sc, off), COL_GRID, 1.0)
	# линия фронта (этап 2 плана): вычисляется из позиций живых полков, не статичная x=0
	var front: Array = Campaign.compute_front(state)
	if front.size() >= 2:
		var fpts := PackedVector2Array()
		for fp in front:
			fpts.append(_px(Vector2(float(fp[0]), float(fp[1])), sc, off))
		draw_polyline(fpts, COL_FRONT, 2.0)
	else:
		draw_line(_px(Vector2(0, -EXT_Y), sc, off), _px(Vector2(0, EXT_Y), sc, off), COL_FRONT, 2.0)
	# оперативные задачи штаба (этап 7): активные задачи с наградой из казны
	var owners: Array = state.get("nodes", [])
	var kn: Dictionary = state.get("key_nodes", {})
	var capitals: Array = [int(kn.get("opfor", -1)), int(kn.get("ally", -1))]
	# города приходят и числами (локальный state), и float (JSON-дельта "cm") — приводим
	var cities_int: Array = []
	for c in kn.get("cities", []):
		cities_int.append(int(c))
	for i in Terrain.ROAD_NODES.size():
		var np := _px(Terrain.ROAD_NODES[i], sc, off)
		var own := int(owners[i]) if i < owners.size() else -1
		if own < 0:
			draw_arc(np, 4.0, 0.0, TAU, 16, Color(1, 1, 1, 0.4), 1.2)
		else:
			draw_circle(np, 4.0, Color(side_col(own), 0.85))
			draw_arc(np, 4.0, 0.0, TAU, 16, Color(1, 1, 1, 0.5), 1.0)
		if capitals.has(i):
			draw_rect(Rect2(np - Vector2(7, 7), Vector2(14, 14)), Color(1, 1, 1, 0.85), false, 1.5)
			draw_string(f, np + Vector2(10.0, -8.0), "СТ", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.85))
		elif cities_int.has(i):
			draw_string(f, np + Vector2(8.0, -8.0), "Г", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.75))
	if not sides or not sides.visible:
		for side in 2:
			var name_key := "СОЮЗНИКИ" if side == 0 else "ПРОТИВНИК"
			var caption := tr(name_key)
			var width := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var x := 14.0 if side == 0 else size.x - width - 14.0
			var pos := Vector2(x, bottom - 9.0)
			draw_string_outline(f, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color("11191e"))
			draw_string(f, pos, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_ALLY if side == 0 else COL_OPFOR)

	for cv in state.get("convoys", []):
		if hardcore and int(cv["side"]) != Targets.Side.ALLY:
			continue   # разведка: чужие конвои не рисуем
		var a := _v2(cv["from"])
		var b := _v2(cv["to"])
		draw_dashed_line(_px(a, sc, off), _px(b, sc, off), Color(side_col(int(cv["side"])), 0.5), 1.5, 7.0)
		draw_circle(_px(a.lerp(b, 0.4), sc, off), 3.0, side_col(int(cv["side"])))
	# маршруты звеньев авиации (этап 9): линия вылета, точка — текущая позиция
	var wc := float(state.get("war_clock", 0.0))
	for air in state.get("airs", []):
		if hardcore and int(air["side"]) != Targets.Side.ALLY:
			continue   # разведка: чужие звенья не рисуем
		var fa := _v2(air["from"])
		var fb := _v2(air["to"])
		draw_dashed_line(_px(fa, sc, off), _px(fb, sc, off), Color(side_col(int(air["side"])), 0.7), 1.5, 5.0)
		var dur := maxf(1.0, float(air["eta"]) - float(air["t0"]))
		var ap := fa.lerp(fb, clampf((wc - float(air["t0"])) / dur, 0.0, 1.0))
		draw_circle(_px(ap, sc, off), 3.5, side_col(int(air["side"])))
	for st in state.get("structures", []):
		_draw_structure(f, st, sc, off)
	# наша база
	var base_p := _px(Vector2(Terrain.BASE_X, Terrain.BASE_Z), sc, off)
	draw_rect(Rect2(base_p - Vector2(8, 8), Vector2(16, 16)), Color(COL_ALLY, 0.2))
	draw_rect(Rect2(base_p - Vector2(8, 8), Vector2(16, 16)), COL_ALLY, false, 1.5)
	draw_string(f, base_p + Vector2(-4.0, 4.0), "Б", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.85))
	var live_by_uid := {}
	for lv in live:
		live_by_uid[int(lv["uid"])] = lv
	for reg in state.get("regiments", []):
		_draw_regiment(f, reg, sc, off, hardcore, spotted, live_by_uid.get(int(reg["uid"])))
	if training != null:
		training.draw_routes(self, sc, off)
	var ly := size.y - legend_h + 16.0
	for i in LEGEND.size():
		draw_string(f, Vector2(m, ly + i * 17.0), tr(LEGEND[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_TEXT)
	if hardcore:
		draw_string(f, Vector2(m, ly + 51.0), tr("Разведка: свои полки — только позиция; противник — только там, где его видят союзники."), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_TEXT)
	# командирская карта (этап 10): панель приказов над легендой
	if editable:
		_draw_commander(f)
	# экран окончания войны (этап 6): баннер поверх карты — победитель и причина
	var over_txt := Campaign.war_over_text(state, true)
	if over_txt != "":
		var font_size := 22
		while font_size > 12 and f.get_string_size(over_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > size.x - 36.0:
			font_size -= 1
		var w := f.get_string_size(over_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 36.0
		var rect := Rect2(Vector2((size.x - w) / 2.0, 14.0), Vector2(w, 40.0))
		draw_rect(rect, Color(0, 0, 0, 0.75))
		var win: int = int(state.get("over", {}).get("winner", 0))
		draw_rect(rect, Color(side_col(win), 0.9), false, 2.0)
		draw_string(f, rect.position + Vector2(18.0, 27.0), over_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, side_col(win))

func _draw_structure(f: Font, st: Dictionary, sc: float, off: Vector2) -> void:
	var p := _px(_v2(st["center"]), sc, off)
	var kind := str(st["kind"])
	var s := 10.0 if kind == "depot" else 14.0
	var col := side_col(int(st["side"]))
	if not bool(st.get("alive", true)):
		draw_rect(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0), Color(COL_DEAD, 0.35))
		draw_line(p + Vector2(-s, -s), p + Vector2(s, s), COL_DEAD, 2.0)
		draw_line(p + Vector2(-s, s), p + Vector2(s, -s), COL_DEAD, 2.0)
		return
	var cap: float = Campaign.DEPOT_CAP if kind == "depot" else Campaign.FACTORY_CAP
	var fill: float = clampf(float(st.get("stock", 0.0)) / cap, 0.0, 1.0)
	draw_rect(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0), Color(col, 0.2))
	if fill > 0.01:
		draw_rect(Rect2(p.x - s, p.y + s - 2.0 * s * fill, 2.0 * s, 2.0 * s * fill), Color(col, 0.75))
	draw_rect(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0), col, false, 1.5)
	var tag := "З"
	if kind == "depot":
		tag = "Д"
	elif kind == "airbase":
		tag = "АВ"
	draw_string(f, p + Vector2(-6.0, 4.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.85))

func _draw_regiment(f: Font, reg: Dictionary, sc: float, off: Vector2, hc := false, spotted_uids := [], lv = null) -> void:
	var alive := _reg_alive_count(reg)
	var center := _v2(reg["center"])
	if lv != null:
		center = _v2(lv["center"])
	var p := _px(center, sc, off)
	var col := side_col(int(reg["side"]))
	var is_ally := int(reg["side"]) == Targets.Side.ALLY
	if hc:
		if not is_ally and not spotted_uids.has(int(reg["uid"])):
			return   # разведка: врага рисуем, только если его видят союзники
		if alive == 0:
			return   # в разведрежиме погибшие полки не отмечаем
		if is_ally:
			var rr := 9.0 + minf(float(alive), 24.0) * 0.5
			draw_circle(p, rr, Color(col, 0.25))
			draw_arc(p, rr, 0.0, TAU, 40, col, 1.5)
			_hover(f, reg, lv, alive, p, sc, off, col)
			return   # свои — местоположение полка и карточка при наведении
	if alive == 0:
		draw_circle(p, 8.0, Color(COL_DEAD, 0.4))
		draw_line(p + Vector2(-5, -5), p + Vector2(5, 5), COL_DEAD, 2.0)
		draw_line(p + Vector2(-5, 5), p + Vector2(5, -5), COL_DEAD, 2.0)
		return
	var r := 9.0 + minf(float(alive), 24.0) * 0.5
	var broken: bool = float(reg.get("morale", 1.0)) < Campaign.ROUTE
	draw_circle(p, r, Color(col, 0.22))
	draw_arc(p, r, 0.0, TAU, 40, Color(COL_DEAD, 0.9) if broken else col, 2.0)
	draw_string(f, p + Vector2(-5.0, 5.0), str(REG_TAG.get(str(reg["type"]), "?")), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.95))
	if broken:
		var sx := 1.0 if int(reg["side"]) == Targets.Side.OPFOR else -1.0
		var a := p + Vector2((r + 3.0) * sx, 0.0)
		var b := a + Vector2(14.0 * sx, 0.0)
		draw_line(a, b, Color(COL_DEAD, 0.9), 2.0)
		draw_polyline(PackedVector2Array([b - Vector2(5.0 * sx, -4.0), b, b - Vector2(5.0 * sx, 4.0)]), Color(COL_DEAD, 0.9), 2.0)
	var bw := 30.0
	var bx := p.x - bw / 2.0
	var by := p.y + r + 4.0
	_bar(bx, by, bw, float(reg.get("ammo", 1.0)), COL_AMMO)
	_bar(bx, by + 5.0, bw, float(reg.get("morale", 1.0)), COL_MORALE)
	_bar(bx, by + 10.0, bw, float(reg.get("fatigue", 0.0)), COL_FATIG)
	# командирская карта (этап 10): выбор, приказ командира «К», приоритет подвоза «П»
	if editable and int(reg["side"]) == Targets.Side.ALLY:
		if int(reg["uid"]) == _sel:
			draw_arc(p, r + 4.0, 0.0, TAU, 40, Color(1, 1, 1, 0.9), 1.5)
		if bool(reg.get("player_order", false)):
			draw_string(f, p + Vector2(r + 3.0, -r - 2.0), "К", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
		if bool(reg.get("supply_prio", false)):
			draw_string(f, p + Vector2(r + 3.0, -r + 10.0), "П", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COL_AMMO)
	_hover(f, reg, lv, alive, p, sc, off, col)

func _bar(x: float, y: float, w: float, v: float, col: Color) -> void:
	draw_rect(Rect2(x, y, w, 3.0), Color(0, 0, 0, 0.55))
	var vv := clampf(v, 0.0, 1.0)
	if vv > 0.01:
		draw_rect(Rect2(x, y, w * vv, 3.0), col)

# Карточка полка при наведении: состав, дух/боезапас/усталость и стрелочка — куда полк едет
func _hover(f: Font, reg: Dictionary, lv, alive: int, p: Vector2, sc: float, off: Vector2, col: Color) -> void:
	if _mouse == Vector2.INF:
		return
	var r := 9.0 + minf(float(alive), 24.0) * 0.5
	if p.distance_to(_mouse) > maxf(14.0, r + 5.0):
		return
	var goal = (lv["goal"] if lv != null else reg.get("goal"))
	if goal != null:
		var gp := _px(_v2(goal), sc, off)
		draw_dashed_line(p, gp, Color(col, 0.9), 2.0, 8.0)
		var dv := gp - p
		if dv.length() > 12.0:
			dv = dv.normalized()
			var pv := dv.orthogonal()
			draw_colored_polygon(PackedVector2Array([gp, gp - dv * 10.0 + pv * 5.0, gp - dv * 10.0 - pv * 5.0]), Color(col, 0.9))
	var names := {"line": "Танковый полк", "arty": "Артиллерийский полк", "aa": "Зенитный полк"}
	var orders := {"attack": "атака", "defend": "оборона", "concentrate": "сбор перед ударом"}
	var lines: Array = [
		str(names.get(str(reg["type"]), "Полк")) + ", машин: " + str(alive),
		"Б/к %d%%   дух %d%%   усталость %d%%" % [
			int(round(float(reg.get("ammo", 1.0)) * 100.0)),
			int(round(float(reg.get("morale", 1.0)) * 100.0)),
			int(round(float(reg.get("fatigue", 0.0)) * 100.0))],
		"Приказ: " + str(orders.get(str(reg.get("order", "hold")), "держать позицию")),
	]
	var w := 0.0
	for l in lines:
		w = maxf(w, f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
	var pad := 7.0
	var rect := Rect2(p + Vector2(14.0, -float(lines.size()) * 16.0 - pad), Vector2(w + pad * 2.0, float(lines.size()) * 16.0 + pad * 2.0))
	if rect.position.x + rect.size.x > size.x:
		rect.position.x = p.x - rect.size.x - 14.0
	if rect.position.y < 0.0:
		rect.position.y = p.y + 14.0
	draw_rect(rect, Color(0, 0, 0, 0.72))
	draw_rect(rect, Color(1, 1, 1, 0.25), false, 1.0)
	var ty := rect.position.y + 15.0
	for l in lines:
		draw_string(f, rect.position + Vector2(pad, ty), l, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_TEXT)
		ty += 16.0

# --- командирская карта (этап 10) -------------------------------------------
# Клик по своему полку — выбор; кнопки панели — приказ (attack/move — с точкой
# на карте, retreat/auto/prio — сразу); «Склад» — клик по своему узлу дорог.
# Всё уходит сигналами владельцу, состояние не меняет.

func _notice_msg(t: String) -> void:
	_notice = t
	_notice_t = 3.0
	queue_redraw()

func _reg_screen(reg: Dictionary) -> Vector2:
	var center := _v2(reg["center"])
	for lv in live:
		if int(lv["uid"]) == int(reg["uid"]):
			center = _v2(lv["center"])
			break
	return _px(center, _sc, _off)

func _reg_radius(reg: Dictionary) -> float:
	return 9.0 + minf(float(_reg_alive_count(reg)), 24.0) * 0.5

# Живые юниты полка: в полном состоянии — массив записей, в сжатом виде карты
# от хоста (этап 12, "cm") — строка '0'/'1' в прежнем порядке
func _reg_alive_count(reg: Dictionary) -> int:
	var units = reg.get("units", [])
	if units is String:
		var n := 0
		for ch in units:
			if ch == "1":
				n += 1
		return n
	var alive := 0
	for u in units:
		if bool(u.get("alive", true)):
			alive += 1
	return alive

func _reg_alive(reg: Dictionary) -> bool:
	var units = reg.get("units", [])
	if units is String:
		return units.contains("1")
	for u in units:
		if bool(u.get("alive", true)):
			return true
	return false

func _reg_at(mp: Vector2, side: int) -> int:
	for reg in state.get("regiments", []):
		if int(reg["side"]) != side or not _reg_alive(reg):
			continue
		if hardcore and side != Targets.Side.ALLY and not spotted.has(int(reg["uid"])):
			continue
		if _reg_screen(reg).distance_to(mp) <= maxf(14.0, _reg_radius(reg) + 5.0):
			return int(reg["uid"])
	return -1

func _reg_by_uid(uid: int) -> Dictionary:
	for reg in state.get("regiments", []):
		if int(reg["uid"]) == uid:
			return reg
	return {}

func _draw_commander(f: Font) -> void:
	_btns = []
	var labels := [["attack", "Атака"], ["move", "В точку"], ["retreat", "Отход"],
		["auto", "Авто"], ["prio", "Подвоз"], ["depot", "Склад"]]
	var bx := 26.0
	var by := size.y - _legend_height() - 34.0
	for b in labels:
		var label := tr(str(b[1]))
		var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 18.0
		var r := Rect2(Vector2(bx, by), Vector2(w, 26.0))
		var active: bool = str(b[0]) == _mode
		draw_rect(r, Color(0.15, 0.35, 0.15, 0.7) if active else Color(0, 0, 0, 0.55))
		draw_rect(r, Color(COL_ALLY, 0.9 if active else 0.45), false, 1.2)
		draw_string(f, r.position + Vector2(9.0, 18.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, COL_TEXT)
		_btns.append({"rect": r, "mode": str(b[0])})
		bx += w + 8.0
	var hint := tr(_notice) if _notice != "" else _commander_hint()
	var tint := Color(1.0, 0.7, 0.2) if _notice != "" else Color("9bbcf1")
	draw_string(f, Vector2(26.0, by - 9.0), hint, HORIZONTAL_ALIGNMENT_LEFT, size.x - 52.0, 13, tint)

func _commander_hint() -> String:
	var hint := tr("Выберите свой полк кликом")
	if _sel >= 0:
		var reg := _reg_by_uid(_sel)
		if not reg.is_empty():
			hint = tr("Полк %d (%s)") % [_sel, str(REG_TAG.get(str(reg["type"]), "?"))]
			if bool(reg.get("player_order", false)):
				hint += tr(" · приказ командира")
			if bool(reg.get("supply_prio", false)):
				hint += tr(" · подвоз первым")
	if _mode == "attack":
		hint += tr(" · клик по полку противника — атака")
	elif _mode == "move":
		hint += tr(" · клик по карте — выдвижение и удержание")
	elif _mode == "depot":
		hint += tr(" · клик по своему узлу дорог — склад (%d)") % roundi(Campaign.NEW_DEPOT_COST)
	return hint

func _gui_input(event: InputEvent) -> void:
	if not editable or state.is_empty():
		return
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	for b in _btns:
		if (b["rect"] as Rect2).has_point(mb.position):
			_on_cmd_btn(str(b["mode"]))
			return
	if Campaign.war_over_text(state) != "":
		_notice_msg("Война окончена")
		return
	if _mode == "depot":
		var best_i := -1
		var best_d := 14.0
		for i in Terrain.ROAD_NODES.size():
			var d := _px(Terrain.ROAD_NODES[i], _sc, _off).distance_to(mb.position)
			if d < best_d:
				best_d = d
				best_i = i
		if best_i >= 0:
			depot_requested.emit(best_i)
			_mode = ""
		else:
			_notice_msg("Кликните ближе к узлу дорог")
		queue_redraw()
		return
	var own_uid := _reg_at(mb.position, Targets.Side.ALLY)
	if own_uid >= 0:
		_sel = own_uid
		queue_redraw()
		return
	if _mode == "attack":
		if _sel < 0:
			_notice_msg("Выберите свой полк")
		else:
			var foe_uid := _reg_at(mb.position, 1 - Targets.Side.ALLY)
			if foe_uid >= 0:
				var c := _v2(_reg_by_uid(foe_uid)["center"])
				commander_order.emit(_sel, "attack", c)
				_mode = ""
			else:
				_notice_msg("Приказ «атака»: кликните по полку противника")
	elif _mode == "move":
		if _sel >= 0:
			var world := Vector2((mb.position.x - _off.x) / _sc, -(mb.position.y - _off.y) / _sc)
			commander_order.emit(_sel, "move", world)
			_mode = ""
	else:
		_sel = -1   # клик в пустое место — снять выбор
	queue_redraw()

func _on_cmd_btn(mode: String) -> void:
	if mode == "attack" or mode == "move" or mode == "depot":
		_mode = mode
	elif mode == "retreat":
		if _sel >= 0:
			commander_order.emit(_sel, "retreat", null)
		else:
			_notice_msg("Выберите свой полк")
	elif mode == "auto":
		if _sel >= 0:
			commander_order.emit(_sel, "auto", null)
		else:
			_notice_msg("Выберите свой полк")
	elif mode == "prio":
		if _sel >= 0:
			supply_prio.emit(_sel)
		else:
			_notice_msg("Выберите свой полк")
	queue_redraw()
