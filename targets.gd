extends Node3D
# Наземные юниты двух сторон (Side.OPFOR — противник, Side.ALLY — зеркальные союзники
# с теми же статами), собранные в полки (Regiment). Детерминированный спавн по seed,
# движение — функция общего времени `clock`, поэтому у всех клиентов техника едет
# одинаково; синхронизируются только clock и состояние (пары [hp, aux] в снапшоте).
#
# Полк: якорь едет по окружности вокруг центра (закрытая форма от clock), состав —
# REG_COMPOSITION. Дистанция до ближайшего вражеского полка задаёт стойку st
# (0 — марш, 1 — бой): на марше колонна (off_march), в бою рассыпной строй
# (off_combat) — танки в центре, пехота снаружи, тыл колоны/артиллерия позади.
# Пехота ездит в грузовиках: спешивается при st >= 0.5 (обратно садится при отходе),
# навсегда — при гибели/подбитии грузовика или близком низком вертолёте (aux — в снапшоте).
# Артиллерия (kind "arty") возится грузовиком, на позиции разворачивается и стреляет
# (логика стрельбы — opfor.gd). Юниты расталкиваются (_separate) и не заезжают друг в друга.
#
# Простая модель бронирования (3 уровня): множитель урона оружия по цели — DMG_FACTOR.
# Танк (HEAVY) не берётся пулемётами и фугасами — только бронебойным, ПТУР (или РПГ пехоты);
# лёгкая техника (LIGHT: БРДМ, ЗСУ, грузовик, артиллерия) берётся всем, но хуже осколочным;
# пехота (SOFT) уязвима для всего.
#
# Для коопа:
#   authority = true  — этот экземпляр сам применяет урон (хост / одиночная игра);
#   authority = false — урон не применяется, а уходит в сигнал damage_requested (клиент шлёт его хосту);
#   snapshot() / apply_snapshot() — состояние для рассылки клиентам (пары hp + aux); set_clock() — синхронизация времени.

const Terrain = preload("res://terrain.gd")


enum Armor { SOFT, LIGHT, HEAVY }
enum Weapon { MG, HE, AP, RPG, ATGM, AC }
enum Side { OPFOR, ALLY }

# Множители урона: [пехота, лёгкая броня, тяжёлая броня]
const DMG_FACTOR := {
	Weapon.MG: [1.0, 0.75, 0.0],
	Weapon.AC: [1.0, 0.75, 0.0],
	Weapon.HE: [1.6, 1.5, 0.05],
	Weapon.AP: [1.0, 1.0, 0.5],
	Weapon.RPG: [1.4, 1.2, 1.0],
	Weapon.ATGM: [1.0, 1.0, 1.0],
}

signal damaged(id: int, hp: float)
signal destroyed(id: int, killer: int)
signal damage_requested(id: int, dmg: float, killer: int, weapon: int)

const KINDS := {
	"tank": {"hp": 160.0, "radius": 3.2, "speed": 2.0, "armor": Armor.HEAVY, "title": "ТАНК"},
	"brdm": {"hp": 80.0, "radius": 2.4, "speed": 6.0, "armor": Armor.LIGHT, "title": "БРДМ"},
	"aa": {"hp": 70.0, "radius": 2.6, "speed": 4.0, "armor": Armor.LIGHT, "title": "ЗСУ"},
	"truck": {"hp": 60.0, "radius": 2.6, "speed": 4.5, "armor": Armor.LIGHT, "title": "ГРУЗОВИК"},
	"squad": {"hp": 40.0, "radius": 2.2, "speed": 5.5, "armor": Armor.SOFT, "title": "ПЕХОТА"},
	"arty": {"hp": 50.0, "radius": 2.8, "speed": 2.75, "armor": Armor.LIGHT, "title": "АРТИЛЛЕРИЯ"},
	# логистика (шаг 3): депо и завод — стационарные склады, конвой — грузовик на маршруте
	"depot": {"hp": 220.0, "radius": 10.0, "speed": 0.0, "armor": Armor.LIGHT, "title": "ДЕПО"},
	"factory": {"hp": 320.0, "radius": 16.0, "speed": 0.0, "armor": Armor.HEAVY, "title": "ЗАВОД"},
	# аэродром подскока (этап 5 плана global-campaign-plan.md): захватываемый объект,
	# владение хранится в campaign.state (structures, kind "airbase")
	"airbase": {"hp": 260.0, "radius": 14.0, "speed": 0.0, "armor": Armor.LIGHT, "title": "АЭРОДРОМ"},
	"convoy": {"hp": 60.0, "radius": 2.6, "speed": 5.5, "armor": Armor.LIGHT, "title": "КОНВОЙ"},
}

# Составы полков: линейный, артиллерийский и ПВО (одинаковы для обеих сторон).
const REG_COMPOSITION := {
	"line": [["tank", 3], ["brdm", 4], ["truck", 7], ["squad", 7]],
	"arty": [["truck", 3], ["arty", 3]],
	"aa": [["aa", 4], ["truck", 2]],
}
# Расстановка полков на карте: у каждой стороны два линейных, артполк и ПВО-полк (зеркально).
# Спавн ближе к фронту (x=0): центры вдвое ближе, чем раньше.
const REG_LAYOUT := [
	[Side.OPFOR, "line", Vector2(2300, 900)],
	[Side.OPFOR, "line", Vector2(2300, -950)],
	[Side.OPFOR, "arty", Vector2(3400, -250)],
	[Side.OPFOR, "aa", Vector2(2800, -1250)],
	[Side.ALLY, "line", Vector2(-2600, -1400)],
	[Side.ALLY, "line", Vector2(-2500, 200)],
	[Side.ALLY, "arty", Vector2(-4100, -850)],
	[Side.ALLY, "aa", Vector2(-2800, -1900)],
]
const REG_RADIUS := {"line": 420.0, "arty": 260.0, "aa": 450.0}
const ENGAGE := {"line": 1500.0, "arty": 5200.0, "aa": 1400.0}   # дистанция сближения полка (обзор техники ~1300-1600 м)
const HOLD_MARGIN := 400.0       # марш замирает на engage - это (ближе — уже огневой контакт)
const REG_SPEED := 8.5            # скорость якоря полка по дороге, м/с (техника вдвое медленнее)
const SLOWDOWN := 0.7             # юниты передвигаются на 30% медленнее
const SPOT_RANGE := 3500.0        # дальность обнаружения полков союзниками (хардкор, карта)
const ROUTE_MORALE := 0.3         # ниже — полк сломлен: отступает (кампания, шаг 4)
const FATIGUE_SLOW := 0.4         # измотанный полк медленнее до этой доли (кампания, шаг 4)
const COL_SPACING := 30.0         # шаг колонны на марше, м (одна машина за другой)
const BLEND := 800.0              # плавность перехода марш<->бой по дистанции, м
const BAIL_DIST := 280.0          # ближе этого — пехота спешивается навсегда
const BAIL_AGL := 140.0           # и если вертолёт ниже этого
const SEP_PERIOD := 0.15          # период пересчёта расталкивания, с
const SEP_MAX := 8.0              # максимальный сдвиг от расталкивания, м
const LOD_XZ := 1200.0            # дальше от игрока модель юнита обновляется не каждый кадр (LOD)
const LOD_XZ2 := LOD_XZ * LOD_XZ
const LOD_MID := 450.0            # ближе — модель обновляется каждый кадр; до LOD_XZ — раз в 3 кадра
const LOD_MID2 := LOD_MID * LOD_MID
const FX_DIST := 3500.0           # дальше от игрока частицы (дым, взрывы) не создаются — всё равно не видно
const FX_DIST2 := FX_DIST * FX_DIST

# Сетка целей для hit_segment: ячейки GRID_CELL метров, перестраивается каждый физкадр
const GRID_CELL := 64.0

class Regiment:
	var side := Side.OPFOR
	var type := "line"
	var uid := -1                # uid полка в кампании (-1 — вне кампании)
	var fuel := 1.0              # топливо на начало вылета: 0..1, меньше — медленнее манёвр
	var morale := 1.0            # боевой дух полка: 0..1, ниже ROUTE_MORALE — отступает
	var fatigue := 0.0           # усталость полка: 0..1, выше — медленнее
	var marched := 0.0           # пройденный якорем путь за вылет (м) — расход топлива
	var center := Vector2.ZERO
	var r_path := 0.0
	var phase := 0.0
	var omega := 0.0
	var engage := 2400.0
	var units: Array = []
	# кэш на тик (общий для всего полка — считается один раз):
	var apos := Vector2.ZERO     # якорь (XZ)
	var vel := Vector2.ZERO      # скорость якоря (XZ)
	var fdir := Vector2(1, 0)    # на врага (бой: куда смотрят и строятся)
	var rdir := Vector2(0, 1)    # вправо от fdir
	var mdir := Vector2(1, 0)    # направление марша (тангенс окружности)
	var mrdir := Vector2(0, 1)
	var st := 0.0                # 0 — марш, 1 — бой
	var alive_now := true        # есть живые юниты (кэш на тик)
	var enemy = null             # ближайший вражеский полк (Regiment) или null
	# приказ командира (шаг 6): марш к цели — чистая функция clock (детерминизм коопа)
	var order := "hold"
	var has_goal := false
	var goal := Vector2.ZERO
	var base_center := Vector2.ZERO   # стартовый центр вылета (центр едет к цели от него)
	var move_t := 0.0                 # clock старта марша к цели
	# маршрут по дорогам (terrain.nav_route) — чистая функция (base_center, goal):
	# у клиента та же, поэтому позиция остаётся детерминизмом clock
	var route = null                  # {"pts", "cum", "len"} или null (ленивое построение)
	var route_len := 0.0
	var best_d := INF               # дистанция до ближайшего врага на прошлом тике (чистая функция clock)
	var goal_done := false          # марш к цели завершён
	# колонна (следование за передней машиной): накопленный маршрут якоря и флаг марша
	var adv := 0.0                  # пройденный по маршруту путь (м) — чистая функция clock
	var on_route := false           # якорь сейчас едет по маршруту (не стоит на круге)
	var prev_march := true          # стойка на прошлом тике (переход марш<->бой включает перестроение)

class Target:
	var id := 0
	var uid := 0                 # постоянный id (кампания): переживает вылеты, из сейва; в бою == id
	var kind := "tank"
	var title := ""
	var armor := 0
	var side := Side.OPFOR
	var hp := 100.0
	var max_hp := 100.0
	var radius := 3.0
	var reg: Regiment
	var pos := Vector3.ZERO
	var dir := Vector3(0, 0, -1)
	var alive := true
	var node: Node3D
	var truck_id := -1           # пехота/артиллерия: грузовик-тягач
	var aux := -1.0              # пехота: clock окончательного спешивания; -1 — сидит в кузове
	var dismount_t := -1.0       # пехота: clock текущего спешивания (тактического или окончательного)
	var dpos := Vector3.ZERO     # пехота: точка спешивания
	var deployed := false        # артиллерия: стоит на позиции
	var deployed_pos := Vector3.ZERO
	var deployed_dir := Vector3(0, 0, -1)
	var off_march := Vector2.ZERO    # слот в колонне (локальные координаты полка)
	var off_combat := Vector2.ZERO   # слот в рассыпном строю
	var march_idx := -1          # номер в колонне (только техника: танки/БРДМ/ЗСУ/грузовики)
	var drive := false           # машина реально перестраивается (едет на слот сама)
	var drive_pos := Vector2.ZERO    # позиция при перестроении (XZ)
	var sep := Vector2.ZERO      # сглаженный сдвиг от расталкивания
	var sep2 := Vector2.ZERO     # целевой сдвиг (пересчитывается периодически)
	var pull := Vector2.ZERO     # ближайшая точка дороги (выбираться из воды)
	# конвой (шаг 3): маршрут from→to, выезд в t0, груз и получатель
	var c_from := Vector2.ZERO
	var c_to := Vector2(0, 1)
	var c_t0 := 0.0
	var c_t1 := 0.0
	var c_route = null                # маршрут по дорогам (terrain.nav_route)
	var c_ammo := 0.0            # б/к в пулах полка
	var c_fuel := 0.0            # топливо (едет вместе с б/к)
	var c_dest_reg := -1         # uid полка-получателя (-1 — не полк)
	var c_dest_depot := -1       # uid депо-получателя (-1 — не депо)
	var arrived := false         # доехал (скрыт, груз доставлен)

signal supply_arrived(ammo: float, fuel: float, dest_reg: int, dest_depot: int, conv_uid: int)

var authority := true
var clock := 0.0
var targets: Array = []
var regiments: Array = []
var seed_used := 0
var heli                       # heli.gd, выставляет sim: пехота спешивается, когда вертолёт близко
var bake_mat: StandardMaterial3D
var _bake_tint := Color(1, 1, 1)   # краска текущего юнита: враги зелёные, свои чёрные
const TINT_FOE := Color(0.45, 1.0, 0.5)
const TINT_ALLY := Color(0.22, 0.22, 0.24)
var _bake_boxes: Array = []
var _grid := {}                    # пространственная сетка целей (hit_segment)
var _wreck_cache := {}             # ArrayMesh остовов по типу (tank/brdm/...)
var smoke_mesh: SphereMesh
var soldier_mesh: BoxMesh
var _sep_t := 0.0
var _last_dt := 0.0              # dt последнего физтика (для перестроения колонны)
var _lod_n := 0                  # счётчик физкадров: слоты отложенного обновления моделей (LOD)

func _ready() -> void:
	bake_mat = StandardMaterial3D.new()
	bake_mat.vertex_color_use_as_albedo = true
	bake_mat.vertex_color_is_srgb = true
	bake_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bake_mat.roughness = 1.0
	smoke_mesh = SphereMesh.new()
	smoke_mesh.radius = 0.5
	smoke_mesh.height = 1.0
	smoke_mesh.radial_segments = 6
	smoke_mesh.rings = 3
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.roughness = 1.0
	smoke_mesh.material = pm
	soldier_mesh = BoxMesh.new()
	soldier_mesh.size = Vector3(0.45, 1.5, 0.35)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.33, 0.35, 0.24)
	soldier_mesh.material = sm

# ---------------------------------------------------------------- спавн

# specs — спеки полков [{side, type, center: Vector2|[x, y], units: [{uid, kind}]}];
# пустые спеки — стандартная расстановка REG_LAYOUT (старое поведение). Спеки приходят
# из кампании (только живые юниты, постоянные uid) или из battle_specs() (случайная битва);
# хост раздаёт их клиенту событием "w" (net.gd), поэтому спавн у обоих одинаковый.
var specs_used: Array = []     # спеки последнего спавна — для payload'а события "w"

func spawn(world_seed: int, specs: Array = []) -> void:
	seed_used = world_seed
	specs_used = specs.duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 777
	if specs.is_empty():
		for entry in REG_LAYOUT:
			_spawn_regiment(entry[0], entry[1], entry[2], rng, [])
	else:
		for sp in specs:
			if sp.has("kind"):
				# логистика (шаг 3): депо/завод/конвой — отдельные объекты без полка
				if str(sp["kind"]) == "convoy":
					_spawn_convoy(sp, rng)
				else:
					_spawn_structure(sp, str(sp["kind"]), rng)
			else:
				_spawn_regiment(int(sp["side"]), str(sp["type"]), _spec_center(sp), rng, sp.get("units", []),
						int(sp.get("uid", -1)), float(sp.get("fuel", 1.0)),
						float(sp.get("morale", 1.0)), float(sp.get("fatigue", 0.0)),
						str(sp.get("order", "")), sp.get("goal"))
	_link_tractor()
	_update_regiments(0.0)
	# при спавне перестроения нет: машина уже стоит на своём слоте
	for reg in regiments:
		reg.prev_march = reg.st < 0.5
		for tg in reg.units:
			tg.drive = false
	for tg in targets:
		if tg.alive and tg.kind != "squad":
			_place(tg)
	for tg in targets:
		if tg.alive and tg.kind == "squad":
			_place(tg)
	_rebuild_grid()

# Депо/завод (шаг 3): стационарная структура без полка, смотрит в сторону центра карты.
func _spawn_structure(sp: Dictionary, kind: String, rng: RandomNumberGenerator) -> void:
	var cfg: Dictionary = KINDS[kind]
	var tg := Target.new()
	tg.id = targets.size()
	tg.uid = int(sp.get("uid", tg.id))
	tg.kind = kind
	tg.title = cfg["title"]
	tg.armor = cfg["armor"]
	tg.side = sp.get("side", Side.OPFOR)
	tg.max_hp = cfg["hp"]
	tg.hp = tg.max_hp
	tg.radius = cfg["radius"]
	_bake_tint = TINT_FOE if tg.side == Side.OPFOR else TINT_ALLY
	tg.node = _make_node(kind, rng)
	add_child(tg.node)
	# постройка у дороги: подтягиваем к полотну и ставим у обочины
	var c := _on_road(_spec_center(sp), ROADSIDE_OFF)
	_set_ground(tg, c, -c)
	targets.append(tg)

# Конвой (шаг 3): грузовик с грузом едет from→to, выезжает в t0; доехал — доставил (сигнал).
func _spawn_convoy(sp: Dictionary, rng: RandomNumberGenerator) -> void:
	var cfg: Dictionary = KINDS["convoy"]
	var tg := Target.new()
	tg.id = targets.size()
	tg.uid = int(sp.get("uid", tg.id))
	tg.kind = "convoy"
	tg.title = cfg["title"]
	tg.armor = cfg["armor"]
	tg.side = sp.get("side", Side.OPFOR)
	tg.max_hp = cfg["hp"]
	tg.hp = tg.max_hp
	tg.radius = cfg["radius"]
	_bake_tint = TINT_FOE if tg.side == Side.OPFOR else TINT_ALLY
	tg.node = _make_node("truck", rng)   # визуально — обычный грузовик
	add_child(tg.node)
	tg.c_from = _spec_xy2(sp["from"])
	tg.c_to = _spec_xy2(sp["to"])
	tg.c_t0 = float(sp.get("t0", 0.0))
	tg.c_ammo = float(sp.get("ammo", 0.0))
	tg.c_fuel = float(sp.get("fuel", 0.0))
	tg.c_dest_reg = int(sp.get("dest_reg", -1))
	tg.c_dest_depot = int(sp.get("dest_depot", -1))
	# конвой едет по дорогам (мосты), время в пути — по длине маршрута
	tg.c_route = Terrain.nav_route(tg.c_from, tg.c_to)
	tg.c_t1 = tg.c_t0 + float(tg.c_route["len"]) / float(cfg["speed"])
	tg.node.visible = false
	tg.pos = Vector3(tg.c_from.x, 0.0, tg.c_from.y)
	targets.append(tg)

# Конвой в живой мир (такты войны, этап 1 плана): спавн не только на старте вылета.
# Спек добавляется в specs_used — поздний клиент получит его с событием "w"; сам спек
# уезжает текущему клиенту событием "cv" (net.gd). seed на uid — детерминизм модели.
func spawn_convoy(sp: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_used + 913 + int(sp.get("uid", 0))
	_spawn_convoy(sp, rng)
	specs_used.append(sp.duplicate(true))

func _spec_center(sp: Dictionary) -> Vector2:
	return _spec_xy2(sp["center"])

func _spec_xy2(c) -> Vector2:
	if c is Vector2:
		return c
	return Vector2(float(c[0]), float(c[1]))

# Колонны и постройки стоят на дорогах: центр подтягивается к ближайшей дороге.
# Чистая функция координат — у хоста и клиента одинаковая, детерминизм коопа сохранён.
const ROADSIDE_OFF := 18.0   # отступ постройки от оси дороги (полотно 7 м + габарит)

func _on_road(c: Vector2, off := 0.0) -> Vector2:
	var p := Terrain.nearest_road_point(c.x, c.y, 4000.0)
	if p == Vector2.ZERO:
		return c
	if off == 0.0:
		return p
	# постройка — у обочины: сдвиг от точки на дороге в сторону исходного центра
	var d := c - p
	if d.length_squared() < 0.25:
		d = Vector2(0.0, 1.0)
	return p + d.normalized() * off

func _spawn_regiment(side, type: String, center: Vector2, rng: RandomNumberGenerator, units: Array = [],
		reg_uid: int = -1, fuel: float = 1.0, morale: float = 1.0, fatigue: float = 0.0,
		order: String = "", goal = null) -> void:
	var reg := Regiment.new()
	reg.side = side
	reg.type = type
	# колонна стоит на дороге: центр подтягиваем к полотну, направление — вдоль дороги
	reg.center = _on_road(center)
	var rdir := Terrain.road_dir(reg.center.x, reg.center.y)
	if rdir != Vector2.ZERO:
		reg.fdir = rdir
		reg.mdir = rdir
	reg.uid = reg_uid
	reg.fuel = clampf(fuel, 0.0, 1.0)
	reg.morale = clampf(morale, 0.0, 1.0)
	reg.fatigue = clampf(fatigue, 0.0, 1.0)
	reg.r_path = REG_RADIUS[type]
	reg.engage = ENGAGE[type]
	reg.phase = rng.randf() * TAU
	# мало топлива и усталость — полк маневрирует медленнее (детерминировано у всех клиентов)
	reg.omega = REG_SPEED * SLOWDOWN / reg.r_path * (1.0 if rng.randf() < 0.5 else -1.0) \
		* (0.35 + 0.65 * reg.fuel) * (1.0 - FATIGUE_SLOW * reg.fatigue)
	reg.fdir = Vector2.from_angle(reg.phase)
	reg.mdir = reg.fdir
	# приказ командира (шаг 6): цель берём из спеков (у клиента те же спеки — марш одинаков)
	reg.base_center = reg.center
	reg.move_t = clock
	if order != "" and goal != null:
		reg.order = order
		reg.goal = _spec_xy2(goal)
		reg.has_goal = reg.goal.distance_to(reg.center) > 50.0
	regiments.append(reg)
	# units — список выживших юнитов из кампании (с постоянными uid); пусто — полный состав полка
	var list: Array = units
	if list.is_empty():
		for comp in REG_COMPOSITION[type]:
			for k in int(comp[1]):
				list.append({"kind": comp[0], "uid": -1})
	for u in list:
		var kind: String = u["kind"]
		var cfg: Dictionary = KINDS[kind]
		var tg := Target.new()
		tg.id = targets.size()
		tg.uid = int(u["uid"]) if int(u["uid"]) >= 0 else tg.id
		tg.kind = kind
		tg.title = cfg["title"]
		tg.armor = cfg["armor"]
		tg.side = side
		tg.max_hp = cfg["hp"]
		tg.hp = tg.max_hp
		tg.radius = cfg["radius"]
		_bake_tint = TINT_FOE if tg.side == Side.OPFOR else TINT_ALLY
		tg.reg = reg
		tg.node = _make_node(kind, rng)
		add_child(tg.node)
		targets.append(tg)
		reg.units.append(tg)
	_assign_slots(reg)

# Слоты построения: на марше — одна колонна за якорем (танки впереди, техника
# по приоритету), в бою — концентрические кольца вокруг якоря (танки в центре,
# пехота снаружи, тыл/артиллерия в задней дуге), разброс по золотому углу от id.
# march_idx — номер машины в колонне: только техника (пехота едет в кузовах,
# артиллерия — на буксире, своих слотов колонны они не занимают).
func _assign_slots(reg: Regiment) -> void:
	var cnt := {}
	var idx := 0
	for i in reg.units.size():
		var tg = reg.units[i]
		tg.off_march = Vector2(0.0, -float(i + 1) * COL_SPACING)
		if tg.kind == "tank" or tg.kind == "brdm" or tg.kind == "aa" or tg.kind == "truck":
			tg.march_idx = idx
			idx += 1
		var k: int = cnt.get_or_add(tg.kind, 0)
		tg.off_combat = _combat_off(tg.kind, tg.id)
		cnt[tg.kind] = k + 1

func _combat_off(kind: String, id: int) -> Vector2:
	var g := float(id) * 2.399963
	var r := 0.0
	var a := g
	match kind:
		"tank":
			r = 15.0
		"aa":
			r = 60.0
		"brdm":
			r = 95.0
		"squad":
			r = 130.0
		"truck":
			r = 210.0
			a = PI + sin(g) * 0.8
		"arty":
			r = 330.0
			a = PI + sin(g) * 0.8
	return Vector2(sin(a), cos(a)) * r

# Отряды садятся в грузовики своего полка, орудия — в тягачи (детерминированно, 1:1).
func _link_tractor() -> void:
	for reg in regiments:
		var trucks: Array = []
		var squads: Array = []
		var guns: Array = []
		for tg in reg.units:
			if tg.kind == "truck":
				trucks.append(tg)
			elif tg.kind == "squad":
				squads.append(tg)
			elif tg.kind == "arty":
				guns.append(tg)
		for i in squads.size():
			if i < trucks.size():
				squads[i].truck_id = trucks[i].id
		for i in guns.size():
			if i < trucks.size():
				guns[i].truck_id = trucks[i].id

# Случайная битва (доработанный полигон): seed-детерминированная расстановка полков —
# 2–3 линейных + артполк + ПВО-полк у каждой стороны. Возвращает спеки для spawn();
# хост отдаёт их клиенту событием "w", чтобы спавн совпал.
func battle_specs(world_seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 4242
	var specs: Array = []
	for side in [Side.OPFOR, Side.ALLY]:
		var sx := 1.0 if side == Side.OPFOR else -1.0
		var n_line := 2 + (1 if rng.randf() < 0.4 else 0)
		for i in n_line:
			var y := (float(i) - float(n_line - 1) * 0.5) * 1300.0 + rng.randf_range(-150.0, 150.0)
			specs.append({"side": side, "type": "line", "center": Vector2(sx * rng.randf_range(1050.0, 1750.0), y)})
		specs.append({"side": side, "type": "arty", "center": Vector2(sx * rng.randf_range(2300.0, 2800.0), rng.randf_range(-350.0, 350.0))})
		specs.append({"side": side, "type": "aa", "center": Vector2(sx * rng.randf_range(1450.0, 2000.0), sx * rng.randf_range(1000.0, 1500.0))})
	return specs

func respawn() -> void:
	_clear_world()
	spawn(seed_used)

# Полная замена мира по спекам (кампания или случайная битва): очистка + спавн.
func load_world(world_seed: int, specs: Array = []) -> void:
	_clear_world()
	spawn(world_seed, specs)

# Разрываем циклы ссылок между полками и их юнитами при замене мира и удалении узла.
func _release_units() -> void:
	for reg in regiments:
		reg.units.clear()
		reg.enemy = null

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_release_units()

func _clear_world() -> void:
	_release_units()
	for tg in targets:
		tg.node.queue_free()
	targets.clear()
	regiments.clear()
	clock = 0.0
	_sep_t = 0.0
	specs_used = []
	_grid.clear()

# Блоки техники копятся и запекаются в один меш (один draw-call на юнит)
func _box(_parent: Node3D, size: Vector3, p: Vector3, col: Color) -> void:
	_bake_boxes.append([size, p, col])

func _bake(n: Node3D) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _boxes_mesh(_bake_tint)
	mi.material_override = bake_mat
	n.add_child(mi)

# Упаковка накопленных боксов в ArrayMesh с тонировкой; чистит _bake_boxes.
# Используется и для моделей юнитов, и для обгоревших остовов (_wreck_mesh).
func _boxes_mesh(tint: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bx in _bake_boxes:
		var h: Vector3 = (bx[0] as Vector3) * 0.5
		var c: Vector3 = bx[1]
		var col: Color = bx[2]
		for ax in 3:
			for sg in [-1.0, 1.0]:
				var nrm := Vector3.ZERO
				nrm[ax] = sg
				var u := Vector3.ZERO
				u[(ax + 1) % 3] = h[(ax + 1) % 3]
				var v := Vector3.ZERO
				v[(ax + 2) % 3] = h[(ax + 2) % 3]
				var ctr: Vector3 = c + nrm * h[ax]
				var q := [ctr - u - v, ctr + u - v, ctr + u + v, ctr - u + v]
				for qi in [0, 1, 2, 0, 2, 3]:
					st.set_normal(nrm)
					st.set_color(col * tint)
					st.add_vertex(q[qi])
	_bake_boxes = []
	return st.commit()

# Техника собирается из простых блоков (_make_node): танки — боксы, без импортных моделей.
func _make_node(kind: String, rng: RandomNumberGenerator) -> Node3D:
	_bake_boxes = []
	var n := Node3D.new()
	var k := rng.randf_range(0.85, 1.1)
	match kind:
		"tank":
			var g := Color(0.28 * k, 0.33 * k, 0.2 * k)
			var d := Color(0.18 * k, 0.2 * k, 0.14 * k)
			_box(n, Vector3(0.8, 0.9, 7.4), Vector3(-1.5, 0.45, 0), d)     # гусеницы
			_box(n, Vector3(0.8, 0.9, 7.4), Vector3(1.5, 0.45, 0), d)
			_box(n, Vector3(3.0, 0.9, 6.8), Vector3(0, 1.0, 0), g)         # корпус
			_box(n, Vector3(2.3, 0.8, 3.0), Vector3(0, 1.85, 0.4), g)      # башня
			_box(n, Vector3(0.2, 0.2, 3.6), Vector3(0, 1.9, -2.2), d)      # ствол
		"brdm":
			var g2 := Color(0.32 * k, 0.36 * k, 0.22 * k)
			var d2 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(2.4, 1.1, 5.6), Vector3(0, 1.1, 0), g2)        # низкий корпус
			_box(n, Vector3(2.0, 0.7, 2.0), Vector3(0, 1.95, -1.2), g2)    # башенка
			_box(n, Vector3(0.2, 0.2, 1.4), Vector3(0, 2.0, -2.2), d2)     # пулемёт
			for wx in [-1.25, 1.25]:
				for wz in [-1.7, 0.0, 1.7]:
					_box(n, Vector3(0.35, 0.7, 0.7), Vector3(wx, 0.35, wz), d2)  # колёса
		"aa":
			var g3 := Color(0.35 * k, 0.37 * k, 0.26 * k)
			var d3 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(2.4, 0.4, 6.5), Vector3(0, 0.8, 0), d3)        # рама
			_box(n, Vector3(2.4, 1.5, 1.8), Vector3(0, 1.75, -2.2), g3)    # кабина
			_box(n, Vector3(2.5, 1.8, 3.8), Vector3(0, 1.9, 1.2), g3)      # кузов
			_box(n, Vector3(1.6, 0.9, 1.2), Vector3(0, 3.2, 1.0), d3)      # основание ЗУ
			_box(n, Vector3(0.14, 0.14, 3.2), Vector3(-0.3, 3.7, -0.4), d3)  # стволы
			_box(n, Vector3(0.14, 0.14, 3.2), Vector3(0.3, 3.7, -0.4), d3)
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, -2.0), d3)    # колёса
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, 2.2), d3)
		"squad":
			# клин из пяти бойцов; видны только спешившись
			for off in [Vector3.ZERO, Vector3(-1.1, 0, 1.0), Vector3(1.1, 0, 1.0), Vector3(-2.0, 0, 2.0), Vector3(2.0, 0, 2.0)]:
				_box(n, Vector3(0.45, 1.5, 0.35), off + Vector3(0, 0.75, 0), Color(0.33 * k, 0.35 * k, 0.24 * k))
		"depot":
			# склад: два ангарa, штабеля ящиков, цистерны
			var gd := Color(0.30 * k, 0.30 * k, 0.26 * k)
			var gd2 := Color(0.22 * k, 0.20 * k, 0.15 * k)
			_box(n, Vector3(14, 5, 8), Vector3(-8, 2.5, -4), gd)     # ангар
			_box(n, Vector3(14, 5, 8), Vector3(8, 2.5, -4), gd)      # ангар
			_box(n, Vector3(10, 3, 6), Vector3(0, 1.5, 6), gd2)      # навес
			for off in [Vector3(-11, 1, 5), Vector3(-8, 1, 5), Vector3(-5, 1, 5), Vector3(-11, 1, 8), Vector3(-8, 1, 8), Vector3(-5, 1, 8)]:
				_box(n, Vector3(2, 2, 2), off, gd2)                  # ящики
			_box(n, Vector3(4, 5, 4), Vector3(14, 2.5, 5), gd)       # цистерна
		"factory":
			# завод: главный цех, корпус, трубы, склад готового
			var gf := Color(0.36 * k, 0.35 * k, 0.33 * k)
			var gf2 := Color(0.20 * k, 0.20 * k, 0.20 * k)
			_box(n, Vector3(30, 9, 16), Vector3(0, 4.5, 0), gf)      # главный цех
			_box(n, Vector3(14, 6, 12), Vector3(-20, 3.0, 10), gf)   # корпус
			_box(n, Vector3(3, 22, 3), Vector3(12, 11, -6), gf2)     # труба
			_box(n, Vector3(3, 18, 3), Vector3(18, 9, -6), gf2)      # труба
			_box(n, Vector3(8, 3, 8), Vector3(20, 1.5, 8), gf2)      # склад
		"airbase":
			# аэродром: ангары, вышка, полоса с отметками
			var ga := Color(0.32 * k, 0.33 * k, 0.30 * k)
			var gr := Color(0.18 * k, 0.18 * k, 0.18 * k)
			_box(n, Vector3(12, 5, 9), Vector3(-12, 2.5, -10), ga)   # ангар
			_box(n, Vector3(12, 5, 9), Vector3(4, 2.5, -10), ga)     # ангар
			_box(n, Vector3(3, 8, 3), Vector3(16, 4.0, -10), ga)     # вышка
			_box(n, Vector3(60, 0.15, 14), Vector3(0, 0.1, 4), gr)   # полоса
			for i in 6:
				_box(n, Vector3(3, 0.18, 0.7), Vector3(-22.0 + i * 9.0, 0.12, 4), Color(0.9 * k, 0.9 * k, 0.85 * k))  # отметки
		"arty":
			# буксируемое орудие: лафет, щит, ствол, сошники, колёса
			var g5 := Color(0.34 * k, 0.36 * k, 0.25 * k)
			var d5 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(0.5, 0.5, 3.4), Vector3(-1.1, 0.4, 0.8), d5)   # лафет (створы)
			_box(n, Vector3(0.5, 0.5, 3.4), Vector3(1.1, 0.4, 0.8), d5)
			_box(n, Vector3(2.2, 1.4, 0.25), Vector3(0, 1.35, 1.4), g5)    # щит
			_box(n, Vector3(0.22, 0.22, 5.2), Vector3(0, 1.5, -1.6), d5)   # ствол
			_box(n, Vector3(0.8, 0.5, 1.2), Vector3(0, 0.9, 1.9), d5)      # сошники
			_box(n, Vector3(0.3, 1.1, 1.1), Vector3(-1.4, 0.55, -0.6), d5) # колёса
			_box(n, Vector3(0.3, 1.1, 1.1), Vector3(1.4, 0.55, -0.6), d5)
		_:
			var g4 := Color(0.35 * k, 0.37 * k, 0.26 * k)
			var d4 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(2.4, 0.4, 6.5), Vector3(0, 0.8, 0), d4)        # рама
			_box(n, Vector3(2.4, 1.5, 1.8), Vector3(0, 1.75, -2.2), g4)    # кабина
			_box(n, Vector3(2.5, 1.8, 3.8), Vector3(0, 1.9, 1.2), g4)      # кузов
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, -2.0), d4)    # колёса
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, 2.2), d4)
	_bake(n)
	n.add_to_group("heat")
	return n

# ---------------------------------------------------------------- движение

func _physics_process(dt: float) -> void:
	clock += dt
	_last_dt = dt
	_lod_n += 1
	_update_regiments(dt)
	# пехота ставится после техники: в кузове она берёт позицию своего грузовика
	for tg in targets:
		if tg.alive and tg.kind != "squad":
			_place(tg)
	for tg in targets:
		if tg.alive and tg.kind == "squad":
			_place(tg)
	_rebuild_grid()
	for tg in targets:
		tg.sep = tg.sep.lerp(tg.sep2, minf(1.0, dt * 8.0))
	_sep_t += dt
	if _sep_t >= SEP_PERIOD:
		_sep_t = 0.0
		_separate()

func set_clock(v: float) -> void:
	clock = v

# Общий шаг полков: якоря по окружности, стойка (марш/бой) по дистанции до ближайшего
# вражеского полка, направления — на врага и по касательной (марш). Один раз на полк.
func _update_regiments(dt: float) -> void:
	for reg in regiments:
		reg.alive_now = _reg_alive(reg)
		var marching := false
		var gadv := 0.0
		var gspd := 0.0
		if reg.has_goal:
			# марш к цели: позиция — чистая функция общего clock (у клиента та же)
			if reg.route == null:
				reg.route = Terrain.nav_route(reg.base_center, reg.goal)
				reg.route_len = float(reg.route["len"])
			if reg.route_len > 1.0:
				gspd = REG_SPEED * SLOWDOWN * (0.35 + 0.65 * reg.fuel) * (1.0 - FATIGUE_SLOW * reg.fatigue)
				# марш замирает только на дистанции огня (best_d — чистая функция clock):
				# якорь не откатывается к началу маршрута, а стоит на достигнутой точке
				var raw := maxf(0.0, clock - reg.move_t) * gspd
				if reg.best_d < reg.engage - HOLD_MARGIN:
					raw = minf(raw, reg.adv)
				gadv = minf(raw, reg.route_len)
				var gnew: Vector2 = Terrain.path_point(reg.route, gadv)
				reg.marched += gnew.distance_to(reg.center)
				reg.center = gnew
				marching = gadv < reg.route_len - 1.0
		# колонна: машины стоят на маршруте позади якоря (следуют по его следу)
		reg.adv = gadv
		reg.on_route = reg.has_goal and marching
		reg.goal_done = reg.has_goal and reg.route_len > 1.0 and gadv >= reg.route_len - 1.0
		var a: float = reg.phase + reg.omega * clock
		if marching:
			# колонна идёт по дороге: якорь на маршруте, направление — вдоль маршрута
			reg.apos = reg.center
			var ahead: Vector2 = Terrain.path_point(reg.route, minf(gadv + 30.0, reg.route_len))
			var md: Vector2 = ahead - reg.center
			reg.vel = md.normalized() * gspd if md.length_squared() > 0.01 else Vector2.ZERO
		else:
			# стоит: круг вокруг центра, в бою (st -> 1) стягивается к центру
			var hold: float = 1.0 - reg.st
			reg.apos = reg.center + Vector2(cos(a), sin(a)) * reg.r_path * hold
			reg.vel = Vector2(-sin(a), cos(a)) * reg.omega * reg.r_path * hold
		reg.marched += reg.vel.length() * dt   # расход топлива — по пройденному пути
		if reg.vel.length_squared() > 0.0001:
			reg.mdir = reg.vel.normalized()
		reg.mrdir = Vector2(-reg.mdir.y, reg.mdir.x)
	for reg in regiments:
		reg.enemy = null
		var best := INF
		for other in regiments:
			if other == reg or other.side == reg.side or not other.alive_now:
				continue
			var d: float = reg.apos.distance_to(other.apos)
			if d < best:
				best = d
				reg.enemy = other
		reg.best_d = best
		if reg.enemy != null:
			reg.st = clampf((reg.engage + BLEND - best) / BLEND, 0.0, 1.0)
			if best > 1.0:
				reg.fdir = (reg.enemy.apos - reg.apos) / best
		else:
			reg.st = 0.0
		# сломленный полк (дух ниже ROUTE_MORALE) отступает: спиной к врагу, колонной,
		# пехота садится в грузовики; боевой порядок возвращается вместе с духом
		if reg.morale < ROUTE_MORALE and reg.enemy != null:
			reg.st = 0.0
			reg.fdir = -reg.fdir
		reg.rdir = Vector2(-reg.fdir.y, reg.fdir.x)
		# без приказа полк сам идёт на ближайшего врага; враг уехал — новый марш
		if reg.enemy != null and best >= reg.engage - HOLD_MARGIN:
			if not reg.has_goal:
				reg.base_center = reg.center
				reg.goal = reg.enemy.center
				reg.has_goal = true
				reg.move_t = clock
				reg.route = null
				reg.route_len = 0.0
				reg.adv = 0.0
			elif reg.goal_done and reg.enemy.center.distance_to(reg.goal) > 300.0:
				reg.base_center = reg.center
				reg.goal = reg.enemy.center
				reg.move_t = clock
				reg.route = null
				reg.route_len = 0.0
				reg.adv = 0.0
		elif reg.enemy == null and reg.goal_done:
			reg.has_goal = false
			reg.route = null
			reg.adv = 0.0
		# переход марш<->бой: машины перестраиваются сами — едут на новый слот
		# (когда игрок далеко, перестроение мгновенное — см. _drive_step)
		var march_now: bool = reg.st < 0.5
		if march_now != reg.prev_march:
			reg.prev_march = march_now
			for tg in reg.units:
				if not tg.alive or tg.kind == "squad" or tg.kind == "arty":
					continue
				tg.drive = true
				tg.drive_pos = Vector2(tg.pos.x, tg.pos.z)

func _reg_alive(reg: Regiment) -> bool:
	for tg in reg.units:
		if tg.alive:
			return true
	return false

func _slot_xz(reg: Regiment, off: Vector2, march: bool) -> Vector2:
	if march:
		return reg.apos + reg.mdir * off.y + reg.mrdir * off.x
	return reg.apos + reg.fdir * off.y + reg.rdir * off.x

func _set_ground(tg: Target, xz: Vector2, face: Vector2) -> void:
	xz += tg.sep
	var ry := Terrain.road_y(xz.x, xz.y)
	var gy := Terrain.surface(xz.x, xz.y)
	# в воду нельзя (только дороги и мосты): подтягиваемся к ближайшей точке дороги
	if gy < Terrain.WATER_LEVEL + 0.05 and ry < -1e8:
		if tg.pull == Vector2.ZERO or (_lod_n + tg.id) % 30 == 0:
			tg.pull = Terrain.nearest_road_point(xz.x, xz.y)
		if tg.pull != Vector2.ZERO:
			xz = xz.move_toward(tg.pull, 2.0)
			ry = Terrain.road_y(xz.x, xz.y)
			gy = Terrain.surface(xz.x, xz.y)
	tg.pos = Vector3(xz.x, maxf(gy, ry), xz.y)
	var d := Vector3(face.x, 0.0, face.y)
	if d.length_squared() > 0.0001:
		tg.dir = d
	# LOD: вдали от игрока transform модели обновляем раз в 8 физкадров (каждому юниту свой слот);
	# tg.pos/dir остаются точными каждый кадр — на них живёт боёвка
	if heli != null and not heli.is_crashed:
		var dx: float = xz.x - heli.pos.x
		var dz: float = xz.y - heli.pos.z
		var d2: float = dx * dx + dz * dz
		if d2 > LOD_XZ2:
			if (_lod_n + tg.id) % 10 != 0:
				return
		elif d2 > LOD_MID2:
			if (_lod_n + tg.id) % 3 != 0:
				return
	tg.node.global_transform = Transform3D(Basis.looking_at(tg.dir, Vector3.UP), tg.pos)

func _place(tg: Target) -> void:
	match tg.kind:
		"squad":
			_place_squad(tg)
		"arty":
			_place_arty(tg)
		"depot", "factory", "airbase":
			pass   # стационарные: стоят где заспавнены
		"convoy":
			_place_convoy(tg)
		_:
			_place_vehicle(tg)

# Конвой: до выезда скрыт, едет по маршруту, доехал — скрылся и отдал груз
# (сигнал только на авторитете: хост записывает доставку в кампанию).
func _place_convoy(tg: Target) -> void:
	if not tg.alive or tg.arrived:
		return
	if clock < tg.c_t0:
		tg.node.visible = false
		return
	var t := (clock - tg.c_t0) / maxf(0.1, tg.c_t1 - tg.c_t0)
	if t >= 1.0:
		tg.arrived = true
		tg.node.visible = false
		if authority:
			supply_arrived.emit(tg.c_ammo, tg.c_fuel, tg.c_dest_reg, tg.c_dest_depot, tg.uid)
		return
	tg.node.visible = true
	var cln: float = float(tg.c_route["len"])
	var cp: Vector2 = Terrain.path_point(tg.c_route, t * cln)
	var cp2: Vector2 = Terrain.path_point(tg.c_route, t * cln + 20.0)
	var cdir := cp2 - cp
	if cdir.length_squared() < 0.001:
		cdir = tg.c_to - tg.c_from
	_set_ground(tg, cp, cdir.normalized())

func _place_vehicle(tg: Target) -> void:
	var reg: Regiment = tg.reg
	var march := reg.st < 0.5
	if tg.drive:
		_drive_step(tg, reg, march)
		return
	if march:
		# колонна: машина стоит на следе якоря (позади по фактическому пути) —
		# на поворотах следует по дуге, а не разворачивается боком
		var ms := _march_slot(reg, tg)
		tg.drive_pos = ms
		_set_ground(tg, ms, _march_face(reg, tg, ms))
		return
	_set_ground(tg, _slot_xz(reg, tg.off_combat, false), reg.fdir)

# Слот машины в колонне: точка на пути якоря на COL_SPACING·(номер+1) позади.
# Марш по дороге — точка маршрута; пока колонна не втянулась на маршрут, хвост
# уходит назад от старта; стоянка — колонна вдоль дороги позади якоря (в бою
# стягивается к центру, как бывшая дуга).
func _march_slot(reg: Regiment, tg: Target) -> Vector2:
	var back := float(tg.march_idx + 1) * COL_SPACING
	if reg.on_route and reg.route != null and reg.route_len > 1.0:
		var s := reg.adv - back
		if s >= 0.0:
			return Terrain.path_point(reg.route, s)
		return Terrain.path_point(reg.route, 0.0) + _march_dir0(reg) * (-s)
	var hold := 1.0 - reg.st
	return reg.center + reg.mdir * (-back * hold)

# Направление маршрута у его старта (хвост колонны до въезда на маршрут).
func _march_dir0(reg: Regiment) -> Vector2:
	var start: Vector2 = Terrain.path_point(reg.route, 0.0)
	var ahead: Vector2 = Terrain.path_point(reg.route, minf(40.0, reg.route_len))
	var d := ahead - start
	if d.length_squared() < 0.01:
		return reg.mdir
	return d.normalized()

# Направление "куда едет" в слоте колонны: касательная пути.
func _march_face(reg: Regiment, tg: Target, slot: Vector2) -> Vector2:
	if reg.on_route and reg.route != null and reg.route_len > 1.0:
		var back := float(tg.march_idx + 1) * COL_SPACING
		var s := reg.adv - back
		var p2: Vector2
		if s >= 0.0:
			p2 = Terrain.path_point(reg.route, minf(s + 20.0, reg.route_len))
		else:
			p2 = slot + _march_dir0(reg) * 20.0
		var d := p2 - slot
		if d.length_squared() > 0.01:
			return d.normalized()
	return reg.mdir

# Перестроение: машина реально едет со своей позиции на слот (марш или бой).
# Игрок далеко — перестраивается мгновенно (упрощение, когда никто не видит).
func _drive_step(tg: Target, reg: Regiment, march: bool) -> void:
	var target := _march_slot(reg, tg) if march else _slot_xz(reg, tg.off_combat, false)
	var face := reg.mdir if march else reg.fdir
	var far: bool = heli == null or heli.is_crashed \
		or Vector2(heli.pos.x - tg.pos.x, heli.pos.z - tg.pos.z).length_squared() > LOD_XZ2
	if far:
		tg.drive = false
		tg.drive_pos = target
		_set_ground(tg, target, face)
		return
	var d := target - tg.drive_pos
	var dist := d.length()
	# скорость перестроения: выше темпа колонны, иначе машина не догонит свой слот
	var speed: float = maxf(float(KINDS[tg.kind]["speed"]), REG_SPEED * SLOWDOWN * 1.6)
	if dist <= speed * _last_dt + 1.5:
		tg.drive = false
		tg.drive_pos = target
		_set_ground(tg, target, face)
		return
	var step := d / dist * speed * _last_dt
	tg.drive_pos += step
	_set_ground(tg, tg.drive_pos, d / dist)

# Пехота: едет в кузове грузовика; спешивается при стойке "бой" (и садится обратно при
# отходе) или навсегда — когда машина погибла/подбита или вертолёт близко и низко
# (aux синхронизируется снапшотом, только вперёд). На ногах бежит к слоту строя.
func _place_squad(tg: Target) -> void:
	var reg: Regiment = tg.reg
	var tractor = _tractor(tg)
	if tg.aux < 0.0 and (tractor == null or not tractor.alive or tg.hp < tg.max_hp or _heli_close(tg)):
		tg.aux = clock
	if tg.aux < 0.0 and reg.st < 0.5:
		# в кузове: солдаты спрятаны
		tg.dismount_t = -1.0
		tg.node.visible = false
		if tractor != null:
			tg.pos = tractor.pos
		return
	if tg.dismount_t < 0.0:
		tg.dismount_t = clock
		tg.dpos = tractor.pos if tractor != null and tractor.alive else tg.pos
	tg.node.visible = true
	var goal := _squad_goal(tg, reg)
	var seg := goal - Vector2(tg.dpos.x, tg.dpos.z)
	var seg_len := seg.length()
	var walked := float(KINDS["squad"]["speed"]) * (clock - tg.dismount_t)
	var p: Vector2
	if seg_len < 0.5 or walked >= seg_len:
		p = goal
	else:
		p = Vector2(tg.dpos.x, tg.dpos.z) + seg * (walked / seg_len)
	var face := reg.fdir
	if heli != null:
		var f := Vector2(heli.pos.x - tg.pos.x, heli.pos.z - tg.pos.z)
		if f.length_squared() > 1.0:
			face = f.normalized()
	_set_ground(tg, p, face)

func _squad_goal(tg: Target, reg: Regiment) -> Vector2:
	var march := reg.st < 0.5
	return _slot_xz(reg, tg.off_march if march else tg.off_combat, march)

# Артиллерия: на марше едет на буксире за грузовиком; при стойке "бой" (или без тягача)
# разворачивается на слоте тыла и стоит; при отходе снова встаёт на буксир.
func _place_arty(tg: Target) -> void:
	var reg: Regiment = tg.reg
	var tractor = _tractor(tg)
	var tr_ok: bool = tractor != null and tractor.alive
	if tg.deployed and reg.st < 0.25 and tr_ok:
		tg.deployed = false
	if not tg.deployed and (not tr_ok or reg.st >= 0.5):
		tg.deployed = true
		var slot := _slot_xz(reg, tg.off_combat, false)
		tg.deployed_pos = Vector3(slot.x, 0.0, slot.y)
		tg.deployed_dir = Vector3(reg.fdir.x, 0.0, reg.fdir.y)
	if tg.deployed:
		tg.node.visible = true
		_set_ground(tg, Vector2(tg.deployed_pos.x, tg.deployed_pos.z),
				Vector2(tg.deployed_dir.x, tg.deployed_dir.z))
		return
	tg.node.visible = true
	if tractor != null:
		var back := Vector2(tractor.dir.x, tractor.dir.z)
		if back.length_squared() > 0.0001:
			back = back.normalized()
		else:
			back = reg.mdir
		_set_ground(tg, Vector2(tractor.pos.x, tractor.pos.z) - back * 7.0, reg.mdir)
	else:
		_set_ground(tg, Vector2(tg.pos.x, tg.pos.z), reg.mdir)

# Пехота спешивается, когда вертолёт близко по горизонтали и низко.
func _heli_close(tg: Target) -> bool:
	if heli == null or heli.is_crashed:
		return false
	var p: Vector3 = tg.pos
	if tg.aux < 0.0:
		var tractor = _tractor(tg)
		if tractor != null and tractor.alive:
			p = tractor.pos   # пехота в кузове "стоит" там же, где грузовик
	var d := Vector2(heli.pos.x - p.x, heli.pos.z - p.z).length()
	return d < BAIL_DIST and heli.agl() < BAIL_AGL

func _tractor(tg: Target):
	if tg.truck_id >= 0 and tg.truck_id < targets.size():
		return targets[tg.truck_id]
	return null

# ---------------------------------------------------------------- разведение

# Расталкивание: пары "движущихся" (техника на ходу, спешенная пехота) расходятся,
# препятствия (сгоревшая техника, развёрнутые орудия) только отодвигают движущихся.
# Считается от слотов без текущего сдвига — устойчиво и детерминированно у всех клиентов.
func _separate() -> void:
	var movers: Array = []
	var obstacles: Array = []
	for tg in targets:
		tg.sep2 = Vector2.ZERO
		if not tg.alive:
			if tg.kind != "squad":
				obstacles.append(tg)
			continue
		if _is_mover(tg):
			movers.append(tg)
		elif tg.kind == "arty" and tg.deployed:
			obstacles.append(tg)
		elif tg.kind == "depot" or tg.kind == "factory" or tg.kind == "airbase":
			obstacles.append(tg)   # техника не заезжает в депо/завод
	# пространственная сетка: проверяем только соседние ячейки вместо всех пар
	var mp: Array = []
	var grid := {}
	for i in movers.size():
		var a: Target = movers[i]
		var pa := Vector2(a.pos.x, a.pos.z) - a.sep
		mp.append(pa)
		grid.get_or_add(Vector2i(floori(pa.x / 10.0), floori(pa.y / 10.0)), []).append(i)
	var ogrid := {}
	for ob in obstacles:
		var op := Vector2(ob.pos.x, ob.pos.z)
		ogrid.get_or_add(Vector2i(floori(op.x / 20.0), floori(op.y / 20.0)), []).append(ob)
	for i in movers.size():
		var a: Target = movers[i]
		var pa: Vector2 = mp[i]
		var cx := floori(pa.x / 10.0)
		var cy := floori(pa.y / 10.0)
		for gx in range(cx - 1, cx + 2):
			for gy in range(cy - 1, cy + 2):
				var lst = grid.get(Vector2i(gx, gy))
				if lst == null:
					continue
				for j in lst:
					if j <= i:
						continue
					var b: Target = movers[j]
					var d: Vector2 = pa - mp[j]
					var min_d := a.radius + b.radius + 2.0
					var dist2 := d.length_squared()
					if dist2 >= min_d * min_d or dist2 < 0.0001:
						continue
					var dist := sqrt(dist2)
					var push := d / dist * ((min_d - dist) * 0.5)
					a.sep2 += push
					b.sep2 -= push
		var ox := floori(pa.x / 20.0)
		var oy := floori(pa.y / 20.0)
		for gx in range(ox - 1, ox + 2):
			for gy in range(oy - 1, oy + 2):
				var ol = ogrid.get(Vector2i(gx, gy))
				if ol == null:
					continue
				for ob in ol:
					var ob_t: Target = ob
					var d2 := pa - Vector2(ob_t.pos.x, ob_t.pos.z)
					var min_d2 := a.radius + ob_t.radius + 1.0
					var dist2v := d2.length_squared()
					if dist2v >= min_d2 * min_d2 or dist2v < 0.0001:
						continue
					a.sep2 += d2 / sqrt(dist2v) * (min_d2 - dist2v)
	for m in movers:
		m.sep2 = m.sep2.limit_length(SEP_MAX)

func _is_mover(tg: Target) -> bool:
	if not tg.alive:
		return false
	if tg.kind == "depot" or tg.kind == "factory" or tg.kind == "airbase":
		return false
	if tg.kind == "convoy":
		return not tg.arrived
	if tg.kind == "squad":
		return tg.aux >= 0.0 or tg.dismount_t >= 0.0
	if tg.kind == "arty":
		return not tg.deployed
	return true

# ---------------------------------------------------------------- запросы

func is_foe(id: int) -> bool:
	return id >= 0 and id < targets.size() and targets[id].side == Side.OPFOR

# Русское имя юнита для журнала уничтоженных (sim.kill_log)
func kind_of(id: int) -> String:
	if id >= 0 and id < targets.size():
		return targets[id].title
	return "—"

# Доступна ли цель для огня: техника — всегда, пехота — спешенная, артиллерия — развёрнутая.
func is_exposed(tg: Target) -> bool:
	if not tg.alive:
		return false
	match tg.kind:
		"squad":
			return tg.aux >= 0.0 or tg.dismount_t >= 0.0
		"arty":
			return tg.deployed
	return true

func is_deployed(tg: Target) -> bool:
	return tg.kind == "arty" and tg.deployed

func nearest_enemy_regiment(tg: Target):
	var reg: Regiment = tg.reg
	var best = null
	var best_d := INF
	for other in regiments:
		if other.side == reg.side or not _reg_alive(other):
			continue
		var d := reg.apos.distance_to(other.apos)
		if d < best_d:
			best_d = d
			best = other
	return best

# ---------------------------------------------------------------- попадания и урон

# Множитель урона weapon по цели tg (уровни брони).
func armor_factor(tg: Target, weapon: int) -> float:
	var f: Array = DMG_FACTOR.get(weapon, [1.0, 1.0, 1.0])
	return f[tg.armor]

# Пересборка пространственной сетки целей: ячейки GRID_CELL метров, только живые.
# Вызывается в конце spawn() и каждый физкадр после _place (позиции актуальны).
func _rebuild_grid() -> void:
	_grid.clear()
	for tg in targets:
		if not tg.alive:
			continue
		var key := Vector2i(floori(tg.pos.x / GRID_CELL), floori(tg.pos.z / GRID_CELL))
		var lst = _grid.get(key)
		if lst == null:
			_grid[key] = [tg]
		else:
			lst.append(tg)

# Параметр t на отрезке a→a+ab (длина² = l2), при котором ближайшая точка к сфере
# цели попадает внутрь её радиуса. -1 — нет пересечения/спрятана.
func _seg_t(tg: Target, a: Vector3, ab: Vector3, l2: float) -> float:
	if not tg.alive or not is_exposed(tg):
		return -1.0
	var c: Vector3 = tg.pos + Vector3(0, tg.radius * 0.55, 0)
	var t := 0.0 if l2 < 0.000001 else clampf((c - a).dot(ab) / l2, 0.0, 1.0)
	return t if (a + ab * t).distance_to(c) <= tg.radius else -1.0

# Первое пересечение отрезка a→b с целью: {} или {"id", "pos"}. Идёт только по ячейкам сетки у отрезка.
func hit_segment(a: Vector3, b: Vector3) -> Dictionary:
	var ab := b - a
	var l2 := ab.length_squared()
	var best_t := 2.0
	var best_tg = null
	var x0 := floori((minf(a.x, b.x) - 20.0) / GRID_CELL)
	var x1 := floori((maxf(a.x, b.x) + 20.0) / GRID_CELL)
	var z0 := floori((minf(a.z, b.z) - 20.0) / GRID_CELL)
	var z1 := floori((maxf(a.z, b.z) + 20.0) / GRID_CELL)
	if (x1 - x0 + 1) * (z1 - z0 + 1) > 100:   # очень длинный отрезок — полный перебор
		for tg in targets:
			var t := _seg_t(tg, a, ab, l2)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_tg = tg
	else:
		for cx in range(x0, x1 + 1):
			for cz in range(z0, z1 + 1):
				var lst = _grid.get(Vector2i(cx, cz))
				if lst == null:
					continue
				for tg in lst:
					var t := _seg_t(tg, a, ab, l2)
					if t >= 0.0 and t < best_t:
						best_t = t
						best_tg = tg
	if best_tg == null:
		return {}
	return {"id": best_tg.id, "pos": a + ab * best_t}

# Луч (dir нормализован) против сфер целей: аналитически, один проход по целям
func ray_target(o: Vector3, d: Vector3, max_t: float) -> Dictionary:
	var best_t := max_t
	var best_id := -1
	for tg in targets:
		if not tg.alive:
			continue
		var c: Vector3 = tg.pos + Vector3(0, tg.radius * 0.55, 0)
		var oc := c - o
		var tc := oc.dot(d)
		if tc < -tg.radius or tc > best_t + tg.radius:
			continue
		var d2 := oc.length_squared() - tc * tc
		var r2: float = tg.radius * tg.radius
		if d2 > r2:
			continue
		var t0 := maxf(tc - sqrt(r2 - d2), 0.0)
		if t0 < best_t and is_exposed(tg):
			best_t = t0
			best_id = tg.id
	if best_id < 0:
		return {}
	return {"id": best_id, "t": best_t}

# Единая точка нанесения урона (weapon — тип боеприпаса, определяет урон по броне).
# На клиенте урон только запрашивается.
func hit(id: int, dmg: float, killer: int = 0, weapon: int = Weapon.MG) -> void:
	if not authority:
		damage_requested.emit(id, dmg, killer, weapon)
		return
	if id < 0 or id >= targets.size():
		return
	var tg: Target = targets[id]
	if not tg.alive:
		return
	apply_damage(id, dmg * armor_factor(tg, weapon), killer)

func apply_damage(id: int, dmg: float, killer: int = 0) -> void:
	if id < 0 or id >= targets.size():
		return
	var tg: Target = targets[id]
	if not tg.alive:
		return
	tg.hp -= dmg
	damaged.emit(id, tg.hp)
	if tg.hp <= 0.0:
		_destroy(tg)
		destroyed.emit(id, killer)

# Осколочное поле: урон всем доступным целям в радиусе с учётом брони
# (не пробившие броню — пропускаются; спрятанные цели не задеваются).
# heavy_radius — отдельный радиус по тяжёлой броне (танкам): увеличенный осколочный
# радиус фугасов/ракет их не задевает; -1 — тот же радиус, что и всем.
func splash(p: Vector3, radius: float, dmg: float, killer: int = 0, weapon: int = Weapon.HE,
		heavy_radius: float = -1.0) -> void:
	for tg in targets:
		if not tg.alive or not is_exposed(tg):
			continue
		var f := armor_factor(tg, weapon)
		if f <= 0.0:
			continue
		var c: Vector3 = tg.pos + Vector3(0, tg.radius * 0.55, 0)
		var d := c.distance_to(p)
		var r := heavy_radius if tg.armor == Armor.HEAVY and heavy_radius >= 0.0 else radius
		var k := 1.0 - clampf((d - tg.radius) / r, 0.0, 1.0)
		if k > 0.0:
			apply_damage(tg.id, dmg * f * k, killer)

# Дальше FX_DIST от вертолёта игрока эффекты не создаются (всё равно за пределами видимости).
func _fx_far(p: Vector3) -> bool:
	if heli == null:
		return false
	var dx: float = p.x - heli.pos.x
	var dz: float = p.z - heli.pos.z
	return dx * dx + dz * dz > FX_DIST2

# Уничтожение: скрыть или превратить в обгоревший остов, поднять дым (если рядом).
# Пехота, погибшая в кузове, просто исчезает — остов не остаётся.
func _destroy(tg: Target) -> void:
	tg.alive = false
	tg.hp = 0.0
	if tg.kind == "squad" and tg.aux < 0.0 and tg.dismount_t < 0.0:
		tg.node.visible = false   # погиб в кузове — ничего не остаётся
		return
	_make_wreck(tg)
	if _fx_far(tg.pos):
		return
	var sm := CPUParticles3D.new()
	sm.one_shot = true
	sm.explosiveness = 0.6
	sm.amount = 24
	sm.lifetime = 3.0
	sm.direction = Vector3.UP
	sm.spread = 20.0
	sm.initial_velocity_min = 2.0
	sm.initial_velocity_max = 4.0
	sm.gravity = Vector3(0, 1.0, 0)
	sm.scale_amount_min = 1.5
	sm.scale_amount_max = 3.0
	sm.color = Color(0.1, 0.1, 0.1, 0.7)
	sm.mesh = smoke_mesh
	sm.position = Vector3(0, 2.0, 0)
	sm.local_coords = false
	tg.node.add_child(sm)
	# остов слегка дымит, пока лежит
	var sm2 := CPUParticles3D.new()
	sm2.amount = 6
	sm2.lifetime = 5.0
	sm2.direction = Vector3.UP
	sm2.spread = 12.0
	sm2.initial_velocity_min = 1.0
	sm2.initial_velocity_max = 2.0
	sm2.gravity = Vector3(0, 0.8, 0)
	sm2.scale_amount_min = 1.5
	sm2.scale_amount_max = 2.5
	sm2.color = Color(0.15, 0.15, 0.15, 0.35)
	sm2.mesh = smoke_mesh
	sm2.position = Vector3(0, 2.0, 0)
	sm2.local_coords = false
	tg.node.add_child(sm2)
	sm.emitting = true
	get_tree().create_timer(4.0).timeout.connect(sm.queue_free)

# Замена модели юнита на обгоревший остов (без колёс/гусениц, плоский на земле).
# Остов лежит на земле там, где стоял, с детерминированным небольшим поворотом.
func _make_wreck(tg: Target) -> void:
	for c in tg.node.get_children():
		c.queue_free()
	var kind := "truck" if tg.kind == "convoy" else tg.kind
	var mi := MeshInstance3D.new()
	mi.mesh = _wreck_mesh(kind)
	mi.material_override = bake_mat
	tg.node.add_child(mi)
	tg.node.visible = true
	var yaw := Basis(Vector3.UP, sin(float(tg.id) * 2.3) * 0.4)
	tg.node.global_transform = Transform3D(yaw * Basis.looking_at(tg.dir, Vector3.UP), tg.pos)

# Обгоревший остов по типу юнита: без колёс/гусениц, детали рассыпаны/упали, сверху пепел.
# Меш кэшируется по типу — пересобирается только один раз.
func _wreck_mesh(kind: String) -> ArrayMesh:
	if _wreck_cache.has(kind):
		return _wreck_cache[kind]
	_bake_boxes = []
	var burnt := Color(0.07, 0.065, 0.06)
	var rust := Color(0.16, 0.11, 0.07)
	var ash := Color(0.03, 0.03, 0.03)
	match kind:
		"tank":
			_box(null, Vector3(3.0, 0.9, 6.8), Vector3(0, 0.45, 0), burnt)
			_box(null, Vector3(0.8, 0.7, 7.4), Vector3(-1.5, 0.35, 0), rust)
			_box(null, Vector3(0.8, 0.7, 7.4), Vector3(1.5, 0.35, 0), rust)
			_box(null, Vector3(2.3, 0.7, 3.0), Vector3(1.0, 1.25, 0.9), burnt)   # сорванная башня
			_box(null, Vector3(0.2, 0.2, 3.4), Vector3(2.6, 0.15, -1.8), rust)   # ствол на земле
			_box(null, Vector3(5.0, 0.06, 9.0), Vector3(0, 0.03, 0), ash)
		"brdm":
			_box(null, Vector3(2.4, 0.9, 5.4), Vector3(0, 0.45, 0), burnt)
			_box(null, Vector3(1.8, 0.5, 1.8), Vector3(0.4, 1.15, -0.8), rust)
			_box(null, Vector3(4.0, 0.06, 7.0), Vector3(0, 0.03, 0), ash)
		"aa":
			_box(null, Vector3(2.4, 0.5, 6.5), Vector3(0, 0.4, 0), burnt)
			_box(null, Vector3(2.4, 1.2, 1.8), Vector3(0, 1.1, -2.2), burnt)
			_box(null, Vector3(2.5, 0.9, 3.8), Vector3(0, 0.95, 1.2), rust)
			_box(null, Vector3(0.14, 0.14, 3.2), Vector3(-0.8, 1.6, -0.4), rust)
			_box(null, Vector3(4.0, 0.06, 8.0), Vector3(0, 0.03, 0), ash)
		"truck":
			_box(null, Vector3(2.4, 0.5, 6.5), Vector3(0, 0.4, 0), burnt)
			_box(null, Vector3(2.4, 1.2, 1.8), Vector3(0, 1.0, -2.2), burnt)
			_box(null, Vector3(2.5, 1.0, 3.8), Vector3(0, 1.0, 1.2), rust)
			_box(null, Vector3(4.0, 0.06, 8.0), Vector3(0, 0.03, 0), ash)
		"arty":
			_box(null, Vector3(0.5, 0.4, 3.4), Vector3(-1.1, 0.3, 0.8), burnt)
			_box(null, Vector3(0.5, 0.4, 3.4), Vector3(1.1, 0.3, 0.8), burnt)
			_box(null, Vector3(2.2, 1.0, 0.25), Vector3(0, 0.5, 1.6), rust)
			_box(null, Vector3(0.22, 0.22, 5.2), Vector3(0.5, 0.2, -1.6), rust)
			_box(null, Vector3(4.0, 0.06, 7.5), Vector3(0, 0.03, 0), ash)
		"squad":
			for off in [Vector3.ZERO, Vector3(-1.1, 0, 1.0), Vector3(1.1, 0, 1.0), Vector3(-2.0, 0, 2.0), Vector3(2.0, 0, 2.0)]:
				_box(null, Vector3(0.5, 0.2, 1.5), off + Vector3(0, 0.1, 0), burnt)
		"depot":
			_box(null, Vector3(14, 1.6, 8), Vector3(-8, 0.8, -4), burnt)
			_box(null, Vector3(14, 2.2, 8), Vector3(8, 1.1, -4), rust)
			_box(null, Vector3(10, 1.0, 6), Vector3(0, 0.5, 6), burnt)
			_box(null, Vector3(4, 2.0, 4), Vector3(14, 1.0, 5), rust)
			_box(null, Vector3(36, 0.06, 24), Vector3(0, 0.03, 2), ash)
		"factory":
			_box(null, Vector3(30, 3.0, 16), Vector3(0, 1.5, 0), burnt)
			_box(null, Vector3(14, 2.0, 12), Vector3(-20, 1.0, 10), rust)
			_box(null, Vector3(3, 3.0, 16), Vector3(14, 1.5, -10), rust)   # упавшая труба
			_box(null, Vector3(8, 1.5, 8), Vector3(20, 0.75, 8), burnt)
			_box(null, Vector3(60, 0.06, 40), Vector3(0, 0.03, 0), ash)
		_:
			_box(null, Vector3(2.4, 0.9, 5.0), Vector3(0, 0.45, 0), burnt)
	var mesh := _boxes_mesh(Color(1, 1, 1))
	_wreck_cache[kind] = mesh
	return mesh

# ---------------------------------------------------------------- сеть

func get_pos(id: int) -> Vector3:
	return targets[id].pos

# Скорость цели (для баллистического упреждения). Стоящие цели — ноль.
func target_vel(id: int) -> Vector3:
	if id < 0 or id >= targets.size():
		return Vector3.ZERO
	var tg: Target = targets[id]
	if not tg.alive:
		return Vector3.ZERO
	if tg.kind == "depot" or tg.kind == "factory":
		return Vector3.ZERO
	if tg.kind == "convoy":
		if tg.arrived:
			return Vector3.ZERO
		if tg.c_route == null:
			return Vector3.ZERO
		var spd: float = float(tg.c_route["len"]) / maxf(0.1, tg.c_t1 - tg.c_t0)
		var cs: float = clampf((clock - tg.c_t0) * spd, 0.0, float(tg.c_route["len"]))
		var p1: Vector2 = Terrain.path_point(tg.c_route, cs)
		var p2: Vector2 = Terrain.path_point(tg.c_route, cs + 30.0)
		var cd := p2 - p1
		if cd.length_squared() < 0.01:
			return Vector3.ZERO
		return Vector3(cd.x, 0.0, cd.y).normalized() * spd
	if tg.kind == "squad":
		if tg.aux < 0.0 and tg.dismount_t < 0.0:
			return Vector3.ZERO
		var seg := _squad_goal(tg, tg.reg) - Vector2(tg.dpos.x, tg.dpos.z)
		var seg_len := seg.length()
		var walked := float(KINDS["squad"]["speed"]) * (clock - tg.dismount_t)
		if seg_len < 0.5 or walked >= seg_len:
			return Vector3.ZERO
		return Vector3(seg.x, 0.0, seg.y) / seg_len * float(KINDS["squad"]["speed"])
	if tg.kind == "arty" and tg.deployed:
		return Vector3.ZERO
	var reg: Regiment = tg.reg
	if reg == null:
		return Vector3.ZERO
	return Vector3(reg.vel.x, 0.0, reg.vel.y)

func total() -> int:
	return targets.size()

# Хардкор (шаг 6): какие вражеские полки сейчас видны хотя бы одному живому союзнику.
func spot_enemies(range_m: float) -> Array:
	var out := {}
	for a in targets:
		if not a.alive or int(a.side) != Side.ALLY:
			continue
		for b in targets:
			if not b.alive or int(b.side) != Side.OPFOR or b.reg == null or int(b.reg.uid) < 0:
				continue
			if a.pos.distance_to(b.pos) <= range_m:
				out[int(b.reg.uid)] = true
	return out.keys()

func alive_count() -> int:
	var n := 0
	for tg in targets:
		if tg.alive:
			n += 1
	return n

# Снапшот: пары [hp, aux] на цель (aux — момент спешивания пехоты, -1 — сидит в кузове).
func snapshot() -> Array:
	var a := []
	for tg in targets:
		a.append(tg.hp)
		a.append(tg.aux)
	return a

func apply_snapshot(a: Array) -> void:
	# размер должен совпадать 1:1 (спавн по одним спекам): на время перехода на мир
	# хоста (событие "w") чужие снапшоты пропускаем, иначе индексы пар поплывут
	if a.size() != targets.size() * 2:
		return
	var n := mini(int(a.size() / 2.0), targets.size())
	for i in n:
		var tg: Target = targets[i]
		tg.hp = float(a[i * 2])
		var aux := float(a[i * 2 + 1])
		if aux >= 0.0 and tg.aux < 0.0:
			tg.aux = aux
		if tg.hp <= 0.0 and tg.alive:
			_destroy(tg)
			destroyed.emit(i, -1)
