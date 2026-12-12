extends SceneTree
const World=preload("res://world.gd")
func _initialize():call_deferred('run')
func run():
	var w=World.new()
	root.add_child(w)
	w.set_process(false)
	var t=Time.get_ticks_msec()
	w.build(12345)
	print("BUILD ",Time.get_ticks_msec()-t)
	for n in w.get_children():
		if n is WorldEnvironment:n.environment.fog_enabled=false
		if n is MeshInstance3D and n.mesh is PlaneMesh:
			n.mesh.size=Vector2(115200,115200)
			n.mesh.material.transparency=BaseMaterial3D.TRANSPARENCY_DISABLED
	w._chunk_queue.clear()
	for i in w.CHUNKS:
		for j in w.CHUNKS:w._chunk_queue.append(Vector2i(i,j))
	while not w._chunk_queue.is_empty():w._process(.016)
	var cam=Camera3D.new()
	root.add_child(cam)
	cam.near=100
	cam.far=100000
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=25800
	cam.position=Vector3(0,38000,30000)
	cam.look_at(Vector3.ZERO)
	for i in 4:await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://smooth0.png")
	cam.projection=Camera3D.PROJECTION_PERSPECTIVE
	cam.fov=44
	cam.position=Vector3(10500,6500,-1600)
	cam.look_at(Vector3(3000,0,-5800))
	for n in w.get_children():
		if n is WorldEnvironment:
			n.environment.fog_enabled=true
			n.environment.fog_density=.000009
	for i in 5:await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://smooth1.png")
	quit()
