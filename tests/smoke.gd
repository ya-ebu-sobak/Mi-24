extends SceneTree

const Smoke = preload("res://assets/scenery/smoke.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var source := Node3D.new()
	source.position = Vector3(12, 5, 8)
	source.rotation.y = 2.1
	root.add_child(source)
	var simple := Smoke.new(false)
	assert(not ResourceLoader.has_cached("res://assets/scenery/plume.png"))
	assert(not ResourceLoader.has_cached("res://assets/scenery/plume.gdshader"))
	simple.show_at(source, 3500.0)
	assert(simple._plume == null and simple._material == null and source.get_child_count() == 2)
	for item in source.get_children():
		assert(item is CPUParticles3D and item.mesh == simple._simple)
		item.free()

	var smoke := Smoke.new(true)
	assert(smoke._material.get_shader_parameter("grain") is Texture2D)
	var detached := Node3D.new()
	smoke.show_at(detached, 3500.0)
	assert(detached.get_child_count() == 0)
	detached.free()
	smoke.advance(150.0)
	assert(smoke._seconds == 0.0 and smoke._simple == null)
	smoke.show_at(source, 3500.0)
	var first := smoke._active[0]
	assert(first.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert(first.visibility_range_end == 3500.0)
	assert(first.global_basis.is_equal_approx(Basis.IDENTITY))
	assert(first.global_position.is_equal_approx(source.global_position))
	assert(first.mesh == smoke._plume and first.until == Smoke.LIFETIME)
	smoke.advance(7.5)
	smoke.advance(0.0)
	assert(smoke._seconds == 7.5)
	smoke.show_at(source, 3500.0)
	var second := smoke._active[1]
	assert(second.mesh == first.mesh and second.until - first.until == 7.5)
	smoke.advance(Smoke.LIFETIME - 7.5)
	assert(first.is_queued_for_deletion() and not first.visible)
	assert(smoke._active.size() == 1 and smoke._active[0] == second)
	smoke.advance(7.5)
	assert(smoke._active.is_empty() and smoke._seconds == 0.0)
	for i in Smoke.LIMIT + 10:
		smoke.show_at(source, 3500.0)
	await process_frame
	assert(source.get_child_count() == Smoke.LIMIT)
	smoke.clear()
	await process_frame
	assert(source.get_child_count() == 0 and smoke._active.is_empty())
	smoke.show_at(source, 3500.0)
	source.free()
	smoke.advance(0.1)
	assert(smoke._active.is_empty())
	print("SMOKE_OK")
	quit()
