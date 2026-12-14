extends RefCounted

# Обивка и окантовка на двух местах статической модели. Одна поверхность
# с общим рисунком для двух кресел, тесьмы, боковых накладок и кантов.
const BACK := Rect2(3, 3, 314, 378)
const HEAD := Rect2(3, 387, 314, 122)
const STRAP := Rect2(323, 3, 58, 378)
const PLATE := Rect2(387, 3, 122, 378)
const FLAT := Rect2(408, 452, 0, 0)
const COVER := Color("938a70")
const THREAD := Color("928c7d")
const LEATHER := Color("31444b")
const RIM := Color("18212d")
const METAL := Color("98a2a0")

var _surface := SurfaceTool.new()

func apply(aircraft: Node3D, source: Node3D, from_assets: bool, weave: Texture2D) -> void:
	_glass(source, from_assets)
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 2:
		if from_assets:
			_seat(Vector3(0, 3.422, -4.856) + i * Vector3(0, 0.158, 1.458), true)
		else:
			_seat(Vector3(0, 2.559, -4.566) + i * Vector3(0, 0.092, 1.046), false)
		# Слабый тёплый свет только под стеклом. Тени для него не строим.
		var light := OmniLight3D.new()
		light.position = (Vector3(0, 3.52, -5.38) + i * Vector3(0, 0.28, 1.35) if from_assets
				else Vector3(0, 2.84, -4.94) + i * Vector3(0, 0.10, 1.045))
		light.omni_range = 0.85 if from_assets else 0.75
		light.light_specular = 0.06
		light.light_color = Color("fff4dc")
		light.light_energy = 0.62 if from_assets else 1.04
		aircraft.add_child(light)
	var cloth := StandardMaterial3D.new()
	cloth.vertex_color_use_as_albedo = true
	cloth.vertex_color_is_srgb = true
	cloth.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	cloth.texture_repeat = false
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.roughness = 0.79
	cloth.albedo_texture = weave
	_surface.set_material(cloth)
	_surface.generate_normals()
	_surface.index()
	var model := MeshInstance3D.new()
	model.name = "Upholstery"
	model.mesh = _surface.commit()
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aircraft.add_child(model)

func _glass(model: Node3D, from_assets: bool) -> void:
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count():
			var original := part.get_active_material(i) as StandardMaterial3D
			if not original or original.resource_name != "Glass":
				continue
			var glass := original.duplicate() as StandardMaterial3D
			glass.albedo_color = Color(0.36, 0.53, 0.68, 0.195 if from_assets else 0.4)
			glass.metallic = 0.28
			glass.roughness = 0.092
			glass.cull_mode = BaseMaterial3D.CULL_BACK
			glass.metallic_specular = 0.42
			part.set_surface_override_material(i, glass)

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, paint: Color, uv := FLAT) -> void:
	_surface.set_color(paint)
	var points := [a, b, c, d]
	var corners := [uv.position, Vector2(uv.end.x, uv.position.y), uv.end, Vector2(uv.position.x, uv.end.y)]
	for index in [0, 2, 1, 0, 3, 2]:
		_surface.set_uv(corners[index] / 512.0)
		_surface.add_vertex(points[index])

# Изгиб по краям и продольные складки набивки.
func _cover(p: Vector3, width: float, rise: Vector3, color: Color, atlas: Rect2, depth: float) -> void:
	var wide := 12 if atlas == HEAD else 20
	var high := 6 if atlas == HEAD else 10
	var normal := rise.cross(Vector3.RIGHT).normalized()
	var last := PackedVector3Array()
	var wall := normal * -0.050
	for j in high + 1:
		var t := float(j) / high
		var u := sin(PI * t)
		var row := PackedVector3Array()
		for i in wide + 1:
			var v := float(i) / wide
			var x := v * 2.0 - 1.0
			var arc: float = (1.0 - pow(x, 6.0)) * (1.0 - pow(t * 2.0 - 1.0, 6.0))
			var bulge := 0.70 * sqrt(maxf(0.0, arc)) + 0.15 * u * (1.0 - cos(v * TAU * 5.0))
			var side: float = width * 0.5 * x * (1.0 - 0.12 * pow(t * 2.0 - 1.0, 8.0))
			row.append(p + Vector3.RIGHT * side + rise * t + normal * depth * bulge)
			if j and i:
				var size := atlas.size / Vector2(wide, high)
				var uv := Rect2(atlas.position + size * Vector2(i - 1, high - j), size)
				_quad(row[i - 1], row[i], last[i], last[i - 1], color, uv)
				if i == wide or i == 1:
					var side_index := i if i == wide else 0
					var r := row[side_index]
					var l := last[side_index]
					_quad(r, r + wall, l + wall, l, color.darkened(0.37))
			if i and (j == 0 or j == high):
				_quad(row[i - 1], row[i - 1] + wall, row[i] + wall, row[i], color.darkened(0.35))
		last = row

func _strip(path: PackedVector3Array, across: Vector3, color: Color, atlas := FLAT) -> void:
	var uv := atlas
	uv.size.y /= float(path.size() - 1)
	for i in range(1, path.size()):
		var a := path[i - 1]
		var b := path[i]
		_quad(a - across, a + across, b + across, b - across, color, uv)
		uv.position.y += uv.size.y

func _seat(origin: Vector3, from_assets: bool) -> void:
	var mid := origin + (Vector3(0, 0.018, -0.008) if from_assets else Vector3(0, 0.017, -0.157))
	var end := Vector3(0, 0.18, 0.032) if from_assets else Vector3(0, 0.115, 0.061)
	var span := 0.304 if from_assets else 0.237
	_cover(mid + Vector3(0, -0.012, 0.009), span + 0.026, end * 1.12, RIM, FLAT, 0.019)
	_cover(mid, span, end, THREAD, HEAD, 0.041)
	var base := origin + (Vector3(0, -0.64, -0.193) if from_assets else Vector3(0, -0.352, -0.292))
	var rise := Vector3(0, 0.486, 0.264) if from_assets else Vector3(0, 0.336, 0.122)
	_cover(base, 0.502 if from_assets else 0.411, rise, COVER, BACK, 0.044)
	if from_assets:
		_cover(base + Vector3(0, -0.071, -0.352), 0.49, Vector3(0, 0.053, 0.349), COVER, BACK, 0.036)
	for s: int in [-1, 1]:
		var top := base + rise
		var dx := float(s) * (0.152 if from_assets else 0.131)
		var strip := PackedVector3Array([
			top + Vector3(dx, 0.086, 0.05),
			top + Vector3(dx, 0.046, -0.018),
			top + Vector3(dx, 0.026, -0.046),
			base + rise * 0.74 + Vector3(dx * 0.93, 0.026, -0.044),
			base + rise * 0.33 + Vector3(dx * 0.72, 0.027, -0.046),
			base + Vector3(dx * 0.58, 0.017, -0.035),
			base + Vector3(dx * 0.48, -0.001, -0.107),
		])
		if from_assets:
			strip.append(base + Vector3(dx * 0.19, -0.003, -0.20))
			strip.append(base + Vector3(dx * 0.27, -0.019, -0.272))
			strip.append(base + Vector3(dx * 0.39, -0.056, -0.348))
		_strip(strip, Vector3.RIGHT * 0.03, Color("889487"), STRAP)
		_buckle(strip[3])
		_buckle(strip[5])
		var edge := (0.286 if from_assets else 0.288) * s
		var side := base + Vector3(edge, 0.037 if from_assets else 0.161, -0.27)
		var axis := Vector3(0, 0.035, 0.506) if from_assets else Vector3(0, 0.065, 0.442)
		_arm(side, axis)

func _arm(p: Vector3, axis: Vector3) -> void:
	var w := Vector3.RIGHT * 0.036
	var a := p - w
	var b := p + w
	var c := b + axis
	var d := a + axis
	var drop := Vector3.DOWN * 0.178
	_quad(a, b, c, d, Color("869391"), PLATE)
	_quad(a, d, d + drop, a + drop, LEATHER)
	_quad(c, b, b + drop, c + drop, LEATHER)
	_quad(a, b, b + drop, a + drop, RIM)
	_quad(d, c, c + drop, d + drop, RIM)
	var lift := Vector3.UP * 0.005
	_quad(a, d, d + lift, a + lift, METAL)
	_quad(b, c, c + lift, b + lift, METAL)

func _buckle(p: Vector3) -> void:
	var left := Vector3.RIGHT * 0.036
	var up := Vector3(0, 0.017, 0.007)
	var q := p + Vector3.FORWARD * 0.008
	for inset: float in [0.0, 0.004]:
		var a := q + Vector3.FORWARD * inset
		var x := left - Vector3.RIGHT * inset
		var y := up * (1.0 - inset * 64)
		_quad(a - x + y, a + x + y, a + x - y, a - x - y, METAL if inset == 0.0 else RIM)
	q += Vector3.FORWARD * 0.006
	up *= 0.27
	_quad(q - left + up, q + left + up, q + left - up, q - left - up, METAL)
