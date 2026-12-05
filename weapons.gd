extends Node3D
# Вооружение: неуправляемые ракеты С-8 в двух блоках на пилонах, подвижная пушка
# (фугасные/бронебойные снаряды, переключение на F) и ПТУР у стрелка.
# Знает про вертолёт и рельеф, ничего не знает про HUD и устройства ввода.
# Использование: weapons.heli = heli; weapons.step(dt, trigger_pressed)

const Terrain = preload("res://terrain.gd")
const Ballistics = preload("res://ballistics.gd")
const TargetsDef = preload("res://targets.gd")

const FX_DIST := 1500.0          # дальше от игрока эффекты (вспышки, искры, грунт) не создаются
const FX_DIST2 := FX_DIST * FX_DIST

# AABB построек ([центр: Vector3, половинные размеры: Vector3], ...) — из world.gd.
# У всех клиентов одинаково (seed детерминирован), попадания в здания синхронны.
var building_boxes: Array = []

const PYLONS := [Vector3(-2.3, -0.35, -1.2), Vector3(2.3, -0.35, -1.2)]  # в осях корпуса: левый, правый
const ATGM_RAILS := [Vector3(-3.4, -0.2, -1.6), Vector3(3.4, -0.2, -1.6)]  # пусковые рельсы ПТУР на внешнем крыле
const POD_CAPACITY := 20
const FIRE_INTERVAL := 0.12     # пауза между ракетами, с (серия попеременно из блоков)
const MUZZLE_SPEED := 40.0      # скорость схода с направляющей относительно вертолёта, м/с
const MOTOR_ACCEL := 170.0      # ускорение двигателя, м/с²
const MOTOR_TIME := 1.1         # время работы двигателя, с
const MOTOR_BLEND := 0.35       # за столько секунд наследованная скорость вертолёта выклинивается
const MOTOR_G := 0.15           # доля гравитации во время работы двигателя
const LIFETIME := 9.0
const SPREAD := 0.004           # рассеивание (σ), рад
const LAUNCH_ELEV := 0.0175     # угол возвышения направляющих (~1°), компенсирует падение
const GRAVITY := 9.81
const REARM_RATE := 8.0         # ракет/с при стоянке на площадке
const PAD_RADIUS := 14.0

const ROCKET_DMG := 110.0
const ROCKET_SPLASH := 18.0
const GUN_MOUNT := Vector3(0, -0.75, -4.3)   # подвижная установка под носом, в осях корпуса
const GUN_AMMO := 400           # боезапас фугасных
const GUN_AP_AMMO := 400        # боезапас бронебойных
const GUN_INTERVAL := 0.05      # ~20 выстр/с
const GUN_SPEED := 715.0
const GUN_LIFETIME := 2.5
# Типы снарядов пушки: переключаются на F, абсолютный индекс уходит в actions (кооп)
const SHELL_HE := 0             # фугасный: взрыв с осколочным полем
const SHELL_AP := 1             # бронебойный: только прямое попадание
const SHELL_ATGM := 2           # ПТУР (доступен стрелку)
const SHELL_NAMES := ["ФУГАС", "БРОНЕБОЙНЫЙ", "ПТУР"]
const HE_DMG := 28.0
const HE_SPLASH := 7.5          # радиус осколочного поля, м
const AP_DMG := 26.0
const ATGM_SPEED := 300.0       # целевая скорость ПТУР, м/с
const ATGM_TURN := 6.0          # скорость наведения (подвода к лазерной точке), 1/с
const ATGM_LIFE := 12.0
const ATGM_DMG := 190.0
const ATGM_SPLASH := 10.0
const ATGM_AMMO := 8
const ATGM_INTERVAL := 1.2      # пауза между пусками, с
const ATGM_MUZZLE := 70.0       # скорость схода с пусковой, м/с относительно вертолёта
const ATGM_REARM_RATE := 2.0    # ПТУР/с на площадке
const ATGM_G := 0.1             # доля гравитации у управляемой ракеты
const GUN_YAW_LIM := 1.606      # ±92° по азимуту
const SELF_SPLASH_R := 9.0      # радиус поражения конструкции фугасным полем, м
const SELF_SPLASH_DMG := 70.0   # урон узлам от взрыва рядом с машиной (за power)
const GUN_PITCH_MIN := -1.05    # вниз ~60°
# Скошенный угол: до 64° в сторону подъём до ~22°, дальше линия линейно падает до ~−7° у 92°
const GUN_YAW_FLAT := 1.117     # 64°
const GUN_PITCH_UP := 0.384     # ~22° вверх при |yaw| <= 64°
const GUN_PITCH_AT_YAW_LIM := -0.1222  # ~−7° при |yaw| = 92°
const GUN_REARM_RATE := 40.0
const TRACER_EVERY := 1         # трассер на каждый снаряд

# NOTE: This is a partial update for constants only. Full file restore needed.
