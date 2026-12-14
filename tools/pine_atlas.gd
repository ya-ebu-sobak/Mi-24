extends SceneTree

# Перерисовать атлас из корня проекта:
# godot --headless -s res://tools/pine_atlas.gd
# Слева крона сверху и кора в углу, справа два боковых силуэта.
const PATH := "res://assets/scenery/needle.png"
const SCALE := 2
const REACH := [0.53, -0.72, 0.98, -0.98, 0.52, -0.30, 0.18]
var rng := RandomNumberGenerator.new()
var image := Image.create_empty(1024 * SCALE, 512 * SCALE, false, Image.FORMAT_RGBA8)
var left := 0
var right := 512

func _initialize() -> void:
	rng.seed = 425715
	_crown()
	_side(512)
	_side(768)
	for x in [512, 768]:
		left = x
		right = x + 256
		for i in 5:
			var axis := Vector2(rng.randf_range(15, 32) * (1 if i % 2 else -1), rng.randf_range(-14, 6))
			var start := Vector2(x + 128, rng.randf_range(84, 132))
			_branch(start, axis, 12, Color("607437"), 0.24)
	image.fix_alpha_edges()
	image.resize(1024, 512, Image.INTERPOLATE_BILINEAR)
	_bark()
	image.fix_alpha_edges()
	var status := image.save_png(PATH)
	if status != OK:
		push_error("Не удалось сохранить атлас хвои. " + error_string(status))
		quit(1)
		return
	print("PINE_OK")
	quit()

func _stroke(a: Vector2, b: Vector2, base: float, end: float, color: Color) -> void:
	var steps := maxi(1, ceili(a.distance_to(b) * SCALE))
	for j in steps + 1:
		var u := float(j) / steps
		var p := Vector2i((a.lerp(b, u) * SCALE).round())
		var r := int(lerpf(base, end, u) * SCALE)
		if p.x - r < (left + 3) * SCALE or p.x + r >= (right - 3) * SCALE:
			continue
		if p.y - r < 3 * SCALE or p.y + r >= 509 * SCALE:
			continue
		image.fill_rect(Rect2i(p.x - r, p.y - r, 2 * r + 1, 2 * r + 1), color)

func _shade(c: Color, light: float) -> Color:
	return Color(c.r * light, c.g * light, c.b * light)

# Ветки чередуются по сторонам, к кончику хвоя становится светлее.
func _branch(origin: Vector2, direction: Vector2, span: float, color: Color, sun: float) -> void:
	var n := direction.normalized()
	var side := Vector2(n.y, -n.x)
	_stroke(origin, origin + direction, span * 0.13, 0, _shade(color, 0.54))
	var count := maxi(6, roundi(direction.length() * 0.46))
	for i in count:
		var u := float(i) / count
		var a := origin + direction * u
		var d := span * pow(1.0 - u, 0.64) * rng.randf_range(0.61, 1.28) + 1.0
		var flip := 1.0 if i % 2 == 0 else -1.0
		var b := a + side * d * flip + n * d * rng.randf_range(0.48, 1.36)
		var tone := _shade(color, rng.randf_range(0.71, 1.14) * lerpf(0.67, 1.19, u))
		_stroke(a, b, maxf(0.6, d * 0.08), 0.55, tone)
		for j in maxi(4, int(d * 0.61)):
			var pos := a.lerp(b, rng.randf())
			var needle := n.rotated(rng.randf_range(-1.25, 1.25)) * rng.randf_range(0.08, 0.32) * span
			var brightness := rng.randf_range(0.7, 1.28) + sun * maxf(0, -needle.y / maxf(needle.length(), 1))
			_stroke(pos, pos + needle, rng.randf_range(0.45, 1.52), 0, _shade(tone, brightness))

func _crown() -> void:
	var center := Vector2(256, 256)
	for level in 3:
		var count := 13 - level * 3
		for j in count:
			var angle := TAU * (j + rng.randf_range(-0.28, 0.28)) / count + 1.86 * level
			var d := Vector2.from_angle(angle)
			var length := (218.0 - level * 57.0) * rng.randf_range(0.77, 1.03)
			var tone := Color("40572f").lerp(Color("718442"), level * 0.28)
			_stroke(center, center + d * length, 3.2, 0.6, _shade(tone, 0.65))
			for k in 13:
				var t := (k + 2) / 15.0
				var a := center + d * (length - 36.0) * t
				var dir := d.rotated((1.0 if k % 2 else -1.0) * rng.randf_range(0.13, 0.82))
				var b := dir * rng.randf_range(28, 65) * (1.18 - t * 0.43)
				var width := rng.randf_range(9, 16)
				var light := rng.randf_range(0.82, 1.28) * (0.82 + 0.38 * t)
				_branch(a, b, width, _shade(tone, light), 0.23)
	for j in 6:
		_branch(center, Vector2.from_angle(j * TAU / 6) * 47, 15, Color("7a8c49"), 0.21)

func _side(x: int) -> void:
	left = x
	right = x + 256
	var base := Vector2(x + 128, 420)
	var up := Vector2(x + 128, 20)
	_stroke(base, up, 3.2, 0.2, Color("513d2a"))
	for level in 16:
		var t := level / 16.0
		var y := base.lerp(up, t).y
		var length := 113.0 * pow(1.0 - t, 0.71)
		for j in REACH.size():
			var u: float = REACH[j]
			var a := Vector2(x + 128 + rng.randf_range(-2, 2), y + rng.randf_range(-13, 9))
			var b := Vector2(length * u * rng.randf_range(0.75, 1.05), length * rng.randf_range(0.08, 0.41) - 11.0 * t)
			var tone := Color("3a5031").lerp(Color("758740"), t * 0.62 + j * 0.038)
			_branch(a, b, lerpf(20, 4, t), _shade(tone, rng.randf_range(0.77, 1.25)), 0.30)
	_branch(Vector2(x + 128, 42), Vector2(0, -36), 7, Color("6a8342"), 0.23)

func _bark() -> void:
	var base := Color("825f42")
	image.fill_rect(Rect2i(3, 3, 61, 90), base)
	for i in 380:
		var x := rng.randi_range(4, 60)
		var y := rng.randi_range(3, 83)
		var chip := Rect2i(x, y, rng.randi_range(1, 3), rng.randi_range(3, 11))
		image.fill_rect(chip, _shade(base, rng.randf_range(0.49, 1.16)))
