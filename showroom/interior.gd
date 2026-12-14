extends RefCounted

# Координаты относительно Aircraft в выставочной сцене. Для архивной
# модели разворот сделан на родителе всех частей OBJ, без правки вершин.
enum View { EXTERIOR, COCKPIT, PANEL, SEAT, CANOPY, FRONT, DETAIL, REAR }
const EYE := {
	View.COCKPIT: Vector3(0, 0.565, -3.31),
	View.PANEL: Vector3(0, 0.21, -3.35),
	View.SEAT: Vector3(0.003, 0.51, -3.725),
	View.FRONT: Vector3(0, 3.605, -5.17),
	View.DETAIL: Vector3(0, 3.318, -5.25),
	View.REAR: Vector3(0, 3.54, -3.55),
}
const PITCH := {View.COCKPIT: -2.842111, View.PANEL: -12.0, View.SEAT: -19.0,
		View.FRONT: -31.5, View.DETAIL: -35.363, View.REAR: -14.5}
const FOV := {View.COCKPIT: 74.0, View.PANEL: 57.0, View.SEAT: 82.0,
		View.FRONT: 72.0, View.DETAIL: 51.0, View.REAR: 91.0}

static func drag(view: int, angles: Vector2, delta: Vector2) -> Vector2:
	var limit := 42.0 if view in [View.PANEL, View.DETAIL, View.SEAT] else 80.0
	return Vector2(clampf(angles.x + delta.x, -limit, limit), clampf(angles.y + delta.y, -64, 24))

static func frame(camera: Camera3D, aircraft: Node3D, view: int, yaw: float, pitch: float, zoom: float, size: Vector2) -> void:
	var fov: float = FOV[view]
	var eye: Vector3 = EYE[view]
	if view == View.SEAT:
		yaw += PI
	if view in [View.PANEL, View.DETAIL, View.REAR]:
		var width := 1.67 if view != View.REAR else 1.34
		var aspect := maxf(1.0, size.x / maxf(size.y, 1.0))
		fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(fov * 0.5)) * maxf(1.0, width / aspect)))
	camera.transform = aircraft.transform * Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0.0)), eye)
	camera.fov = fov / zoom
