extends SceneTree

# godot --headless -s tools/plume_noise.gd
# Сохраняем бесшовный шум один раз, без генерации при загрузке мира.
func _initialize() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 752
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.052
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.56
	var grain := noise.get_seamless_image(128, 128, false, false, 0.2)
	var result := grain.save_png("res://assets/scenery/plume.png")
	if result == OK:
		print("PLUME_NOISE_OK")
	quit(0 if result == OK else 1)
