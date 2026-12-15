extends Control
# Приборы + экран настройки джойстика (F1) + живая карта войны кампании (map.gd, хост).


const Ctl = preload("res://ctl.gd")
const Weapons = preload("res://weapons.gd")

const Terrain = preload("res://terrain.gd")
const Damage = preload("res://damage.gd")
const StratMap = preload("res://map.gd")
const FactionBadges = preload("res://faction_badges.gd")
const Roles = preload("res://roles.gd")
const Landing = preload("res://menu_stage.gd")
var _badge := Landing.frame(0, 0)
const Relief = preload("res://map_relief.gd")
var _sheet := Control.new()
var _region := Relief.new(Relief.Style.FLIGHT)
const AMBER := Color("ffb000")

var ctl
var pitch := 0.0
var roll := 0.0
var speed := 0.0
var alt := 0.0
var vs := 0.0
var hdg := 0.0
var col := 0.0
var crash_msg := ""
var menu_open := false
var show_panel := true
var head_info := ""
var dmg                     # damage.gd, выставляет view.setup; null — панели повреждений нет
var ammo := 0
var ammo_max := 0
var seat := 0                   # 0 — пилот, 1 — стрелок
var gun_ammo := 0
var gun_cap := 0
var gun_yaw := 0.0
var gun_pitch := 0.0
var gun_limited := false
var shell := 0                  # выбранный снаряд пушки (Weapons.SHELL_*)
var atgm := 0                   # боезапас ПТУР
var atgm_cap := 0
var free_look := false          # активен свободный обзор (левый Alt)
var fov := 80.0
var tgt_alive := 0
var tgt_total := 0
var kills := [0, 0]             # сбито по ролям: [пилот, стрелок]
var kill_log: Array = []        # киллфид: [{kind, killer, t}] — только убийства игроками, гаснет со временем
const KILL_LOG_LIFE := 8.0      # сколько секунд запись живёт на экране
var clock := 0.0                # часы симуляции (для возраста записей киллфида)
var time_k := 1.0               # ускорение времени (R): 1 или 2
var map_open := false           # карта на M
var units: Array = []           # юниты для карты: [{p, alive, friend, kind, hp}]
var heli_pos := Vector2.ZERO
var heli_fwd := Vector2(0, 1)
var obs_pos := Vector2.ZERO
var thermal := false            # активен тепловизор стрелка (N)
var heat_spots: Array = []      # «горячие» юниты в кадре: [{p: Vector2, r: float}]

# Прицельный комплекс: баллистические марки, захват, упреждение
var rng_valid := false
var rng_dist := -1.0
var rng_id := -1
var ball_vis := false
var ball_pos := Vector2.ZERO
var ball_kind := ""
var tof := 0.0
var pilot_gun_vis := false      # прицел стрелка проецируется на ИЛС пилота
var pilot_gun_pos := Vector2.ZERO

# Переменные для прицела
var glass_poly := PackedVector2Array()   # экранный контур стекла (проецируется из модели)
var reticle_visible := false
var game                          # view.gd — для коопа и статуса сети
var main_ref                      # main.gd — «Выйти в меню» (to_menu живёт там)
var obs_btn: Button               # кнопка «Наблюдатель» (видна только в соло)
var resp_btn: Button               # кнопка «Респавн» (соло и хост; раньше была на R)
var gun_cam := false               # стрелок сейчас в камере из пушки (зажата ПКМ)
var start_open := true             # стартовый экран выбора режима ещё не закрыт
var game_ui := false               # внутриигровой интерфейс (приборы): скрыт в главном меню

var adi
var menu := preload("res://settings_panel.gd").new()
var center: CenterContainer
var _monitor: Control
var _bind_hint: Label
var _dead_zone: Label
var _map_entry: Button
var _map_close: Button
var _log_entry: Button
var _log_close: Button
var _journal: ScrollContainer
var _address: Label
var dev_btn: Button
var mode_opt: OptionButton
var dz_slider: HSlider
var bind_btns := {}
var inv_boxes := {}
var font: Font
var ip_edit: LineEdit
var port_edit: LineEdit
var net_status: Label
var _host_btn: Button
var _join_btn: Button
var _leave_btn: Button
var _lobby := preload("res://lobby_fields.gd").new()

var terrain                     # terrain.gd — для карты (дороги, константы)
var thermal_rect: ColorRect
var thermal_black := false      # полярность ТПВ: false — горячее белое, true — горячее чёрное
var sight_mat: ShaderMaterial
var road_lines: Array = []
var map_overlay: Control              # полноэкранный оверлей карты войны (шаг 5)
var map_info: Label
var sur_btn: Button                   # капитуляция на карте войны (этап 6, только хост кампании)
var _sur_arm := false                 # подтверждение капитуляции вторым нажатием
var plan_btn: Button                  # возврат в планирование (этап 7, перегон на базу)
var _plan_arm := false                # подтверждение возврата вторым нажатием
var log_overlay: Control              # полноэкранный оверлей журнала войны (шаг 6)
var _log_sides := FactionBadges.new()
var log_box: Label                    # текст журнала (пушит main.gd, только хост кампании)
var strat_map                         # map.gd

# ---- ДОБАВЛЕНО: маркерный материал «горячих» юнитов для тепловизора ----
var heat_mat: StandardMaterial3D
var _heat_on := false
var _heat_t := 0.0

class Adi extends Control:
	var pitch := 0.0
	var roll := 0.0
	func _init() -> void:
		custom_minimum_size = Vector2(120, 120)
		size = Vector2(120, 120)
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
			set_process(is_visible_in_tree())
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		var c := size / 2.0
		var off := pitch * 70.0
		draw_set_transform(c, -roll, Vector2.ONE)
		# Плавный переход оттенков неба и земли у горизонта.
		draw_rect(Rect2(-300, -600 + off, 600, 600), Color("376c9c"))
		draw_rect(Rect2(-300, off, 600, 600), Color("684633"))
		var sky := Color("8bc1d9")
		var earth := Color("b0895c")
		draw_polygon(PackedVector2Array([Vector2(-190, off), Vector2(190, off), Vector2(190, off - 70), Vector2(-190, off - 70)]),
				PackedColorArray([sky, sky, Color("8bc1d900"), Color("8bc1d900")]))
		draw_polygon(PackedVector2Array([Vector2(-190, off), Vector2(190, off), Vector2(190, off + 70), Vector2(-190, off + 70)]),
				PackedColorArray([earth, earth, Color("b0895c00"), Color("b0895c00")]))
		draw_line(Vector2(-300, off), Vector2(300, off), Color.WHITE, 1.6, true)
		for d in [-20, -10, 10, 20]:
			var y := off - deg_to_rad(float(d)) * 70.0
			draw_line(Vector2(-14, y), Vector2(14, y), Color.WHITE, 1.6, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var mark := PackedVector2Array([c + Vector2(-35, 0), c + Vector2(-14, 0), c + Vector2(0, 7), c + Vector2(14, 0), c + Vector2(35, 0)])
		draw_polyline(mark, Color("243244"), 5.0, true)
		draw_polyline(mark, Color("ffc375"), 2.6, true)

class Mon extends Control:
	var ctl
	func _init() -> void:
		custom_minimum_size = Vector2(440, 170)
		set_process(false)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _ready() -> void:
		set_process(is_visible_in_tree())
	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
			set_process(is_visible_in_tree())
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		var f := ThemeDB.fallback_font
		for i in 10:
			var y := i * 17.0
			var v: float = ctl.raw(i)
			draw_string(f, Vector2(0, y + 13), tr("ось %d") % i, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("bed0db"))
			draw_rect(Rect2(50, y + 2, 200, 12), Color("283e4e"))
			draw_rect(Rect2(150, y + 2, 100.0 * v, 12) if v >= 0.0 else Rect2(150.0 + 100.0 * v, y + 2, -100.0 * v, 12), Color("ffc375"))
			draw_line(Vector2(150, y), Vector2(150, y + 16), Color.WHITE, 1.0)
			var tag := ""
			for a in ctl.ORDER:
				if ctl.map[a].axis == i:
					tag += tr(ctl.SHORT[a]) + " "
			draw_string(f, Vector2(262, y + 13), "%+.2f  %s" % [v, tag], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.8, 0.9, 0.6))

func _ready() -> void:
	font = ThemeDB.fallback_font
	_badge.bg_color = Color("0d1c28d4")
	_badge.shadow_size = 0
	_badge.set_border_width_all(0)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	adi = Adi.new()
	add_child(adi)
	# На отдельном слое карта закрывает весь прямоугольник, включая авиагоризонт.
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.hide()
	add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet.add_child(_region)
	_sheet.draw.connect(_draw_map)
	terrain = Terrain.new()
	road_lines = terrain.roads()
	build_thermal()
	build_menu()
	build_map_overlay()
	build_log_overlay()
	set_process(game_ui)

# Стартовый экран переехал в menu.gd (главное меню); здесь только флаг для гейтов ввода
func close_start() -> void:
	start_open = false
func open_start() -> void:
	if menu_open:
		toggle_menu()
	start_open = true

# Внутриигровой интерфейс (приборы, панели): виден только в игре —
# в главном меню вместо него menu.gd (main.gd вызывает при старте и «Выйти в меню»)
func show_game_ui(on: bool) -> void:
	game_ui = on
	_sheet.visible = _show_sheet()
	set_process(on)
	if adi != null:
		adi.visible = on and show_panel
	if thermal_rect != null:
		thermal_rect.visible = false
	queue_redraw()

func toggle_terrain_map() -> void:
	map_open = not map_open

func _on_to_menu() -> void:
	if main_ref != null:
		main_ref.to_menu()

func _on_respawn() -> void:
	# респавн вертолёта: соло и пилот-хост (клиенту состояние придёт со снапшотами)
	if game != null and game.net != null and not game.net.is_client() and game.sim != null:
		game.sim.reset()

# Кнопка «Наблюдатель» в меню F1 (соло): свободный полёт ↔ пилот
func _on_observer() -> void:
	if game != null:
		game.toggle_observer()

# ---- ДОБАВЛЕНО: материал-маркер и переключение оверлея на юнитах группы "heat" ----
func _make_heat_mat() -> void:
	heat_mat = StandardMaterial3D.new()
	heat_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	heat_mat.albedo_color = Color(1.0, 0.0, 1.0)   # маркер: шейдер находит его по «пурпурности»
	heat_mat.disable_fog = true

func _apply_heat(on: bool) -> void:
	if heat_mat == null:
		_make_heat_mat()
	for n in get_tree().get_nodes_in_group("heat"):
		_set_overlay(n, heat_mat if on else null)

func _set_overlay(n: Node, m: Material) -> void:
	if n is GeometryInstance3D and n.material_overlay != m:
		n.material_overlay = m
	for c in n.get_children():
		_set_overlay(c, m)

func build_thermal() -> void:
	# Камера прицела стрелка: ТВ / ТПВ. Экранный шейдер поверх мира, под прицелами HUD
	thermal_rect = ColorRect.new()
	add_child(thermal_rect)
	thermal_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thermal_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thermal_rect.show_behind_parent = true
	thermal_rect.visible = false
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int mode = 0;        // 0 ТВ, 1 ТПВ белое-горячее, 2 ТПВ чёрное-горячее
uniform float zoom = 1.0;    // кратность: шум и мягкость растут при увеличении

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float lines = 1080.0;
	float ln = floor(uv.y * lines);
	float fr = floor(TIME * 25.0);

	float blur = 0.0;
	vec2 d = uv - 0.5;
	vec3 col;

	if (mode == 0) {
		// цветное ТВ: лёгкая хроматическая аберрация, пониженная насыщенность
		float ca = 0.0008;
		col.r = textureLod(screen_tex, uv + d * ca, 0.0).r;
		col.g = textureLod(screen_tex, uv, 0.0).g;
		col.b = textureLod(screen_tex, uv - d * ca, 0.0).b;
		float l = dot(col, vec3(0.3, 0.59, 0.11));
		col = mix(vec3(l), col, 0.8);
		col = (col - 0.5) * 1.1 + 0.5;
		col *= vec3(1.0, 0.99, 0.94);
		col += (hash(uv * vec2(1280.0, 720.0) + fr) - 0.5) * 0.025;
	} else {
		vec3 s = textureLod(screen_tex, uv, 0.35).rgb;
		// маркер юнитов: чистый пурпур (R и B высокие, G низкий)
		float heat = clamp((min(s.r, s.b) - s.g) * 1.6, 0.0, 1.0);
		vec3 g3 = textureLod(screen_tex, uv, 3.0).rgb;
		float glow = clamp((min(g3.r, g3.b) - g3.g) * 1.6, 0.0, 1.0);

		float l = dot(s, vec3(0.3, 0.5, 0.2));
		float v = clamp((l - 0.05) * 0.8, 0.0, 0.5) * (1.0 - heat);
		v += glow * 0.12;                                                  // ореол вокруг горячего
		v = mix(v, 0.97, heat);                                            // сама модель — почти белая
		v += (hash(uv * vec2(640.0, 360.0) + fr) - 0.5) * 0.05;            // шум
		v = clamp(v, 0.0, 1.0);
		if (mode == 2) {
			v = 1.0 - v;
		}
		col = vec3(v) * vec3(0.95, 0.98, 0.95);
	}

	// строчная структура и виньетка
	col *= 1.0 - 0.10 * (0.5 + 0.5 * sin(uv.y * lines * 3.14159));
	float r = length(vec2(d.x * aspect, d.y));
	float vg = smoothstep(0.55, 1.05, r) * 0.7;
	col = (mode == 2) ? mix(col, vec3(0.15), vg) : col * (1.0 - vg);

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
"""
	sight_mat = ShaderMaterial.new()
	sight_mat.shader = sh
	thermal_rect.material = sight_mat

func lbl(t: String, s: int) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", s)
	return l

func build_menu() -> void:
	center = CenterContainer.new()
	center.visible = false
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# панель справа, чтобы игру было видно во время настройки
	center.anchor_left = 0.55
	center.add_child(menu)
	menu.close.pressed.connect(_close_settings)
	var v := menu.body
	dev_btn = Button.new()
	dev_btn.custom_minimum_size.x = 460
	dev_btn.clip_text = true
	dev_btn.pressed.connect(func(): ctl.next_device())
	v.add_child(dev_btn)
	var mon := Mon.new()
	_monitor = mon
	mon.ctl = ctl
	v.add_child(mon)
	var hint := lbl("Нажми «Назначить» и подвигай нужной осью: она определится сама.", 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 460
	_bind_hint = hint
	v.add_child(hint)
	for a in Ctl.ORDER:
		var h := HBoxContainer.new()
		var l := lbl(Ctl.NAMES[a], 14)
		l.custom_minimum_size.x = 250
		h.add_child(l)
		var b := Button.new()
		b.custom_minimum_size.x = 160
		b.pressed.connect(ctl.begin_bind.bind(a))
		h.add_child(b)
		bind_btns[a] = b
		var c := CheckBox.new()
		c.text = "инверсия"
		c.toggled.connect(_on_inv.bind(a))
		h.add_child(c)
		inv_boxes[a] = c
		v.add_child(h)
	mode_opt = OptionButton.new()
	mode_opt.add_item("Шаг: абсолютный (рычаг или ползунок газа)")
	mode_opt.add_item("Шаг: скоростной (ручка вверх/вниз меняет шаг)")
	mode_opt.item_selected.connect(_on_mode)
	v.add_child(mode_opt)
	var dh := HBoxContainer.new()
	dh.add_child(lbl("Мёртвая зона", 14))
	dz_slider = HSlider.new()
	dz_slider.min_value = 0.0
	dz_slider.max_value = Ctl.MAX_DEAD
	dz_slider.step = 0.01
	dz_slider.custom_minimum_size.x = 200
	dz_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dz_slider.value_changed.connect(_on_dz)
	dh.add_child(dz_slider)
	_dead_zone = lbl("", 14)
	_dead_zone.custom_minimum_size.x = 44
	_dead_zone.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dh.add_child(_dead_zone)
	v.add_child(dh)
	if game != null and game.net != null:
		v.add_child(HSeparator.new())
		v.add_child(lbl("Кооп (пилот + стрелок)", 18))
		var nh := HBoxContainer.new()
		_address = lbl("Адрес:", 14)
		nh.add_child(_address)
		ip_edit = LineEdit.new()
		ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ip_edit.text = "127.0.0.1"
		ip_edit.custom_minimum_size.x = 150
		nh.add_child(ip_edit)
		nh.add_child(lbl("Порт:", 14))
		port_edit = LineEdit.new()
		port_edit.text = "%d" % game.net.DEFAULT_PORT
		port_edit.custom_minimum_size.x = 70
		nh.add_child(port_edit)
		_lobby.watch(ip_edit)
		_lobby.watch(port_edit)
		v.add_child(nh)
		var actions := HBoxContainer.new()
		_host_btn = Button.new()
		_host_btn.text = "Хост (текущее место)"
		_host_btn.pressed.connect(_on_net_host)
		_join_btn = Button.new()
		_join_btn.text = "Подключиться"
		_join_btn.pressed.connect(_on_net_join)
		_leave_btn = Button.new()
		_leave_btn.text = "Выйти из коопа"
		_leave_btn.pressed.connect(_on_net_leave)
		for button in [_host_btn, _join_btn, _leave_btn]:
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			actions.add_child(button)
		v.add_child(actions)
		net_status = lbl(game.net.status_text(), 13)
		net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		net_status.custom_minimum_size.x = 460
		v.add_child(net_status)
		game.net.state_changed.connect(_refresh_lobby)

	obs_btn = Button.new()
	obs_btn.text = "Наблюдатель (свободный обзор)"
	obs_btn.custom_minimum_size.x = 460
	obs_btn.pressed.connect(_on_observer)
	v.add_child(obs_btn)

	resp_btn = Button.new()
	resp_btn.text = "Респавн (взлететь снова)"
	resp_btn.custom_minimum_size.x = 460
	resp_btn.pressed.connect(_on_respawn)
	v.add_child(resp_btn)

	var wb := Button.new()
	wb.text = "Выйти в меню"
	wb.pressed.connect(_on_to_menu)
	v.add_child(wb)
	v.add_child(HSeparator.new())
	_map_entry = Button.new()
	_map_entry.text = "Карта войны"
	_map_entry.custom_minimum_size.x = 460
	_map_entry.pressed.connect(toggle_map)
	v.add_child(_map_entry)
	_log_entry = Button.new()
	_log_entry.text = "Журнал войны"
	_log_entry.custom_minimum_size.x = 460
	_log_entry.pressed.connect(toggle_log)
	v.add_child(_log_entry)

func _close_settings() -> void:
	toggle_menu()
	if game_ui and not start_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_inv(on: bool, a: String) -> void:
	ctl.map[a].inv = on
	ctl.save_cfg()

func _on_mode(i: int) -> void:
	ctl.col_abs = (i == 0)
	ctl.save_cfg()

func _on_dz(v: float) -> void:
	_dead_zone.text = "%d%%" % roundi(v * 100.0)
	ctl.dead = v
	ctl.save_cfg()

func _refresh_lobby() -> void:
	if not net_status:
		return
	var focus := get_viewport().gui_get_focus_owner()
	var solo: bool = game.net.is_solo()
	obs_btn.visible = solo
	resp_btn.visible = not game.net.is_client()
	# Сначала выходим из текущего сеанса. Повторное нажатие не должно отключать напарника.
	for button in [_host_btn, _join_btn, _leave_btn]:
		button.disabled = solo if button == _leave_btn else not solo
		button.focus_mode = Control.FOCUS_NONE if button.disabled else Control.FOCUS_ALL
	for field in [ip_edit, port_edit]:
		field.editable = solo
		field.focus_mode = Control.FOCUS_ALL if solo else Control.FOCUS_NONE
	ip_edit.visible = solo or game.net.is_client()
	_address.visible = ip_edit.visible
	# У только что нажатой кнопки мог исчезнуть фокус. Повторный Enter
	# безопасно закрывает настройки и не отключает напарника.
	if menu.is_visible_in_tree() and focus and not focus.has_focus():
		menu.close.grab_focus()
	if not solo:
		port_edit.text = str(game.net.session_port)
		if game.net.is_client():
			ip_edit.text = game.net.session_ip

func _on_net_host() -> void:
	if game == null or game.net == null or not game.net.is_solo():
		return
	# хост сохраняет своё текущее место: пилот остаётся пилотом, стрелок — стрелком
	var seat: int = Roles.Seat.GUNNER if game.seat == 1 else Roles.Seat.PILOT
	var port := _lobby.port(port_edit, net_status)
	if port:
		game.net.host_game(port, seat)

func _on_net_join() -> void:
	if game == null or game.net == null or not game.net.is_solo():
		return
	var address := _lobby.address(ip_edit, net_status)
	if main_ref != null and not address.is_empty():
		var port := _lobby.port(port_edit, net_status)
		if port:
			main_ref.join_coop(address, port)

func _on_net_leave() -> void:
	_lobby.clear()
	if game == null or game.net == null:
		return
	if main_ref != null and game.net.is_client():
		main_ref.leave_coop()
	else:
		game.net.leave()

# Живая карта войны (шаг 5): данные пушит main.gd каждый кадр открытого меню F1 —
# только хост кампании; всем остальным map.gd рисует сообщение о недоступности.
func build_map_overlay() -> void:
	map_overlay = Control.new()
	map_overlay.theme = menu.theme
	map_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_overlay.visible = false
	add_child(map_overlay)
	var bg := ColorRect.new()
	bg.color = Color("081522bc")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_overlay.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_overlay.add_child(cc)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Landing.frame(20, 14))
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	strat_map = StratMap.new()
	v.add_child(strat_map.with_title(lbl("Карта войны", 24)))
	map_info = lbl("", 13)
	map_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_info.custom_minimum_size = Vector2(900, 0)
	v.add_child(map_info)
	# На 720 строках оставляем место под сводку в две строки и все кнопки.
	panel.custom_minimum_size.y = 682
	strat_map.custom_minimum_size = Vector2(940, 432)
	strat_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(strat_map)
	sur_btn = Button.new()
	sur_btn.text = "Объявить капитуляцию"
	sur_btn.custom_minimum_size.x = 460
	sur_btn.pressed.connect(_on_surrender)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	v.add_child(actions)
	sur_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(sur_btn)
	plan_btn = Button.new()
	plan_btn.text = "Вернуться в планирование (перегон на базу)"
	plan_btn.custom_minimum_size.x = 460
	plan_btn.pressed.connect(_on_plan_return)
	plan_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(plan_btn)
	_map_close = Button.new()
	_map_close.text = "Закрыть карту"
	_map_close.pressed.connect(toggle_map)
	v.add_child(_map_close)

func toggle_map() -> void:
	if map_overlay != null:
		map_overlay.visible = not map_overlay.visible
		if map_overlay.visible and log_overlay != null:
			log_overlay.visible = false
		_sur_arm = false
		_plan_arm = false
		if sur_btn != null:
			sur_btn.text = "Объявить капитуляцию"
		if plan_btn != null:
			plan_btn.text = "Вернуться в планирование (перегон на базу)"
		strat_map.queue_redraw()
		_focus_page(map_overlay, _map_entry, _map_close)

# Капитуляция (этап 6 плана §9): добровольное поражение с подтверждением вторым
# нажатием; войну заканчивает campaign.gd (surrender), вызов уходит в main.gd
func _on_surrender() -> void:
	if main_ref == null:
		return
	if not _sur_arm:
		_sur_arm = true
		sur_btn.text = "Сдать войну? Нажми ещё раз"
		return
	_sur_arm = false
	sur_btn.text = "Объявить капитуляцию"
	main_ref.campaign_surrender()

# Возврат в планирование (этап 7): перегон на базу с подтверждением вторым
# нажатием; проверку «не под огнём» и сам перегон делает main.gd/campaign.gd
func _on_plan_return() -> void:
	if main_ref == null:
		return
	if not _plan_arm:
		_plan_arm = true
		plan_btn.text = "Перегнать вертолёт на базу? Нажми ещё раз"
		return
	_plan_arm = false
	plan_btn.text = "Вернуться в планирование (перегон на базу)"
	main_ref.campaign_return_to_planning()

# Журнал войны (шаг 6): живой текст из campaign.state, пушит main.gd (только хост кампании)
func build_log_overlay() -> void:
	log_overlay = Control.new()
	log_overlay.theme = menu.theme
	log_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.visible = false
	add_child(log_overlay)
	var bg := ColorRect.new()
	bg.color = Color("081522bc")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	log_overlay.add_child(cc)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Landing.frame(20, 14))
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	v.add_child(_log_sides.with_title(lbl("Журнал войны", 24)))
	var sc := ScrollContainer.new()
	_journal = sc
	sc.custom_minimum_size = Vector2(940, 540)
	v.add_child(sc)
	log_box = lbl("", 14)
	log_box.add_theme_constant_override("line_spacing", 5)
	log_box.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_box.custom_minimum_size = Vector2(900, 0)
	sc.add_child(log_box)
	_log_close = Button.new()
	_log_close.text = "Закрыть журнал"
	_log_close.pressed.connect(toggle_log)
	v.add_child(_log_close)

func toggle_log() -> void:
	if log_overlay != null:
		log_overlay.visible = not log_overlay.visible
		if log_overlay.visible and map_overlay != null:
			map_overlay.visible = false
		_focus_page(log_overlay, _log_entry, _log_close)

# Tab не должен переходить к перекрытым настройкам под картой или журналом.
func _focus_page(page: Control, entry: Button, back: Button) -> void:
	if not menu_open:
		return
	center.visible = not page.visible
	if page.visible:
		back.grab_focus()
	else:
		entry.grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if not menu_open or not event is InputEventKey or not event.pressed:
		return
	# На вложенной странице Esc действует как её кнопка «Закрыть».
	# На самих настройках и для F1 оставляем обычный выход из меню.
	if not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		if log_overlay.visible:
			toggle_log()
		elif map_overlay.visible:
			toggle_map()
		else:
			return
		get_viewport().set_input_as_handled()
	elif log_overlay.visible and preload("res://menu_navigation.gd").scroll_page(_journal, event.keycode):
		get_viewport().set_input_as_handled()

func set_log_data(text: String, state := {}) -> void:
	if log_overlay != null and log_overlay.visible and log_box != null:
		_log_sides.set_campaign(state)
		log_box.text = text

func set_map_data(st: Dictionary, info: String, hc := false, spotted := [], live := [], can_plan_ret := false) -> void:
	if map_overlay != null and map_overlay.visible:
		strat_map.set_state(st, info, hc, spotted, live)
		map_info.text = info
		if sur_btn != null:
			var over = st.get("over", {})
			var war_goes: bool = st.has("regiments") and not (over is Dictionary and not (over as Dictionary).is_empty())
			# капитуляция и возврат — только хост кампании; у клиента карта от хоста (этап 12)
			var host_of_war: bool = game == null or game.net == null or not game.net.is_client()
			sur_btn.visible = war_goes and host_of_war
			# возврат в планирование (этап 7): только пока война идёт и вертолёт
			# на своей территории вне огня (can_plan считает main.gd)
			if plan_btn != null:
				plan_btn.visible = war_goes and can_plan_ret and host_of_war

func toggle_menu() -> void:
	_lobby.clear()
	menu_open = not menu_open
	center.visible = menu_open
	if map_overlay != null:
		map_overlay.visible = false
	if log_overlay != null:
		log_overlay.visible = false
	ctl.binding = ""
	_refresh_lobby()
	if menu_open:
		menu.scroll.scroll_vertical = 0
		menu.close.grab_focus()
		mode_opt.select(0 if ctl.col_abs else 1)
		dz_slider.set_value_no_signal(ctl.dead)
		_dead_zone.text = "%d%%" % roundi(ctl.dead * 100.0)
		for a in Ctl.ORDER:
			inv_boxes[a].set_pressed_no_signal(ctl.map[a].inv)

func draw_reticle() -> void:
	if crash_msg != "" or not reticle_visible or seat != 0 or _glass_clip.size() < 3:
		return

	# Оранжевая марка баллистического вычислителя.
	# Размеры заданы в экранных пикселях и не меняются при зуме.
	if ball_vis:
		draw_set_transform_matrix(Transform2D.IDENTITY)

		var bc := Color(1.0, 0.85, 0.2, 0.9)
		var k := _hud_zoom()
		var gap := 5.0 * k
		var arm_h := 21.0 * k
		var arm_v := 21.0 * k
		var lw := 2.0 * k
		var dot_r := 1.5 * k      # радиус точки, растёт при зуме вместе с прицелом

		var lines: Array = [
			[Vector2(-gap, 0), Vector2(-arm_h, 0)],
			[Vector2(gap, 0), Vector2(arm_h, 0)],
			[Vector2(0, -gap), Vector2(0, -arm_v)],
			[Vector2(0, gap), Vector2(0, arm_v)]
		]

		for line_data in lines:
			var a: Vector2 = ball_pos + line_data[0]
			var b: Vector2 = ball_pos + line_data[1]
			var clip: Vector2 = _clip01(a, b)
			if clip.x <= clip.y:
				var delta: Vector2 = b - a
				draw_line(a + delta * clip.x, a + delta * clip.y, bc, lw)

		# Центральная точка: круг, виден только пока целиком лежит на стекле
		# (проверка тем же _clip01 по горизонтали и вертикали).
		var ch: Vector2 = _clip01(ball_pos + Vector2(-dot_r, 0), ball_pos + Vector2(dot_r, 0))
		var cv: Vector2 = _clip01(ball_pos + Vector2(0, -dot_r), ball_pos + Vector2(0, dot_r))
		if ch.x <= 0.001 and ch.y >= 0.999 and cv.x <= 0.001 and cv.y >= 0.999:
			draw_circle(ball_pos, dot_r, bc)

				# Шкала дальности: тонкая дуга 0…4000 м, деления внутрь, стрелка-маркер текущей дальности.
				# Шкала дальности: тонкая дуга, деления внутрь, маленькая скруглённая стрелка-маркер.
		if rng_valid:
			var R := 30.0 * k
			var a0 := -PI * 0.5
			var span := deg_to_rad(110.0)
			var max_rng := 4000.0
			var frac := clampf(rng_dist / max_rng, 0.0, 1.0)
			var sw := lw * 0.5                   # тонкая линия для дуги и делений
			_arc_clipped(ball_pos, R, a0, a0 + span, bc, sw, 24)

			for i in 9:
				var ang_t := a0 + span * float(i) / 8.0
				var dv_t := Vector2(cos(ang_t), sin(ang_t))
				var p1 := ball_pos + dv_t * R
				var p2 := ball_pos + dv_t * (R - 3.0 * k)
				var tc: Vector2 = _clip01(p1, p2)
				if tc.x <= tc.y:
					draw_line(p1.lerp(p2, tc.x), p1.lerp(p2, tc.y), bc, sw)

			# равносторонний треугольник: сторона 5·k, высота ≈ 4.33·k
			var ang_m := a0 + span * frac
			var dv_m := Vector2(cos(ang_m), sin(ang_m))
			var side_m := dv_m.orthogonal()
			var tip_m := ball_pos + dv_m * (R - 1.0 * k)
			var base_m := tip_m - dv_m * (4.33 * k)
			var tri := _rounded_poly(PackedVector2Array([
				tip_m,
				base_m + side_m * 2.5 * k,
				base_m - side_m * 2.5 * k
			]), 1.0 * k)
			var tri_ok := true
			for tp in tri:
				if not Geometry2D.is_point_in_polygon(tp, _glass_clip):
					tri_ok = false
					break
			if tri_ok and tri.size() >= 3 and not Geometry2D.triangulate_polygon(tri).is_empty():
				draw_colored_polygon(tri, bc)

	# Марка за пределами стекла просто уходит за границу (обрезается контуром) —
	# стрелку-указатель направления не рисуем: при повороте головы параллакс
	# двигал бы её хаотично.

	# Зелёная марка стрелка на ИЛС пилота — рисуется один раз.
	if pilot_gun_vis:
		var pc := Color(0.45, 1.0, 0.5, 0.9)
		if Geometry2D.is_point_in_polygon(pilot_gun_pos, _glass_clip):
			draw_line(pilot_gun_pos + Vector2(-16, 0), pilot_gun_pos + Vector2(-5, 0), pc, 2.0)
			draw_line(pilot_gun_pos + Vector2(5, 0), pilot_gun_pos + Vector2(16, 0), pc, 2.0)
			draw_line(pilot_gun_pos + Vector2(0, -16), pilot_gun_pos + Vector2(0, -5), pc, 2.0)
			draw_line(pilot_gun_pos + Vector2(0, 5), pilot_gun_pos + Vector2(0, 16), pc, 2.0)

# Дуга из отрезков, каждый обрезается стеклом тем же _clip01, что и перекрестие.
func _arc_clipped(c: Vector2, r: float, a0: float, a1: float, col: Color, w: float, steps: int) -> void:
	var prev := c + Vector2(cos(a0), sin(a0)) * r
	for i in range(1, steps + 1):
		var ang := lerpf(a0, a1, float(i) / float(steps))
		var cur := c + Vector2(cos(ang), sin(ang)) * r
		var clip: Vector2 = _clip01(prev, cur)
		if clip.x <= clip.y:
			draw_line(prev.lerp(cur, clip.x), prev.lerp(cur, clip.y), col, w)
		prev = cur

# Выпуклый многоугольник со скруглёнными углами (радиус r).
func _rounded_poly(pts: PackedVector2Array, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var v := pts[i]
		var to_prev := (pts[(i - 1 + n) % n] - v).normalized()
		var to_next := (pts[(i + 1) % n] - v).normalized()
		var p_in := v + to_prev * r
		var p_out := v + to_next * r
		for s in 5:
			var t := float(s) / 4.0
			out.append(p_in.lerp(v, t).lerp(v.lerp(p_out, t), t))   # квадратичная кривая Безье
	return out

func _process(_d: float) -> void:
	var in_sight: bool = seat == 1 and gun_cam
	# в главном меню внутриигрового интерфейса нет: только menu.gd поверх мира
	thermal_rect.visible = (thermal or in_sight) and game_ui
	# ---- ДОБАВЛЕНО: включение/выключение маркеров юнитов, повтор — для юнитов, появившихся при ТПВ
	if thermal != _heat_on:
		_heat_on = thermal
		_heat_t = 0.0
		_apply_heat(thermal)
	elif thermal:
		_heat_t += _d
		if _heat_t > 0.2:       # подхватить юниты/трассеры/ПТУР, появившиеся при включённом ТПВ
			_heat_t = 0.0
			_apply_heat(true)
	if sight_mat != null:
		sight_mat.set_shader_parameter("mode", 0 if not thermal else (2 if thermal_black else 1))
		sight_mat.set_shader_parameter("zoom", 80.0 / maxf(fov, 1.0))
	_sheet.visible = _show_sheet()
	if _sheet.visible:
		_sheet.queue_redraw()
	adi.visible = show_panel and game_ui
	adi.pitch = pitch
	adi.roll = roll
	if menu_open:
		ctl.update_bind()
		dev_btn.text = tr("Устройство: ") + ctl.device_name() + tr("  (нажми, чтобы сменить)")
		var missing: bool = ctl.device() < 0
		_monitor.visible = not missing
		_bind_hint.visible = not missing
		for a in Ctl.ORDER:
			if missing and bind_btns[a].has_focus():
				dev_btn.grab_focus()
			bind_btns[a].disabled = missing
			bind_btns[a].focus_mode = Control.FOCUS_NONE if missing else Control.FOCUS_ALL
			bind_btns[a].text = tr("Двигайте ось…") if ctl.binding == a else tr("Назначить (ось %d)") % ctl.map[a].axis
		if net_status != null and game != null and game.net != null and not _lobby.problem:
			net_status.text = game.net.status_text()
			if game.net.ping_ms >= 0:
				net_status.text += tr("  ·  пинг %d мс") % game.net.ping_ms
	_update_glass_cache()
	queue_redraw()

# Коллимированный HUD: при сужении поля зрения символы растут вместе со стеклом,
# сохраняя угловой размер. 80° — опорное (начальное) поле зрения.
func _hud_zoom() -> float:
	return tan(deg_to_rad(40.0)) / maxf(tan(deg_to_rad(fov) * 0.5), 0.001)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_B and seat == 1 and thermal:
		thermal_black = not thermal_black

func _draw() -> void:
	# главное меню: никаких внутриигровых приборов — menu.gd рисует всё сам
	if not game_ui:
		return
	var vp_size := get_viewport_rect().size
	# ---- ИЗМЕНЕНО: блок draw_circle по heat_spots удалён — юниты теперь подсвечивает шейдер
	draw_reticle()
	var x0 := vp_size.x * 0.5 - 230.0
	var y0 := vp_size.y - 150.0

	if show_panel:
		draw_rect(Rect2(x0, y0, 460, 140), Color("0d1c28f1"))
		draw_rect(Rect2(x0, y0, 460, 140), Color("59758a"), false, 1.4)
		draw_rect(Rect2(x0 + 9, y0 + 9, 122, 122), Color("789cb4"), false, 1.0)
		draw_line(Vector2(x0 + 359, y0 + 10), Vector2(x0 + 359, y0 + 116), Color("3c586c"))
		adi.position = Vector2(x0 + 10, y0 + 10)
		var rows := [["Скорость, км/ч", str(int(speed))], ["Высота, м", str(int(alt))], ["Верт. скорость, м/с", "%.1f" % vs], ["Курс, °", str(int(hdg))]]
		for i in 4:
			var y := y0 + 31.0 + i * 30.0
			if i > 0:
				draw_line(Vector2(x0 + 144, y - 22), Vector2(x0 + 344, y - 22), Color("30485a"))
			draw_string(font, Vector2(x0 + 144, y), tr(rows[i][0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Landing.FAINT)
			draw_string(font, Vector2(x0 + 144, y), rows[i][1], HORIZONTAL_ALIGNMENT_RIGHT, 200, 22, Landing.GOLD)
		draw_rect(Rect2(x0 + 399, y0 + 14, 18, 100), Color("6794ae"), false, 2.0)
		draw_rect(Rect2(x0 + 399, y0 + 114 - col * 100.0, 18, col * 100.0), Landing.GOLD)
		draw_line(Vector2(x0 + 394, y0 + 65), Vector2(x0 + 422, y0 + 65), Color.WHITE, 2.0)
		draw_string(font, Vector2(x0 + 352, y0 + 134), tr("шаг") + " %d%%" % int(col * 100.0), HORIZONTAL_ALIGNMENT_CENTER, 112, 13, Landing.GOLD)
		# панель живучести узлов (двигатели, ротор, хвост, турель) — рядом с основной
		if dmg != null and not dmg.intact():
			var bx := x0 + 470.0
			draw_rect(Rect2(bx, y0, 150, 140), Color(0.06, 0.075, 0.055, 0.85))
			draw_rect(Rect2(bx, y0, 150, 140), Color("3b4632"), false, 2.0)
			draw_string(font, Vector2(bx + 10, y0 + 22), "ЖИВУЧЕСТЬ УЗЛОВ", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("b79a4a"))
			for i in dmg.cond.size():
				var c: float = dmg.cond[i]
				var y: float = y0 + 44.0 + i * 20.0
				var pc := AMBER if c > 0.5 else (Color("ff9a6a") if c > Damage.JAM_THRESHOLD else Color("ff7a5c"))
				draw_string(font, Vector2(bx + 10, y), Damage.PART_NAMES[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("b79a4a"))
				draw_rect(Rect2(bx + 82, y - 9.0, 58, 9), Color("6b7a45"), false, 1.0)
				if c > 0.0:
					draw_rect(Rect2(bx + 82, y - 9.0, 58.0 * c, 9), pc)

	# плашка отказов — видна и при скрытой панели (F4)
	if dmg != null and not dmg.intact():
		var ft: String = dmg.failed_text()
		if ft != "":
			draw_string(font, Vector2(0, y0 - 12.0), tr("ОТКАЗ: ") + ft, HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color("ff7a5c"))

	if head_info != "":
		draw_string(font, Vector2(12, 84), head_info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("9fe0ff"))
	if ctl.device() < 0:
		var keyboard := tr("Джойстик не найден — работает клавиатура")
		var width := font.get_string_size(keyboard, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_style_box(_badge, Rect2(8, 6, width + 20, 26))
		draw_string(font, Vector2(18, 24), keyboard, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Landing.WHITE)

	if free_look:
		draw_string(font, Vector2(0, 66), tr("СВОБОДНЫЙ ОБЗОР"), HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color("9fe0ff"))
	if time_k > 1.5:
		draw_string(font, Vector2(0, 88), tr("УСКОРЕНИЕ ВРЕМЕНИ ×2 (R)"), HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color("ffd06a"))
	# Счёт и связь должны читаться и на фоне облаков.
	var online: bool = game != null and game.net != null and not game.net.is_solo()
	var score_width := 226 if online else 178
	draw_style_box(_badge, Rect2(vp_size.x - score_width - 8, 6, score_width, 66 if online else 46))
	draw_string(font, Vector2(vp_size.x - 226, 26), tr("Цели: %d / %d") % [tgt_alive, tgt_total], HORIZONTAL_ALIGNMENT_RIGHT, 208, 18, Landing.GOLD)
	if online:
		draw_string(font, Vector2(vp_size.x - 226, 44), tr("Сбито: пилот %d · стрелок %d") % [kills[0], kills[1]], HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, Landing.WHITE)
	else:
		draw_string(font, Vector2(vp_size.x - 226, 44), tr("Сбито: %d") % (int(kills[0]) + int(kills[1])), HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, Landing.WHITE)
	if online:
		var pms: int = game.net.ping_ms
		if pms >= 0:
			var pc := Color("6dd06a") if pms < 80 else (Color("ffd06a") if pms < 200 else Color("ff7a5c"))
			draw_string(font, Vector2(vp_size.x - 226, 64), tr("Пинг: %d мс") % pms, HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, pc)
		else:
			draw_string(font, Vector2(vp_size.x - 226, 64), tr("Пинг: …"), HORIZONTAL_ALIGNMENT_RIGHT, 208, 14, Landing.FAINT)


	# киллфид (новейшие сверху): только убийства игроками, записи гаснут и исчезают
	var ly := 104.0
	var shown := 0
	for i in range(kill_log.size() - 1, -1, -1):
		if shown >= 6:
			break
		var e: Dictionary = kill_log[i]
		var age: float = maxf(0.0, clock - float(e["t"]))
		if age >= KILL_LOG_LIFE:
			continue
		var a: float = clampf(1.0 - maxf(0.0, age - (KILL_LOG_LIFE - 2.0)) / 2.0, 0.0, 1.0)
		var who := "—"
		if int(e["killer"]) == 0:
			who = tr("пилот")
		elif int(e["killer"]) == 1:
			who = tr("стрелок")
		draw_string(font, Vector2(12, ly), tr("%s уничтожен · %s") % [e["kind"], who], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.75, 0.5, a))
		ly += 18.0
		shown += 1

	if seat == 1 and gun_cam:
		_draw_gunner_sight(vp_size)

	# --- БЛОК АВАРИИ ---
	if crash_msg != "":
		draw_rect(Rect2(Vector2.ZERO, vp_size), Color(0.16, 0.03, 0.02, 0.8))
		draw_string(font, Vector2(0, vp_size.y * 0.5 - 20), tr("Авария"), HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 42, Color("ff7a5c"))
		draw_string(font, Vector2(0, vp_size.y * 0.5 + 20), crash_msg, HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 18, Color.WHITE)
		draw_string(font, Vector2(0, vp_size.y * 0.5 + 54), tr("Респавн — меню (F1) или кнопка 1 на джойстике"), HORIZONTAL_ALIGNMENT_CENTER, vp_size.x, 16, Color(0.9, 0.85, 0.7))

func _show_sheet() -> bool:
	return game_ui and map_open and not menu_open and crash_msg.is_empty()

func _chart_rect(vp: Vector2) -> Rect2:
	# На экране должны помещаться заголовок карты, полётные данные и сообщения.
	var top := 88.0 if vp.x - vp.y < 500.0 else 55.0
	if free_look:
		top = 122.0
	if time_k > 1.5 or not head_info.is_empty():
		top = 144.0
	var bottom := vp.y - (168.0 if show_panel else 18.0)
	if dmg != null and not dmg.intact():
		bottom = vp.y - 198.0
	var ms := floorf(minf(minf(vp.x, vp.y) * 0.78, bottom - top))
	var y := clampf((vp.y - ms) * 0.5, top, bottom - ms)
	return Rect2(floorf((vp.x - ms) * 0.5), floorf(y), ms, ms)

func _draw_map() -> void:
	var bounds := _chart_rect(_sheet.size)
	var ms := bounds.size.x
	var mc := bounds.get_center()
	var sc := ms / float(Terrain.SIZE)
	if _region.project(bounds, sc):
		_sheet.draw_rect(bounds.grow(2.0), Color("7090a7"), false, 4.0)
		_sheet.draw_rect(bounds.grow(5.5), Color("0d1c28"), false, 5.0)
	else:
		_sheet.draw_rect(Rect2(mc - Vector2(ms, ms) * 0.5 - Vector2(8, 8), Vector2(ms, ms) + Vector2(16, 16)), Color(0.08, 0.16, 0.24, 0.88))
		_sheet.draw_circle(mc, Terrain.SEA_END * sc, Color(0.1, 0.22, 0.32, 0.95))
		_sheet.draw_circle(mc, Terrain.SEA_START * sc, Color(0.22, 0.3, 0.16, 0.95))
		for shore in Terrain.lake_shores():
			var lp := PackedVector2Array()
			for p in shore:
				lp.append(mc + p * sc)
			if lp.size() >= 2:
				_sheet.draw_colored_polygon(lp, Color(0.1, 0.22, 0.32, 0.9))
	for pts in road_lines:
		var pp := PackedVector2Array()
		for p in pts:
			pp.append(mc + p * sc)
		if pp.size() >= 2:
			_sheet.draw_polyline(pp, Color(0.5, 0.47, 0.4, 0.9), 1.5)
	for u in units:
		var up: Vector2 = mc + Vector2(u["p"]) * sc
		if not u["alive"]:
			continue
		# объекты: депо/заводы — квадраты с полосой HP; остальная техника — точки
		var kind: String = str(u.get("kind", ""))
		if kind == "depot" or kind == "factory":
			var sz := 6.0 if kind == "depot" else 8.0
			var oc := Color(0.1, 0.1, 0.12) if u["friend"] else Color(0.2, 0.9, 0.25)
			_sheet.draw_rect(Rect2(up - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), oc, false, 1.5)
			_sheet.draw_rect(Rect2(up - Vector2(sz * 0.5, sz * 0.5 + 4.0), Vector2(sz * clampf(float(u.get("hp", 0.0)), 0.0, 1.0), 2.0)), oc)
			continue
		_sheet.draw_circle(up, 3.0, Color(0.1, 0.1, 0.12) if u["friend"] else Color(0.2, 0.9, 0.25))
	# авиабазы подскока (перезарядка и ремонт) и база
	for ab: Vector2 in Terrain.AIRBASES:
		var ap := mc + ab * sc
		_sheet.draw_circle(ap, 5.0, Color(1.0, 0.8, 0.3, 0.25))
		_sheet.draw_circle(ap, 5.0, Color(1.0, 0.8, 0.3), false, 1.5)
		_sheet.draw_string(font, ap + Vector2(8, 4), tr("АВ"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.8, 0.3))
	var bp2 := mc + Terrain.BASE * sc
	_sheet.draw_rect(Rect2(bp2 - Vector2(5, 5), Vector2(10, 10)), Color(1.0, 0.85, 0.2), false, 2.0)
	_sheet.draw_string(font, bp2 + Vector2(8, 4), tr("БАЗА"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.85, 0.2))
	if seat == 2:
		_sheet.draw_circle(mc + obs_pos * sc, 3.5, Color.WHITE)
	else:
		var hp2 := mc + heli_pos * sc
		var ang := atan2(heli_fwd.y, heli_fwd.x)
		_sheet.draw_set_transform(hp2, ang, Vector2.ONE)
		_sheet.draw_colored_polygon(PackedVector2Array([Vector2(9, 0), Vector2(-6, 6), Vector2(-6, -6)]), Color(1.0, 0.85, 0.2))
		_sheet.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_sheet.draw_style_box(_badge, Rect2(bounds.position - Vector2(8, 45), Vector2(ms + 16, 36)))
	_sheet.draw_string(font, bounds.position + Vector2(6, -22), tr("КАРТА · M — закрыть"), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.85, 0.92, 1.0))


var _glass_ctr := Vector2.ZERO
var _glass_clip := PackedVector2Array()

# Неаллоцирующая обрезка: возвращает (t0, t1), t0 > t1 — невидим.
func _clip01(a: Vector2, b: Vector2) -> Vector2:
	var n := _glass_clip.size()
	var t0 := 0.0
	var t1 := 1.0
	var dd := b - a
	for i in n:
		var v0 := _glass_clip[i]
		var e := _glass_clip[(i + 1) % n] - v0
		var nn := Vector2(e.y, -e.x)
		if (_glass_ctr - v0).dot(nn) < 0.0:
			nn = -nn
		var den := dd.dot(nn)
		if absf(den) < 1e-6:
			if (v0 - a).dot(nn) > 0.0:
				return Vector2(1.0, 0.0)
			continue
		var tt := (v0 - a).dot(nn) / den
		if den > 0.0:
			t0 = maxf(t0, tt)
		else:
			t1 = minf(t1, tt)
	return Vector2(t0, t1)

func _update_glass_cache() -> void:
	if glass_poly.size() < 3:
		return
	_glass_ctr = Vector2.ZERO
	for p in glass_poly:
		_glass_ctr += p
	_glass_ctr /= float(glass_poly.size())
	_glass_clip = glass_poly.duplicate()

# ---------- Прицел стрелка Ми-35М ----------

func _sight_color() -> Color:
	if thermal:
		return Color(0.05, 0.05, 0.05, 0.95) if thermal_black else Color(0.95, 1.0, 0.95, 0.95)
	return Color(0.35, 1.0, 0.4, 0.92)

# Текст с контрастной тенью, чтобы читался на любом фоне
func _stxt(pos: Vector2, s: String, al: int, w: float, sz: int, col: Color) -> void:
	var sh := Color(1, 1, 1, 0.5) if (thermal and thermal_black) else Color(0, 0, 0, 0.75)
	draw_string(font, pos + Vector2(1, 1), s, al, w, sz, sh)
	draw_string(font, pos, s, al, w, sz, col)

# ---- ДОБАВЛЕНО: пределы наводки по азимуту и тип снаряда ----

# Верхний предел возвышения зависит от азимута (копия Weapons.gun_pitch_max)
func _gun_up_limit_deg() -> float:
	var a := absf(gun_yaw)
	var up: float = Weapons.GUN_PITCH_UP
	if a > Weapons.GUN_YAW_FLAT:
		var slope: float = (Weapons.GUN_PITCH_AT_YAW_LIM - Weapons.GUN_PITCH_UP) / (Weapons.GUN_YAW_LIM - Weapons.GUN_YAW_FLAT)
		up = clampf(Weapons.GUN_PITCH_UP + (a - Weapons.GUN_YAW_FLAT) * slope, Weapons.GUN_PITCH_AT_YAW_LIM, Weapons.GUN_PITCH_UP)
	return rad_to_deg(up)

func _shell_name() -> String:
	if shell >= 0 and shell < Weapons.SHELL_NAMES.size():
		return Weapons.SHELL_NAMES[shell]
	return ""

# ВАЖНО: подставьте свою константу ПТУР из weapons.gd
func _is_atgm() -> bool:
	return shell == Weapons.SHELL_ATGM

# Пуск разрешён: дальность измерена, есть боезапас, цель в допустимой дальности.
# gun_limited не учитываем: наводка сама упирается в пределы, и пуск там не запрещён.
func _fire_ready() -> bool:
	if not rng_valid:
		return false
	if _is_atgm():
		return atgm > 0 and rng_dist <= 4500.0
	return gun_ammo > 0 and rng_dist <= 4000.0

# ---- ИЗМЕНЕНО: ось шкалы теперь тоже обрезается по mn/mx, а не идёт до края
func _draw_h_tape(cx: float, y: float, deg: float, col: Color, w: float, mn := -1e9, mx := 1e9) -> void:
	var ppd := 7.0
	var half := w * 0.5
	var x0 := clampf(cx + (mn - deg) * ppd, cx - half, cx + half)
	var x1 := clampf(cx + (mx - deg) * ppd, cx - half, cx + half)
	if x0 < x1:
		draw_line(Vector2(x0, y), Vector2(x1, y), col, 1.0)
	var d := int(floor((deg - half / ppd) / 5.0)) * 5
	while float(d) <= deg + half / ppd:
		var x := cx + (float(d) - deg) * ppd
		if x >= cx - half and x <= cx + half and float(d) >= mn and float(d) <= mx:
			var major := d % 10 == 0
			draw_line(Vector2(x, y), Vector2(x, y + (10.0 if major else 5.0)), col, 1.0)
			if major:
				_stxt(Vector2(x - 20, y + 24), "%d" % d, HORIZONTAL_ALIGNMENT_CENTER, 40, 12, col)
		d += 5
	# неподвижный указатель
	draw_colored_polygon(PackedVector2Array([Vector2(cx, y - 1), Vector2(cx - 5, y - 10), Vector2(cx + 5, y - 10)]), col)

# ---- ИЗМЕНЕНО: то же для вертикальной шкалы
func _draw_v_tape(x: float, cy: float, deg: float, col: Color, h: float, mn := -1e9, mx := 1e9) -> void:
	var ppd := 7.0
	var half := h * 0.5
	var y0 := clampf(cy + (mn - deg) * ppd, cy - half, cy + half)
	var y1 := clampf(cy + (mx - deg) * ppd, cy - half, cy + half)
	if y0 < y1:
		draw_line(Vector2(x, y0), Vector2(x, y1), col, 1.0)
	var d := int(floor((deg - half / ppd) / 5.0)) * 5
	while float(d) <= deg + half / ppd:
		var y := cy + (float(d) - deg) * ppd
		if y >= cy - half and y <= cy + half and float(d) >= mn and float(d) <= mx:
			var major := d % 10 == 0
			draw_line(Vector2(x, y), Vector2(x + (10.0 if major else 5.0), y), col, 1.0)
			if major:
				_stxt(Vector2(x + 14, y + 4), "%d" % d, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		d += 5
	draw_colored_polygon(PackedVector2Array([Vector2(x - 1, cy), Vector2(x - 10, cy - 5), Vector2(x - 10, cy + 5)]), col)

func _draw_gunner_sight(vp: Vector2) -> void:
	var c := _sight_color()
	var sc := vp * 0.5
	var ppr := vp.y / maxf(deg_to_rad(fov), 0.001)   # пикселей на радиан при текущем зуме

	# --- Центральная марка: перекрестие с ПУСТЫМ центром ---
	var gap := 14.0
	var arm := 120.0
	for sgn in [-1.0, 1.0]:
		draw_line(sc + Vector2(gap * sgn, 0), sc + Vector2(arm * sgn, 0), c, 1.5)
		draw_line(sc + Vector2(0, gap * sgn), sc + Vector2(0, arm * sgn), c, 1.5)

	# угловая шкала в мрад по осям перекрестия; шаг подбирается под текущий зум
	var step := 0.005
	while step * ppr < 28.0:
		step *= 2.0
	for k in range(1, 60):
		var off := float(k) * step * ppr
		if off > arm:
			break
		if off < gap + 6.0:
			continue
		var big := k % 2 == 0
		var tl := 6.0 if big else 3.5
		for sgn in [-1.0, 1.0]:
			draw_line(sc + Vector2(off * sgn, -tl), sc + Vector2(off * sgn, tl), c, 1.0)
			draw_line(sc + Vector2(-tl, off * sgn), sc + Vector2(tl, off * sgn), c, 1.0)
		if big:
			_stxt(sc + Vector2(off - 12.0, 20.0), "%d" % int(round(float(k) * step * 1000.0)), HORIZONTAL_ALIGNMENT_CENTER, 24, 11, c)

	# скобки зоны лазерного дальномера
	var bh := 44.0
	var bl := 12.0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var cr := sc + Vector2(bh * sx, bh * sy)
			draw_line(cr, cr - Vector2(bl * sx, 0), c, 1.5)
			draw_line(cr, cr - Vector2(0, bl * sy), c, 1.5)

	# баллистическая марка пушки (вверх — поправка на падение)
	if ball_vis:
		var bc := Color(1.0, 0.85, 0.2, 0.9) if not (thermal and thermal_black) else c
		draw_arc(ball_pos, 5.0, 0.0, TAU, 20, bc, 1.5)
		draw_line(ball_pos + Vector2(-11, 0), ball_pos + Vector2(-6, 0), bc, 1.5)
		draw_line(ball_pos + Vector2(6, 0), ball_pos + Vector2(11, 0), bc, 1.5)

	# --- ИЗМЕНЕНО: жёстко 92° по азимуту и 22° вверх
	var az := -rad_to_deg(gun_yaw)
	var dep := -rad_to_deg(gun_pitch)
	var yaw_lim := 92.0
	var up_lim := 22.0
	var down_lim := -rad_to_deg(Weapons.GUN_PITCH_MIN)
	_draw_h_tape(sc.x, 36.0, az, c, 460.0, -yaw_lim, yaw_lim)
	_stxt(Vector2(0, 78), "АЗ %+.1f°" % az, HORIZONTAL_ALIGNMENT_CENTER, vp.x, 14, c)
	_draw_v_tape(56.0, sc.y, dep, c, 360.0, -up_lim, down_lim)
	_stxt(Vector2(30, sc.y - 190.0), "УГОЛ %.1f° ↓" % dep, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, c)

	# режим камеры и кратность — справа сверху
	var mode_txt := "ТВ"
	if thermal:
		mode_txt = "ТПВ ЧГ" if thermal_black else "ТПВ БГ"
	_stxt(Vector2(vp.x - 260, 40), mode_txt, HORIZONTAL_ALIGNMENT_RIGHT, 240, 18, c)
	_stxt(Vector2(vp.x - 260, 62), "x%.1f" % (80.0 / maxf(fov, 1.0)), HORIZONTAL_ALIGNMENT_RIGHT, 240, 14, c)

	# --- Нижняя строка: дальность · оружие · ПР ---
	var by := vp.y - 64.0
	var cx := sc.x
	var dtxt := "Д %d" % int(rng_dist) if rng_valid else "Д ----"
	_stxt(Vector2(cx - 380, by), dtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, c)

	# ---- ИЗМЕНЕНО: карточки ППУ/ПТУР с типом снаряда; у ППУ при выбранном ПТУР — прочерк и без счётчика
	var atg := _is_atgm()
	var items := [
		["ППУ", "—" if atg else _shell_name(), "" if atg else "%d" % gun_ammo, not atg],
		["ПТУР", "", "%d/%d" % [atgm, atgm_cap], atg],
	]
	var wx := cx - 150.0
	for it in items:
		var sel: bool = it[3]
		var r := Rect2(wx, by - 26.0, 140, 52)
		if sel:
			draw_rect(r, c, false, 2.0)
		var wc := c if sel else Color(c, 0.45)
		_stxt(Vector2(wx, by - 6.0), it[0], HORIZONTAL_ALIGNMENT_CENTER, 140, 20, wc)
		if it[1] != "":
			_stxt(Vector2(wx, by + 10.0), it[1], HORIZONTAL_ALIGNMENT_CENTER, 140, 12, wc)
		if it[2] != "":
			_stxt(Vector2(wx, by + 24.0), it[2], HORIZONTAL_ALIGNMENT_CENTER, 140, 12, wc)
		wx += 160.0

	# ПР — пуск разрешён
	if _fire_ready():
		var pr := Rect2(cx + 210, by - 28.0, 64, 40)
		draw_rect(pr, c, false, 2.0)
		_stxt(Vector2(pr.position.x, by + 2.0), "ПР", HORIZONTAL_ALIGNMENT_CENTER, 64, 26, c)

	# подсказка и предел наводки
	_stxt(Vector2(0, vp.y - 24), "ЛКМ огонь · F ППУ/ПТУР · N тепловизор · B полярность · колесо зум · ПКМ — в кабину", HORIZONTAL_ALIGNMENT_CENTER, vp.x, 13, Color(c, 0.7))
	if gun_limited:
		_stxt(Vector2(0, sc.y + 170.0), "ПРЕДЕЛ НАВОДКИ", HORIZONTAL_ALIGNMENT_CENTER, vp.x, 18, Color("ffb000"))
