extends Node
# Транспорт коопа: ENet + High-Level Multiplayer, host-authoritative.
# Роли: хост — пилот (Roles.Seat.PILOT), клиент — стрелок (Roles.Seat.GUNNER).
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
#   хост -> клиент, каждый тик физики, unreliable: снапшот
#     {t, pos, vel, rot, ic/ip/ir/iy, cr/cm, gy/gp, am/ga, tg, ck, kl} —
#     вертолёт, турель, боезапас, цели (targets.snapshot()), часы целей и счёт сбитого по ролям.
#     Наводку турели клиент предсказывает локально (aim применяется сразу), gy/gp — только
#     для подтяжки, когда стрелок не ведёт пушку.
#   хост -> клиент, по событию, reliable: выстрел ("r" ракета / "c" пушка, pos, vel) —
#     у клиента спавнится визуал (local=false, урон не наносит; урон авторитетен на хосте).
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

signal state_changed()
signal crash_msg_changed(msg: String)

var mode := Mode.SOLO
var role: int = Roles.Seat.PILOT   # роль локального игрока (на хосте/клиенте)
var state := State.OFF
var status := "Кооп: одиночная игра"
var sim                            # sim.gd, выставляет net.step
var host_crash_msg := ""           # текст аварии (для снапшота)

var remote_actions := {}           # последний словарь действий стрелка (на хосте)

var _t := 0.0                      # сетевые часы хоста (тик физики)
var _ct := 0.0                     # часы клиента (тик физики)
var _last_aim_t := -10.0           # когда клиент последний раз вёл пушку (для prediction)
var _buf: Array = []               # снапшоты клиента [{t, s}]
var _play_t := -1.0                # отставшее время воспроизведения на клиенте
var _last_crashed := false
var _crash_wired := false

func is_solo() -> bool:
	return mode == Mode.SOLO

func is_client() -> bool:
	return mode == Mode.CLIENT

func status_text() -> String:
	return status

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connect_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

# ---------------------------------------------------------------- лобби

func host_game(port: int) -> void:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MAX_CLIENTS) != OK:
		status = "Кооп: не удалось открыть порт %d" % port
		state_changed.emit()
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	role = Roles.Seat.PILOT
	state = State.HOSTING
	status = "Кооп: хост (пилот), порт %d — ждём стрелка" % port
	_apply_role_flags()
	state_changed.emit()

func join_game(ip: String, port: int) -> void:
	_close_peer()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(ip, port) != OK:
		status = "Кооп: неверный адрес %s:%d" % [ip, port]
		state_changed.emit()
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	role = Roles.Seat.GUNNER
	state = State.CONNECTING
	status = "Кооп: подключение к %s:%d…" % [ip, port]
	state_changed.emit()

func leave() -> void:
	if mode == Mode.SOLO:
		return
	_close_peer()
	mode = Mode.SOLO
	role = Roles.Seat.PILOT
	state = State.OFF
	status = "Кооп: одиночная игра"
	remote_actions = {}
	_buf = []
	_play_t = -1.0
	_apply_role_flags()
	state_changed.emit()

func _close_peer() -> void:
	if multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func _apply_role_flags() -> void:
	if sim != null:
		sim.targets.authority = not is_client()

func _on_peer_connected(_id: int) -> void:
	if mode != Mode.HOST:
		return
	state = State.IN_GAME
	status = "Кооп: стрелок на борту"
	state_changed.emit()

func _on_peer_disconnected(_id: int) -> void:
	if mode != Mode.HOST:
		return
	remote_actions = {}
	state = State.HOSTING
	status = "Кооп: хост (пилот) — стрелок отключился, ждём"
	state_changed.emit()

func _on_connected() -> void:
	if mode != Mode.CLIENT:
		return
	state = State.IN_GAME
	status = "Кооп: стрелок на борту"
	_apply_role_flags()
	state_changed.emit()

func _on_connect_failed() -> void:
	leave()
	status = "Кооп: не подключилось — проверь адрес и порт"
	state_changed.emit()

func _on_server_disconnected() -> void:
	leave()
	status = "Кооп: хост отключился"
	state_changed.emit()

# ---------------------------------------------------------------- шаг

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
			_ct += dt
			var aim: Vector2 = actions.get("aim", Vector2.ZERO)
			if aim != Vector2.ZERO:
				# prediction: свою наводку применяем локально сразу, не ждя снапшота
				_last_aim_t = _ct
				sim.weapons.aim_gun(aim.x, aim.y)
			_send_actions(actions)
			sim.weapons.step_visuals(dt)
			_play(dt)

# Ленивая привязка событий симуляции (sim известен с первого шага)
func _wire() -> void:
	if _crash_wired:
		return
	_crash_wired = true
	sim.heli.crashed.connect(func(m: String): host_crash_msg = m)
	sim.heli.reset_done.connect(func(): host_crash_msg = "")
	sim.weapons.rocket_launched.connect(func(p: Vector3, v: Vector3): _send_event("r", p, v))
	sim.weapons.cannon_fired.connect(func(p: Vector3, v: Vector3): _send_event("c", p, v))

# Действия хоста-пилота + действия стрелка по сети в один словарь для sim.step
func _merge(a: Dictionary) -> Dictionary:
	if remote_actions.is_empty():
		return a
	return {
		"pilot": a["pilot"],
		# локальный пилот сам решает, активен ли он (например, меню открыто — гасим)
		"pilot_active": a["pilot_active"],
		"rocket": a["rocket"] or remote_actions.get("rocket", false),
		"cannon": a["cannon"] or remote_actions.get("cannon", false),
		# чей выстрел: кто нажал гашетку в этот тик (при одновременном — приоритет у локального пилота)
		"rocket_by": a["seat"] if a["rocket"] else int(remote_actions.get("seat", Roles.Seat.GUNNER)),
		"cannon_by": a["seat"] if a["cannon"] else int(remote_actions.get("seat", Roles.Seat.GUNNER)),
		"aim": remote_actions.get("aim", Vector2.ZERO),
		"reset_pad": a["reset_pad"] or remote_actions.get("reset_pad", false),
	}

# ---------------------------------------------------------------- RPC

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_actions(a: Dictionary) -> void:
	if mode == Mode.HOST:
		remote_actions = a

@rpc("authority", "call_remote", "unreliable")
func _rpc_snapshot(s: Dictionary) -> void:
	if mode != Mode.CLIENT:
		return
	_buf.append(s)
	while _buf.size() > SNAP_KEEP:
		_buf.pop_front()

@rpc("authority", "call_remote", "reliable")
func _rpc_event(kind: String, pos: Vector3, vel: Vector3) -> void:
	if mode != Mode.CLIENT:
		return
	if kind == "r":
		sim.weapons.spawn_rocket(pos, vel, false)
	else:
		sim.weapons.spawn_bullet(pos, vel, false)

func _send_actions(a: Dictionary) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.get_peers().is_empty():
		_rpc_actions.rpc(a)

func _send_snapshot() -> void:
	if multiplayer.get_peers().is_empty():
		return
	var h = sim.heli
	var w = sim.weapons
	_rpc_snapshot.rpc({
		"t": _t,
		"pos": h.pos, "vel": h.vel, "rot": h.rot,
		"ic": h.i_col, "ip": h.i_pit, "ir": h.i_rol, "iy": h.i_yaw,
		"cr": h.is_crashed, "cm": host_crash_msg,
		"gy": w.gun_yaw, "gp": w.gun_pitch,
		"am": w.ammo_total(), "ga": w.gun_ammo,
		"tg": sim.targets.snapshot(), "ck": sim.targets.clock,
		"kl": sim.kills.duplicate(),
	})

func _send_event(kind: String, pos: Vector3, vel: Vector3) -> void:
	if mode != Mode.HOST or multiplayer.get_peers().is_empty():
		return
	_rpc_event.rpc(kind, pos, vel)

# ---------------------------------------------------------------- клиент: воспроизведение

func _play(dt: float) -> void:
	if _buf.is_empty():
		return
	var newest: Dictionary = _buf[_buf.size() - 1]
	if _play_t < 0.0 or _play_t < float(newest["t"]) - 0.5:
		_play_t = float(newest["t"]) - INTERP_DELAY
	else:
		_play_t = minf(_play_t + dt, float(newest["t"]) - INTERP_DELAY)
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
	var h = sim.heli
	h.pos = (a["pos"] as Vector3).lerp(b["pos"], k)
	h.vel = (a["vel"] as Vector3).lerp(b["vel"], k)
	h.rot = (a["rot"] as Quaternion).slerp(b["rot"], k).normalized()
	h.i_col = lerpf(a["ic"], b["ic"], k)
	h.i_pit = lerpf(a["ip"], b["ip"], k)
	h.i_rol = lerpf(a["ir"], b["ir"], k)
	h.i_yaw = lerpf(a["iy"], b["iy"], k)
	h.is_crashed = b["cr"]
	if b["cr"] != _last_crashed:
		_last_crashed = b["cr"]
		crash_msg_changed.emit(b["cm"] if b["cr"] else "")
	var w = sim.weapons
	var gy := lerpf(a["gy"], b["gy"], k)
	var gp := lerpf(a["gp"], b["gp"], k)
	if _ct - _last_aim_t > 0.4:
		# стрелок не ведёт пушку — плавно подтягиваем к авторитетному значению из снапшота
		var kk := minf(1.0, 4.0 * dt)
		w.gun_yaw = lerpf(w.gun_yaw, gy, kk)
		w.gun_pitch = lerpf(w.gun_pitch, gp, kk)
	# пока стрелок ведёт пушку — работает локальное prediction, снапшот не перезаписывает
	w.set_ammo(int(b["am"]), int(b["ga"]))
	sim.kills = (b["kl"] as Array).duplicate()
	var tg = sim.targets
	tg.apply_snapshot(b["tg"])
	if absf(tg.clock - float(b["ck"])) > CLOCK_EPS:
		tg.set_clock(float(b["ck"]))
