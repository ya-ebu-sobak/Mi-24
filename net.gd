extends RefCounted
# Транспортный слой коопа (каркас). Пока сеть выключена, всё проходит насквозь:
# роли.actions() -> net.local_actions() -> sim.step().
#
# План (host-authoritative, Godot High-Level Multiplayer + ENet):
#   HOST: крутит sim.step(dt, actions) для обеих ролей, рассылает состояние.
#   CLIENT: рендерит по снапшотам хоста, шлёт только свои действия роли.
#
# Что уходит по сети (контракты):
#   клиент -> хост (надёжно, редкие события):
#     seat/cannon/rocket/reset_pad из actions(); aim — накапливать между тиками
#     и слать раз в тик физики (float, рад, небольшой объём).
#   хост -> клиент (каждый тик физики, ненадёжно, с интерполяцией):
#     heli: pos, vel, rot, w, i_col/i_pit/i_rol/i_yaw;
#     турель: gun_yaw, gun_pitch;
#     цели: targets.snapshot()/apply_snapshot() (уже есть);
#     события: rocket_launched/cannon_fired/destroyed/crashed — по сигналам.
#   детерминизм: WORLD_SEED общий, цели спавнятся у всех одинаково
#   (targets.spawn(world_seed)), часы целей — targets.set_clock().
#
# Правила, чтобы каркас не сломать:
#   sim.gd не читает Input и камеру — только словари действий;
#   view.gd не пишет в sim — только читает и пишет HUD/камеру;
#   весь урон — через сигналы targets (damaged/destroyed/damage_requested).

const Roles = preload("res://roles.gd")

enum Mode { SOLO, HOST, CLIENT }

var mode := Mode.SOLO
var role: int = Roles.Seat.PILOT   # роль локального игрока в HOST/CLIENT

func is_solo() -> bool:
	return mode == Mode.SOLO

# SOLO: действия сразу в симуляцию.
# HOST/CLIENT (будущее): клиентское подмножество уезжает RPC-ом на хост,
# хост вставляет его в sim.step() под seat удалённого игрока.
func local_actions(a: Dictionary) -> Dictionary:
	return a
