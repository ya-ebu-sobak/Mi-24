extends Node3D

# Корпус и кабина используют одну систему координат. Фон и освещение изолированы от игры.
const Controls = preload("res://showroom/controls.gd")
var ui: Controls
@export var sky_texture: Texture2D
@export var ground_texture: Texture2D
@export var ground_shader: Shader

enum View { EXTERIOR, COCKPIT, PANEL, SEAT }
const FOCUS := Vector3(0, 2.10, 0)
const EYES := {
	View.COCKPIT: Vector3(0, 2.355, -3.36),
	View.PANEL: Vector3(0, 2.19, -3.53),
	View.SEAT: Vector3(0.003, 2.385, -4.175),
}
const ANGLES := [Vector2(-39, 9), Vector2(0, -4.8), Vector2(0, -17.9), Vector2(0, -18.5)]
const FOV := [32.0, 63.0, 49.5, 70.0]

@onready var camera: Camera3D = $Camera
var view := View.COCKPIT
var angles := Vector2.ZERO
var zoom := 1.0
var dragging := false

func _ready() -> void:
	# Оба экрана используют один атлас и одни карты рельефа. В center.glb только геометрия.
	var base: MeshInstance3D = $Aircraft/Cabin.find_children("*", "MeshInstance3D", true, false).front()
	var screen: MeshInstance3D = $Aircraft/Center.find_children("*", "MeshInstance3D", true, false).front()
	screen.material_override = base.get_active_material(0)
	_prepare_materials()
	preload("res://showroom/apron.gd").build(self, sky_texture, ground_texture, ground_shader)
	ui.selected.connect(select_view)
	ui.reset.connect(reset_view)
	get_viewport().size_changed.connect(_update_camera)
	reset_view()

func _prepare_materials() -> void:
	# В режиме совместимости Godot не всегда распознаёт программный драйвер.
	var driver := RenderingServer.get_video_adapter_name().to_lower()
	var cpu := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_CPU
	cpu = cpu or "llvmpipe" in driver or "softpipe" in driver or "swiftshader" in driver
	var textures := {}
	for node: MeshInstance3D in $Aircraft.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if not mesh:
			continue
		for i in mesh.get_surface_count():
			var mat := node.get_active_material(i) as StandardMaterial3D
			if not mat:
				continue
			# В цвет вершин запечены тени в нишах и на стыках.
			mat.vertex_color_use_as_albedo = (mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR) != 0
			if cpu:
				_unpack_textures(mat, textures)

# На процессоре распаковываем текстуры один раз при запуске. Карта металла и
# шероховатости общая. На видеокарте оставляем исходные сжатые текстуры.
func _unpack_textures(mat: StandardMaterial3D, textures: Dictionary) -> void:
	for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL,
			BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC]:
		var tex := mat.get_texture(slot)
		if not tex is PortableCompressedTexture2D:
			continue
		if not textures.has(tex):
			var image := tex.get_image()
			if not image or not image.is_compressed() or image.decompress() != OK:
				continue
			textures[tex] = ImageTexture.create_from_image(image)
		mat.set_texture(slot, textures[tex])

func select_view(index: int) -> void:
	view = index as View
	reset_view()

func reset_view() -> void:
	angles = ANGLES[view]
	zoom = 1.0
	dragging = false
	ui.highlight(view)
	_update_camera()

func _update_camera() -> void:
	var yaw := deg_to_rad(angles.x)
	var pitch := deg_to_rad(angles.y)
	var size := get_viewport().get_visible_rect().size
	# В узком окне открываем обзор по высоте. Так камера не уходит за границу теней.
	camera.keep_aspect = Camera3D.KEEP_WIDTH if size.x < size.y else Camera3D.KEEP_HEIGHT
	if view == View.EXTERIOR:
		# При взгляде сверху в кадр должны помещаться и крылья, и хвост.
		var height_fit := 19.5 + 16.0 * smoothstep(ANGLES[View.EXTERIOR].y, 60.0, angles.y)
		var distance := maxf(height_fit, 33.0 * minf(1.0, size.y / maxf(size.x, 1.0)))
		camera.position = FOCUS + Vector3(sin(yaw)*cos(pitch), sin(pitch), -cos(yaw)*cos(pitch)) * distance
		camera.look_at(FOCUS)
	else:
		var eye: Vector3 = EYES[view]
		if view == View.COCKPIT:
			# В исходном положении взгляд горизонтален. При наклоне вниз
			# возвращаемся к прежней высоте, чтобы видеть приборы целиком.
			eye.y -= 0.143 * smoothstep(5.0, 24.0, -angles.y)
		if view == View.SEAT:
			yaw += PI
			# При взгляде вниз подаёмся к креслу, чтобы козырёк не закрыл обзор.
			eye.z += 0.19 * smoothstep(18.5, 54.0, -angles.y)
		# Внутренние ракурсы следуют за наклоном самолёта на стоянке.
		var look := Basis.from_euler(Vector3(pitch, yaw, 0))
		camera.transform = $Aircraft.transform * Transform3D(look, eye)
	var fov: float = FOV[view]
	if view == View.PANEL:
		# При сужении окна сохраняем оба края панели. Широкое окно не режет её снизу.
		var half_width := 0.84
		var aspect := maxf(size.x / maxf(size.y, 1.0), 1.0)
		fov = maxf(fov, rad_to_deg(2.0 * atan(half_width / aspect)))
	camera.fov = fov / zoom
	get_viewport().render_target_update_mode = SubViewport.UPDATE_ONCE

func _drag(delta: Vector2) -> void:
	if view == View.EXTERIOR:
		angles.x = wrapf(angles.x - delta.x, -180, 180)
		angles.y = clampf(angles.y + delta.y, 0, 86)
	else:
		var limit := 76.0 if view == View.COCKPIT else 32.0
		angles.x = clampf(angles.x + delta.x, -limit, limit)
		angles.y = clampf(angles.y + delta.y, -66, 26 if view == View.COCKPIT else -8)
	_update_camera()

func _zoom(closer: bool) -> void:
	zoom = clampf(zoom * (1.12 if closer else 1.0 / 1.12), 0.82, 4.0)
	_update_camera()

func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		# Физические клавиши работают и в русской раскладке.
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		match code:
			KEY_LEFT: _drag(Vector2(-5, 0))
			KEY_RIGHT: _drag(Vector2(5, 0))
			KEY_UP: _drag(Vector2(0, 5))
			KEY_DOWN: _drag(Vector2(0, -5))
			KEY_EQUAL, KEY_KP_ADD, KEY_PLUS: _zoom(true)
			KEY_MINUS, KEY_KP_SUBTRACT: _zoom(false)
			_ when event.echo: return
			KEY_1, KEY_KP_1: select_view(View.EXTERIOR)
			KEY_2, KEY_KP_2: select_view(View.COCKPIT)
			KEY_3, KEY_KP_3: select_view(View.PANEL)
			KEY_4, KEY_KP_4: select_view(View.SEAT)
			KEY_R: reset_view()
			KEY_H: ui.visible = not ui.visible
			_: return
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(event.button_index == MOUSE_BUTTON_WHEEL_UP)
		else:
			return
	elif event is InputEventMouseMotion and dragging:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			dragging = false
			return
		_drag(event.relative * (0.22 / zoom))
	else:
		return
