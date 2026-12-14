extends Node3D

const Flight = preload("res://arena/flight.gd")
const Flyer = preload("res://arena/flyer.gd")
const Vista = preload("res://arena/vista.gd")
const Pulse = preload("res://arena/pulse.gdshader")
const TEAMS := [Color("83c9ec"), Color("ffc375")]
var camera := Camera3D.new()
var vista := Vista.new()
var _form := Flyer.Shape.new()
var _light: ArrayMesh
var _blue := Flyer.Style.SPORT
var _amber := Flyer.Style.CLASSIC
var models: Array[Flyer] = []
var waves: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _focus := -2
var _angle := 0.0
var _rear := false
var _speed := 0.0

func setup(low: bool) -> void:
	add_child(vista)
	vista.setup(low)
	camera.near = 0.4
	camera.far = 18000
	add_child(camera)
	camera.current = true
	_light = _form.plume()
	for slot in 8:
		var flyer := Flyer.new()
		add_child(flyer)
		models.append(flyer)
	var shell := SphereMesh.new()
	shell.radius = 1
	shell.height = 2
	shell.radial_segments = 48
	shell.rings = 22
	for slot in 8:
		var wave := MeshInstance3D.new()
		wave.mesh = shell
		wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = Pulse
		mat.set_shader_parameter("tint", TEAMS[0 if slot < 4 else 1])
		wave.material_override = mat
		add_child(wave)
		waves.append(wave)
		_materials.append(mat)
	lineup(_blue, _amber)
	intro()

func lineup(blue: int, amber: int) -> void:
	_blue = clampi(blue, 0, Flyer.Style.RESCUE) as Flyer.Style
	_amber = clampi(amber, 0, Flyer.Style.RESCUE) as Flyer.Style
	for slot in 8:
		var mesh := _form.hull(_blue if slot < 4 else _amber)
		models[slot].configure(0 if slot < 4 else 1, slot % 4 + 1, mesh, _light)

func intro() -> void:
	vista.at(0.0)
	for slot in 8:
		models[slot].visible = slot == 0 or slot == 4
	for wave in waves:
		wave.hide()
	camera.fov = 36.0
	camera.position = Vector3(0, 223, 838)
	camera.look_at(Vector3(0, 220, 821))
	models[0].position = Vector3(4.68, 219.3, 812) if _blue == Flyer.Style.CLUB else Vector3(3.65, 219.6, 818)
	models[0].rotation = Vector3(-0.06, 2.24, 0.28)
	models[4].position = Vector3(15.7, 223.1, 780) if _amber == Flyer.Style.CLUB else Vector3(14.3, 222.8, 789)
	if _blue == Flyer.Style.CLUB or _blue == Flyer.Style.RESCUE:
		models[4].position.y += 1.4
	models[4].rotation = Vector3(-0.07, 2.12, -0.25)
	for slot in [0, 4]:
		models[slot].animate(0.65, 0.5, false, 0.0)
	_focus = -2

func arrange(game: Flight) -> void:
	for slot in 8:
		models[slot].visible = slot in game.active
	for wave in waves:
		wave.hide()
	_focus = -2
	_rear = false
	follow(game, 0, 0.0)

func follow(game: Flight, slot: int, dt: float, rear := false, seconds := -1.0) -> void:
	if seconds < 0.0:
		seconds = game.elapsed
	vista.at(seconds)
	for i in game.active:
		var r := game.players[i]
		var item := models[i]
		item.visible = r.restart <= 0.0
		item.position = r.position
		item.rotation = Vector3(r.pitch, -r.heading, r.bank)
		item.animate(r.speed / Flight.MAX_SPEED, dt, r.boost, seconds)
		var wave := waves[i]
		wave.visible = r.pulse > 0.0 and item.visible
		if wave.visible:
			wave.position = r.position
			wave.scale = Vector3.ONE * maxf(r.radius(), 0.01)
			_materials[i].set_shader_parameter("strength", smoothstep(0.0, 0.36, r.pulse))
	if slot == -1:
		camera.fov = 62
		camera.position = Vector3(0, 1140, 580)
		camera.look_at(Vector3(0, 240, 0))
		_focus = -1
		return
	var p := game.players[slot]
	if _focus != slot or _rear != rear:
		_focus = slot
		_rear = rear
		_angle = p.heading
		_speed = p.speed
	if p.restart > 0.0:
		_focus = -2
		camera.fov = 65.0
		camera.position = Vector3(48, 545, 710 if slot < 4 else -710)
		camera.look_at(Vector3(0, 212, 0))
		return
	_angle = lerp_angle(_angle, p.heading, 1.0 - exp(-dt * 10.0))
	_speed = lerpf(_speed, p.speed, 1.0 - exp(-dt * 5.5))
	var drift := (_speed - Flight.CRUISE) / (Flight.MAX_SPEED - Flight.CRUISE)
	camera.fov = 57.0 + 7.0 * drift
	var back := Vector3(-sin(_angle), 0, cos(_angle)) * (-1.0 if rear else 1.0)
	camera.position = p.position + back * (24.0 + drift * 1.2) + Vector3.UP * (6.9 - p.pitch * 13.0)
	camera.look_at(p.position - back * 19.0 + Vector3.UP * (3.5 + p.pitch * 12.0))
	camera.rotate_object_local(Vector3.BACK, p.bank * 0.08)
