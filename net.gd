extends Node
# Транспорт коопа: ENet + High-Level Multiplayer, host-authoritative.
# Роли: хост выбирает своё место в главном меню — пилот (Roles.Seat.PILOT)
# или стрелок (Roles.Seat.GUNNER); место клиента назначает хост (событие "w").
#
# Один шаг симуляции (см. «Правила коопа» в AGENTS.md):
#   main._physics_process -> net.step(dt, roles.actions(...), sim)
#   SOLO:   sim.step(dt, actions) — как раньше, всё локально.
#   HOST:   sim.step(dt, merge(локальный пилот, удалённый стрелок)) + снапшот клиенту каждый тик.
#   CLIENT: sim не шагает; действия уезжают RPC-ом хосту, состояние накатывается из снапшотов
#           с интерполяцией (буфер, отрисовка с задержкой INTERP_DELAY).
#
# Что уходит по сети:
#   клиент -> хост, каждый тик физики, unreliable: словарь действий роли
#     (rocket/cannon/aim/reset_pad; pilot не используется — пилот сидит на хосте).
#   хост -> клиент, каждый тик физики, unreliable: снапшот PackedFloat32Array (компактный).
#     После подтверждения версии в лобби snapshot_transport.gd упаковывает
#     этот массив перед отправкой и собирает его до чтения полей ниже.
#     Раскладка: [0] t; [1..3] pos; [4..6] vel; [7..10] rot xyzw; [11..14] ic/ip/ir/iy;
#     [15] cr (0/1); [16] длина cm; затем коды символов cm; затем am, ghe, gap (пулы пушки),
#     atm (боезапас ПТУР), dg (5 живучестей узлов damage.gd),
#     kl0, kl1, ck; затем число целей и их состояние (targets.snapshot(): пары [hp, aux]);
#     затем ts — ускорение времени хоста (R, Engine.time_scale: 1 или 2) и gy/gp — углы
#     турели (нужны клиенту-пилоту; клиент-стрелок — авторитет aim и их не применяет).
#     На клиенте декодируется обратно в словарь.
#     Наводка турели: клиент — авторитет (локальное prediction + абсолютные углы в actions),
#     хост выставляет их напрямую и стреляет по ним.
#   хост -> клиент, по событию, reliable: выстрел —
#     "r" ракета С-8 (pos, vel, dir, inherit), "m" ПТУР (то же; гайдится у клиента локально —
#     клиент авторитет aim), "c" пуля (pos, vel, shell). У клиента спавнится визуал
#     "g" пуля противника (pos, vel), "o" снаряд/граната противника (pos, vel, dir).
#     (local=false, урон не наносит; урон авторитетен на хосте). "g" — пули наземного боя
#     (обе стороны), "o" — снаряды наземного боя; в shell передаётся мощность взрыва ×10
#     (значение ≥ 20 — тяжёлый артиллерийский снаряд, у клиента длиннее время жизни/дальность).
#     "cv" — новый конвой тактов войны (спек в data, JSON): клиент спавнит его без пересдачи "w".
#     "cm" — карта войны (этап 12 плана §13): компактный вид campaign.map_view() в data
#     (JSON). Первый пуш после подключения — полный вид, дальше — только изменившиеся
#     ключи (дельты вместо полной пересдачи "w"). Клиент держит вид в campaign_view
#     (map.gd/меню рисуют от него), сигнал campaign_changed — на каждое применение.
#     Приказы клиента-наблюдателя: "co" (reliable, клиент -> хост: kind/uid/order/goal) —
#     хост применяет у себя (order_cb) и отвечает следующей дельтой "cm".
#     "w" — мир и место для подключившегося клиента (JSON: seed + спеки полков из
#     кампании/случайной битвы + seat — место клиента в кабине); хост шлёт при
#     peer_connected, клиент переспавнивает targets — иначе пары [hp, aux] снапшота
#     по индексам не сойдутся. "k" — киллфид на клиент (убийство
#     игроком: кто убил в shell, тип цели в data). Кампания в снапшот не входит.
#
# Детерминизм: WORLD_SEED общий — мир и спавн целей одинаковы; движение целей —
# функция targets.clock, он правится снапшотом только при заметном расхождении.

const Roles = preload("res://roles.gd")

enum Mode { SOLO, HOST, CLIENT }
enum State { OFF, HOSTING, CONNECTING, IN_GAME }

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 1
const INTERP_DELAY := 0.05    # отрисовка на клиенте отстаёт от снапшотов, с
const CLOCK_EPS := 0.1        # правка часов целей только при заметном расхождении
const SNAP_KEEP := 30         # размер буфера снапшотов
const STARVE_TIME := 0.12     # сколько секунд без свежих снапшотов — включаем экстраполяцию
const EXTRAP_MAX := 0.35      # максимум экстраполяции вперёд по скорости, с
const PING_PERIOD := 0.5      # период замера пинга, с

const JOIN_TIMEOUT_MS := 15000
const MAP_INTERVAL_MS := 200
const Snapshot = preload("res://snapshot_transport.gd")
const NEGOTIATE_MS := 750

signal state_changed()
signal world_ready(structures: Array, hard: bool)
signal connection_ended()
signal crash_msg_changed(msg: String)
signal campaign_changed()          # клиент: применена дельта карты войны ("cm")

var mode := Mode.SOLO
var role: int = Roles.Seat.PILOT   # роль локального игрока (на хосте/клиенте)
var state := State.OFF
var session_ip := ""
var session_port := 0
var status := "Кооп: одиночная игра"
var sim                            # sim.gd, выставляет net.step
var view                           # view.gd, для звука событий на клиенте (пуш/пушка)
var host_crash_msg := ""           # текст аварии (для снапшота)
var world_info := ""               # JSON {seed, specs} последнего спавна; шлётся клиенту событием "w"

var remote_actions := {}           # последний словарь действий стрелка (на хосте)

var _t := 0.0                      # сетевые часы хоста (тик физики)
var _buf: Array = []               # снапшоты клиента [{t, s}]
var _play_t := -1.0                # отставшее время воспроизведения на клиенте
var _last_crashed := false
var _crash_wired := false
var ping_ms := -1                  # RTT клиент-хост (-1 — не измерен)
var _ping_cd := 0.0
var _since_newest := 100.0         # секунд с последнего свежего снапшота (голодание)
var _was_starved := false
var _corr := Vector3.ZERO          # сглаженный возврат после экстраполяции
var campaign_view := {}            # клиент: текущий вид карты войны от хоста (этап 12)
var order_cb: Callable             # хост: обработчик приказа клиента (main.gd)
var _camp_sent := {}               # хост: последний отправленный вид карты (для дельт)

var _join_deadline := 0
var _world_after := -1.0
var _snapshots := Snapshot.new()
var _compact := false
var _offer_until := 0
var _waiting_snapshot := PackedFloat32Array()
var _next_map := 0
var _pending_map: Callable

func is_solo() -> bool:
	return mode == Mode.SOLO

func is_client() -> bool:
	return mode == Mode.CLIENT

func status_text() -> String:
	return tr(status)

func _ready() -> void:
	set_process(false)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

# ---------------------------------------------------------------- лобби

func host_game(port: int, seat: int = Roles.Seat.PILOT) -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_CLIENTS) != OK:
		status = tr("Кооп: не удалось открыть порт %d") % port
		state_changed.emit()
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	session_port = peer.host.get_local_port()
	role = seat
	state = State.HOSTING
	status = tr("Кооп: хост (%s), порт %d — ждём напарника") % [_seat_name(seat), session_port]
	_apply_role_flags()
	state_changed.emit()
	return true

func join_game(ip: String, port: int) -> void:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if ip.is_empty() or peer.create_client(ip, port) != OK:
		status = tr("Кооп: неверный адрес %s:%d") % [ip, port]
		state_changed.emit()
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	session_ip = ip
	session_port = port
	role = Roles.Seat.GUNNER   # место назначит хост (событие "w") — хостит пилот или стрелок
	state = State.CONNECTING
	_join_deadline = Time.get_ticks_msec() + JOIN_TIMEOUT_MS
	set_process(true)
	status = tr("Кооп: подключение к %s:%d…") % [ip, port]
	state_changed.emit()

func _seat_name(seat: int) -> String:
	return tr("пилот") if seat == Roles.Seat.PILOT else tr("стрелок")

# Место напарника: в кабине двое — если хост не пилот, клиент пилот (и наоборот)
func _remote_seat() -> int:
	return Roles.Seat.GUNNER if role == Roles.Seat.PILOT else Roles.Seat.PILOT

func leave() -> void:
	if mode == Mode.SOLO:
		return
	_close_peer()
	mode = Mode.SOLO
	session_ip = ""
	session_port = 0
	role = Roles.Seat.PILOT
	state = State.OFF
	status = "Кооп: одиночная игра"
	remote_actions = {}
	_clear_playback()
	_world_after = -1.0
	_reset_transport()
	_reset_map()
	ping_ms = -1
	_ping_cd = 0.0
	_join_deadline = 0
	set_process(false)
	Engine.time_scale = 1.0
	_apply_role_flags()
	state_changed.emit()

func _clear_playback() -> void:
	_buf.clear()
	_play_t = -1.0
	_corr = Vector3.ZERO
	_since_newest = 100.0
	_was_starved = false
	_last_crashed = false
	campaign_view = {}

func _reset_transport() -> void:
	_snapshots.reset()
	_compact = false
	_offer_until = 0
	_waiting_snapshot = PackedFloat32Array()

func _reset_map() -> void:
	_camp_sent = {}
	_pending_map = Callable()
	_next_map = 0

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if is_client() and state == State.CONNECTING and now >= _join_deadline:
		_end_connection("Кооп: хост не прислал мир вовремя")
	elif mode == Mode.HOST and _pending_map.is_valid() and now >= _next_map:
		push_campaign(_pending_map)
	if mode == Mode.HOST and not _waiting_snapshot.is_empty() and now >= _offer_until:
		_transmit(_waiting_snapshot)

func _close_peer() -> void:
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func _apply_role_flags() -> void:
	if sim != null:
		sim.targets.authority = not is_client()

func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST:
		return
	state = State.IN_GAME
	status = tr("Кооп: %s на борту") % _seat_name(_remote_seat())
	# мир (расстановка полков/кампания), место клиента и карта войны должны
	# прийти до снапшотов: пары [hp, aux] по индексам, клиент должен знать свою роль
	_reset_map()
	_reset_transport()
	_send_world(id)
	state_changed.emit()

func _send_world(id: int) -> void:
	_waiting_snapshot = PackedFloat32Array()
	set_process(_pending_map.is_valid())
	if world_info.is_empty():
		return
	var data = JSON.parse_string(world_info)
	if data is Dictionary:
		data["seat"] = _remote_seat()
		# Снимки идут ненадёжным каналом. Отсекаем опоздавшие из прошлого вылета.
		data["after"] = PackedFloat32Array([_t])[0]
		# Старые клиенты проигнорируют предложение. Новый номер отделяет
		# запоздавшие части прошлого вылета даже при остановленных часах.
		_snapshots.reset(_snapshots.world % Snapshot.MASK + 1)
		data[Snapshot.OFFER] = _snapshots.world
		_offer_until = 0
		_rpc_event.rpc_id(id, "w", Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 0, JSON.stringify(data))

# При следующем вылете мир меняется и у уже подключённого напарника.
func resend_world() -> void:
	if mode != Mode.HOST:
		return
	remote_actions = {}
	_reset_map()
	for id in multiplayer.get_peers():
		_send_world(id)

func _on_peer_disconnected(_id: int) -> void:
	if mode != Mode.HOST:
		return
	remote_actions = {}
	_reset_map()
	_reset_transport()
	set_process(false)
	state = State.HOSTING
	status = tr("Кооп: хост (%s) — напарник отключился, ждём") % _seat_name(role)
	state_changed.emit()

func _on_connected() -> void:
	if not is_client() or state != State.CONNECTING:
		return
	status = "Кооп: подключились, ждём мир и роль от хоста…"
	state_changed.emit()

func _end_connection(reason: String) -> void:
	if not is_client():
		return
	leave()
	status = reason
	state_changed.emit()
	connection_ended.emit()

func _on_connect_failed() -> void:
	_end_connection("Кооп: не подключилось — проверь адрес и порт")

func _on_server_disconnected() -> void:
	_end_connection("Кооп: хост отключился")

# ---------------------------------------------------------------- шаг сети

func step(dt: float, actions: Dictionary, sim_ref) -> void:
	sim = sim_ref
	_wire()
	match mode:
		Mode.SOLO:
			sim.step(dt, actions)
		Mode.HOST:
			_t += dt
			sim.step(dt, _merge(actions))
			_send_snapshot()
		Mode.CLIENT:
			var aim: Vector2 = actions.get("aim", Vector2.ZERO)
			if aim != Vector2.ZERO:
				# prediction: свою наводку применяем локально сразу, не ждя снапшота
				sim.weapons.aim_gun(aim.x, aim.y)
			# выбранное снаряд применяем локально сразу — иначе на клиенте отрисуется другой боеприпас до снапшота
			sim.weapons.shell_type = int(actions.get("shell", 0))
			# хосту уходим абсолютные углы: клиент — авторитет наводки, потеря пакета не копит рассинхрон
			actions["aim"] = Vector2(sim.weapons.gun_yaw, sim.weapons.gun_pitch)
			actions["aim_abs"] = true
			_send_actions(actions)
			sim.weapons.step_visuals(dt)
			sim.opfor.step_visuals(dt)   # визуальный полёт вражеских пуль/снарядов; урон — в снапшоте
			_ping_cd -= dt
			if _ping_cd <= 0.0 and not multiplayer.get_peers().is_empty():
				_ping_cd = PING_PERIOD
				_rpc_ping.rpc_id(1, Time.get_ticks_msec())
			_play(dt)

# Ленивая привязка событий симуляции (sim известен с первого шага)
func _wire() -> void:
	if _crash_wired:
		return
	_crash_wired = true
	sim.heli.crashed.connect(func(m: String): host_crash_msg = m)
	sim.heli.reset_done.connect(func(): host_crash_msg = "")
	sim.weapons.rocket_launched.connect(func(p: Vector3, v: Vector3, d: Vector3, inh: Vector3): _send_event("r", p, v, d, inh))
	sim.weapons.atgm_launched.connect(func(p: Vector3, v: Vector3, d: Vector3, inh: Vector3): _send_event("m", p, v, d, inh))
	sim.weapons.cannon_fired.connect(func(p: Vector3, v: Vector3, sh: int): _send_event("c", p, v, Vector3.ZERO, Vector3.ZERO, sh))
	sim.opfor.fired_bullet.connect(func(p: Vector3, v: Vector3): _send_event("g", p, v))
	sim.opfor.fired_rocket.connect(func(p: Vector3, v: Vector3, d: Vector3, pw: float): _send_event("o", p, v, d, Vector3.ZERO, int(pw * 10.0)))
	# киллфид: только убийства игроками — дублируем клиенту событием "k" (kind в data, кто убил в shell)
	sim.targets.destroyed.connect(func(id: int, killer: int):
		if killer >= 0 and killer <= 1 and sim.targets.is_foe(id):
			_send_event("k", Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, killer, sim.targets.kind_of(id)))

# Действия локальной роли + действия удалённой роли в один словарь для sim.step.
# Хостом может быть и пилот, и стрелок: пилотское управление берётся у пилота
# (локального или удалённого), турель/тип снаряда — у стрелка.
func _merge(a: Dictionary) -> Dictionary:
	if remote_actions.is_empty():
		return a
	var rem: Dictionary = remote_actions
	var local_pilot := role == Roles.Seat.PILOT
	var pilot: Dictionary = a["pilot"] if local_pilot else rem.get("pilot", a["pilot"])
	var pilot_active: bool = bool(a["pilot_active"]) if local_pilot else bool(rem.get("pilot_active", false))
	var rocket: bool = a["rocket"] or rem.get("rocket", false)
	var cannon: bool = a["cannon"] or rem.get("cannon", false)
	return {
		"pilot": pilot,
		"pilot_active": pilot_active,
		"rocket": rocket,
		"cannon": cannon,
		# чей выстрел: кто нажал гашетку в этот тик (при одновременном — приоритет у локального игрока)
		"rocket_by": a["seat"] if a["rocket"] else int(rem.get("seat", Roles.Seat.GUNNER)),
		"cannon_by": a["seat"] if a["cannon"] else int(rem.get("seat", Roles.Seat.GUNNER)),
		"aim": rem.get("aim", Vector2.ZERO) if local_pilot else a["aim"],
		# удалённый стрелок шлёт абсолютные углы, локальный — накопленную дельту за кадр
		"aim_abs": local_pilot,
		# тип снаряда пушки выбирает стрелок (у него и ПТУР)
		"shell": int(rem.get("shell", 0)) if local_pilot else int(a["shell"]),
		"reset_pad": a["reset_pad"] or rem.get("reset_pad", false),
	}

# ---------------------------------------------------------------- RPC

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_actions(a: Dictionary) -> void:
	if mode == Mode.HOST:
		remote_actions = a

@rpc("authority", "call_remote", "unreliable")
func _rpc_snapshot(p: PackedFloat32Array) -> void:
	if mode != Mode.CLIENT or state != State.IN_GAME or p.is_empty():
		return
	if p[0] == Snapshot.MARK:
		p = _snapshots.receive(p)
	if p.size() < 30 or p.size() > Snapshot.MAX_BYTES / 4 or p[0] <= _world_after:
		return
	if not _buf.is_empty() and p[0] <= _buf.back().t:
		return
	for value in p:
		if not is_finite(value):
			return
	# Два переменных блока. Проверяем их границы до чтения полей.
	var chars := p[16]
	if chars < 0 or chars != floorf(chars) or chars > p.size() - 30:
		return
	var count := p[29 + int(chars)]
	if count < 0 or count != floorf(count) or count > p.size() - 30 - int(chars):
		return
	for j in int(chars):
		var code := p[17 + j]
		if code != floorf(code) or code < 0 or code > 0x10ffff or (code >= 0xd800 and code <= 0xdfff):
			return
	_buf.append(_decode_snapshot(p))
	_since_newest = 0.0
	while _buf.size() > SNAP_KEEP:
		_buf.pop_front()

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_ping(ms: int) -> void:
	if mode == Mode.HOST:
		_rpc_pong.rpc_id(multiplayer.get_remote_sender_id(), ms)

@rpc("authority", "call_remote", "unreliable")
func _rpc_pong(ms: int) -> void:
	if mode == Mode.CLIENT:
		ping_ms = Time.get_ticks_msec() - ms

@rpc("authority", "call_remote", "reliable")
func _rpc_event(kind: String, pos: Vector3, vel: Vector3, dir: Vector3 = Vector3.ZERO,
		inherit: Vector3 = Vector3.ZERO, shell: int = 0, data: String = "") -> void:
	if mode != Mode.CLIENT or (state != State.IN_GAME and kind != "w"):
		return
	match kind:
		"r":
			sim.weapons.spawn_rocket(pos, vel, false, 0, dir, inherit)
			if view != null:
				view.play_rocket_sfx(pos)
		"m":
			# ПТУР гайдится и на клиенте: клиент — авторитет aim, линия прицеливания та же
			sim.weapons.spawn_atgm(pos, vel, dir, inherit, false, 0)
			if view != null:
				view.play_rocket_sfx(pos)
		"c":
			sim.weapons.spawn_bullet(pos, vel, false, 0, shell)
			if view != null:
				view.play_cannon_sfx(pos)
		"g":
			sim.opfor.spawn_bullet(pos, vel, false)
		"o":
			var rk = sim.opfor.spawn_rocket(pos, vel, false)
			rk.power = float(shell) / 10.0
			if rk.power >= 2.0:
				rk.life = 60.0
				rk.bound = 9000.0
		"w":
			var parsed = JSON.parse_string(data)
			if not parsed is Dictionary or not parsed.get("specs") is Array or sim == null:
				return
			if typeof(parsed.get("seed")) not in [TYPE_INT, TYPE_FLOAT] or typeof(parsed.get("seat")) not in [TYPE_INT, TYPE_FLOAT]:
				return
			if parsed.seat != Roles.Seat.PILOT and parsed.seat != Roles.Seat.GUNNER:
				return
			if not parsed.get("structures", []) is Array:
				return
			_clear_playback()
			# JSON мог округлить границу вниз. Сравниваем время с той же
			# точностью, что у первого поля сетевого снимка.
			_world_after = PackedFloat32Array([float(parsed.get("after", -1.0))])[0]
			_snapshots.reset()
			var epoch = parsed.get(Snapshot.OFFER)
			if typeof(epoch) in [TYPE_FLOAT, TYPE_INT] and epoch > 0 and epoch <= Snapshot.MASK and epoch == floorf(epoch):
				_snapshots.reset(int(epoch))
				_rpc_order.rpc_id(1, Snapshot.OFFER, _snapshots.world, "", "")
			role = int(parsed["seat"])
			_apply_role_flags()
			sim.targets.load_world(int(parsed.seed), parsed.specs)
			state = State.IN_GAME
			set_process(false)
			status = tr("Кооп: %s на борту") % _seat_name(role)
			state_changed.emit()
			world_ready.emit(parsed.get("structures", []), bool(parsed.get("hard", false)))
		"k":
			# киллфид хоста: только убийства игроками (kind в data, кто убил в shell)
			sim.kill_log.append({"kind": data, "killer": shell, "t": sim.targets.clock})
			if sim.kill_log.size() > 40:
				sim.kill_log.pop_front()
		"cv":
			# новый конвой тактов войны (этап 1 плана BMS): мир пополняется без
			# пересдачи "w"; спек детерминирован — клиент спавнит такой же конвой
			var cv = JSON.parse_string(data)
			if typeof(cv) == TYPE_DICTIONARY:
				sim.targets.spawn_convoy(cv)
		"cm":
			# карта войны (этап 12): полный вид или дельта — только изменённые ключи;
			# клиент рисует карту/меню планирования из campaign_view
			var d = JSON.parse_string(data)
			if typeof(d) != TYPE_DICTIONARY:
				return
			for key in d:
				campaign_view[key] = d[key]
			campaign_changed.emit()

func _send_actions(a: Dictionary) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
		_rpc_actions.rpc(a)

func _send_snapshot() -> void:
	if multiplayer.get_peers().is_empty() or _snapshots.world == 0:
		return
	var snapshot := _encode_snapshot()
	# До ответа храним только самый свежий крупный снимок. По таймауту
	# вернёмся к прежнему формату, даже если хост уже поставил игру на паузу.
	if not _compact and _offer_until == 0:
		_offer_until = Time.get_ticks_msec() + NEGOTIATE_MS
	if not _compact and snapshot.size() * 4 > Snapshot.CHUNK and Time.get_ticks_msec() < _offer_until:
		_waiting_snapshot = snapshot
		set_process(true)
		return
	_transmit(snapshot)

func _transmit(snapshot: PackedFloat32Array) -> void:
	if not _waiting_snapshot.is_empty():
		_waiting_snapshot = PackedFloat32Array()
		set_process(_pending_map.is_valid())
	if _compact:
		for packet in _snapshots.pack(snapshot):
			_rpc_snapshot.rpc(packet)
	else:
		_rpc_snapshot.rpc(snapshot)

# Снапшот -> компактный массив float (раскладка в шапке файла)
func _encode_snapshot() -> PackedFloat32Array:
	var h = sim.heli
	var w = sim.weapons
	var p := PackedFloat32Array()
	p.append(_t)
	p.append_array(PackedFloat32Array([h.pos.x, h.pos.y, h.pos.z, h.vel.x, h.vel.y, h.vel.z]))
	var r: Quaternion = h.rot
	p.append_array(PackedFloat32Array([r.x, r.y, r.z, r.w, h.i_col, h.i_pit, h.i_rol, h.i_yaw]))
	p.append(1.0 if h.is_crashed else 0.0)
	p.append(float(host_crash_msg.length()))
	for ch in host_crash_msg:
		p.append(float(ch.unicode_at(0)))
	p.append(float(w.ammo_total()))
	p.append(float(w.gun_ammo))
	p.append(float(w.gun_ammo_ap))
	p.append(float(w.atgm_ammo))
	p.append_array(PackedFloat32Array(sim.heli.dmg.snapshot()))
	p.append(float(sim.kills[0]))
	p.append(float(sim.kills[1]))
	p.append(float(sim.targets.clock))
	var tg := PackedFloat32Array(sim.targets.snapshot())
	p.append(float(tg.size()))
	p.append_array(tg)
	p.append(float(Engine.time_scale))
	# углы турели: нужны клиенту-пилоту (стрелок на хосте); клиент-стрелок — авторитет aim
	p.append(float(w.gun_yaw))
	p.append(float(w.gun_pitch))
	return p

# Обратно в словарь для буфера интерполяции (формат прежний)
func _decode_snapshot(p: PackedFloat32Array) -> Dictionary:
	var cm := ""
	var cm_len := int(p[16])
	for j in cm_len:
		cm += String.chr(int(p[17 + j]))
	var i := 17 + cm_len
	var kl := [int(p[i + 9]), int(p[i + 10])]
	var tg_n := int(p[i + 12])
	var tg: Array = []
	tg.assign(p.slice(i + 13, i + 13 + tg_n))
	# ts — ускорение времени хоста (в снапшоте с конца; в старом формате нет — 1.0);
	# за ним gy/gp — углы турели для клиента-пилота (в старом формате нет — null)
	var ts := 1.0
	var gy = null
	var gp = null
	if p.size() > i + 13 + tg_n:
		ts = float(p[i + 13 + tg_n])
		if p.size() > i + 15 + tg_n:
			gy = float(p[i + 14 + tg_n])
			gp = float(p[i + 15 + tg_n])
	return {
		"t": float(p[0]),
		"pos": Vector3(p[1], p[2], p[3]),
		"vel": Vector3(p[4], p[5], p[6]),
		"rot": Quaternion(p[7], p[8], p[9], p[10]),
		"ic": p[11], "ip": p[12], "ir": p[13], "iy": p[14],
		"cr": p[15] > 0.5,
		"cm": cm,
		"am": int(p[i]), "ghe": int(p[i + 1]), "gap": int(p[i + 2]),
		"atm": int(p[i + 3]),
		"dg": p.slice(i + 4, i + 9),
		"kl": kl, "ck": float(p[i + 11]), "tg": tg, "ts": ts,
		"gy": gy, "gp": gp,
	}

func _send_event(kind: String, pos: Vector3, vel: Vector3, dir: Vector3 = Vector3.ZERO,
		inherit: Vector3 = Vector3.ZERO, shell: int = 0, data: String = "") -> void:
	if mode != Mode.HOST or multiplayer.get_peers().is_empty():
		return
	_rpc_event.rpc(kind, pos, vel, dir, inherit, shell, data)

# Новый конвой тактов войны клиенту (reliable): спек — тот же, что у хоста
func send_convoy(spec: Dictionary) -> void:
	_send_event("cv", Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 0, JSON.stringify(spec))

# ---------------------------------------------------------------- карта войны (этап 12)

# Хост пушит дельту карты войны клиенту (reliable): собираем карту только при наличии получателя.
# Первый пуш после подключения уезжает целиком, дальше — только ключи,
# значение которых изменилось (сравнение по JSON — значения разнородные).
func push_campaign(make_view: Callable, immediate := true) -> void:
	if mode != Mode.HOST or multiplayer.get_peers().is_empty():
		return
	var now := Time.get_ticks_msec()
	# Обычные такты объединяем. Даже после паузы дошлём последнее изменение.
	if not immediate and now < _next_map:
		_pending_map = make_view
		set_process(true)
		return
	_pending_map = Callable()
	set_process(not _waiting_snapshot.is_empty())
	_next_map = now + MAP_INTERVAL_MS
	var view: Dictionary = make_view.call()
	var delta := {}
	for key in view:
		if not _camp_sent.has(key) or JSON.stringify(view[key]) != JSON.stringify(_camp_sent[key]):
			delta[key] = view[key]
	if delta.is_empty():
		return
	_camp_sent = view.duplicate(true)
	_send_event("cm", Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, 0, JSON.stringify(delta))

# Клиент-наблюдатель шлёт приказ хосту (reliable): kind — "order"/"prio"/"depot",
# goal — null или [x, y]. Хост применяет у себя (order_cb) и отвечает дельтой "cm".
func send_order(kind: String, uid: int, order: String, goal) -> void:
	if mode != Mode.CLIENT or multiplayer.get_peers().is_empty():
		return
	var g := ""
	if goal != null:
		g = JSON.stringify([goal.x, goal.y]) if goal is Vector2 else JSON.stringify(goal)
	_rpc_order.rpc_id(1, kind, uid, order, g)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_order(kind: String, uid: int, order: String, goal_json: String) -> void:
	if mode != Mode.HOST:
		return
	if kind == Snapshot.OFFER:
		if state == State.IN_GAME and uid > 0 and uid == _snapshots.world:
			_compact = true
			if not _waiting_snapshot.is_empty():
				_transmit(_waiting_snapshot)
		return
	if not order_cb.is_valid():
		return
	var goal = null
	if goal_json != "":
		goal = JSON.parse_string(goal_json)
	order_cb.call(kind, uid, order, goal)

# ---------------------------------------------------------------- клиент: воспроизведение

func _play(dt: float) -> void:
	if _buf.is_empty():
		return
	_since_newest += dt
	var starved := _since_newest > STARVE_TIME
	var h = sim.heli
	var prev_pos: Vector3 = h.pos
	var newest: Dictionary = _buf[_buf.size() - 1]
	var cap := float(newest["t"]) + EXTRAP_MAX if starved else float(newest["t"]) - INTERP_DELAY
	if _play_t < 0.0 or _play_t < float(newest["t"]) - 0.5:
		_play_t = float(newest["t"]) - INTERP_DELAY
	else:
		_play_t = minf(_play_t + dt, cap)
	var a: Dictionary = newest
	var b: Dictionary = newest
	for i in range(_buf.size() - 1, 0, -1):
		if float(_buf[i - 1]["t"]) <= _play_t:
			a = _buf[i - 1]
			b = _buf[i]
			break
	while _buf.size() > 2 and float(_buf[0]["t"]) < _play_t - 0.5:
		_buf.pop_front()
	var span := float(b["t"]) - float(a["t"])
	var k := 0.0 if span <= 0.000001 else clampf((_play_t - float(a["t"])) / span, 0.0, 1.0)
	h.pos = (a["pos"] as Vector3).lerp(b["pos"], k)
	h.vel = (a["vel"] as Vector3).lerp(b["vel"], k)
	h.rot = (a["rot"] as Quaternion).slerp(b["rot"], k).normalized()
	h.i_col = lerpf(a["ic"], b["ic"], k)
	h.i_pit = lerpf(a["ip"], b["ip"], k)
	h.i_rol = lerpf(a["ir"], b["ir"], k)
	h.i_yaw = lerpf(a["iy"], b["iy"], k)
	# голодание: тянем позицию вперёд по последней известной скорости (вращение держим)
	if _play_t > float(b["t"]):
		h.pos += (b["vel"] as Vector3) * (_play_t - float(b["t"]))
	# сглаженный возврат: после возобновления снапшотов не телепортируемся, а съедаем офсет
	if _was_starved and not starved:
		_corr = prev_pos - h.pos
	if _corr.length_squared() > 0.000001:
		h.pos += _corr
		_corr = _corr.lerp(Vector3.ZERO, minf(1.0, 6.0 * dt))
	_was_starved = starved
	h.is_crashed = b["cr"]
	if b["cr"] != _last_crashed:
		_last_crashed = b["cr"]
		crash_msg_changed.emit(b["cm"] if b["cr"] else "")
	var w = sim.weapons
	# наводку турели у клиента не трогаем: клиент — авторитет aim (prediction), хост зеркалит его углы
	w.set_ammo(int(b["am"]), int(b["ghe"]), int(b["gap"]))
	w.atgm_ammo = int(b["atm"])
	h.dmg.apply_snapshot(b["dg"])
	sim.kills = (b["kl"] as Array).duplicate()
	var tg = sim.targets
	tg.apply_snapshot(b["tg"])
	if absf(tg.clock - float(b["ck"])) > CLOCK_EPS:
		tg.set_clock(float(b["ck"]))
	# ускорение времени — состояние мира, хост задаёт (R), клиент зеркалит
	var ts: float = float(b.get("ts", 1.0))
	if absf(Engine.time_scale - ts) > 0.01:
		Engine.time_scale = ts
		if view != null and view.hud != null:
			view.hud.time_k = ts
	# углы турели — только когда стрелок не локальный игрок (клиент-пилот):
	# у клиента-стрелка авторитет aim (prediction), углы из снапшота не трогаем
	if b.get("gy", null) != null and role != Roles.Seat.GUNNER:
		w.gun_yaw = float(b["gy"])
		w.gun_pitch = float(b["gp"])
