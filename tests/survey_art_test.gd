extends SceneTree
## On a graphical run, pass a PNG path after -- to save a contact sheet.

var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Art := preload("res://scripts/survey_art.gd")
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	_run.call_deferred()


func _check(bounds: AABB, id: int) -> void:
	var nearest := Vector3.ZERO.clamp(bounds.position, bounds.end)
	var farthest := bounds.position.abs().max(bounds.end.abs())
	if nearest.length() < 45 or farthest.length() > 200:
		push_error("Survey %d outside limits %s" % [id, bounds])
		failures += 1


func _collision(site: Node3D, id: int) -> Array[AABB]:
	var bounds: Array[AABB] = []
	for child in site.find_children("*", "CollisionShape3D", true, false):
		var collider := child as CollisionShape3D
		if not collider.get_parent() is StaticBody3D or collider.global_basis != Basis.IDENTITY:
			failures += 1
		var size: Vector3
		if collider.shape is SphereShape3D:
			size = Vector3.ONE*collider.shape.radius*2
		elif collider.shape is BoxShape3D:
			size = collider.shape.size
		else:
			failures += 1
		var box := AABB(collider.global_position-size*0.5, size)
		_check(box, id)
		bounds.append(box)
	return bounds


func _run() -> void:
	var graphical := DisplayServer.get_name() != "headless"
	var gallery := graphical and OS.get_cmdline_user_args().size() > 0
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 52
	var sheet := Image.create_empty(1600, 1500, false, Image.FORMAT_RGB8)
	if gallery:
		SectorVisuals.environment_lighting(camera)
	for id in 17:
		var site := Node3D.new()
		root.add_child(site)
		if id == 16:
			Art.relay(site)
		else:
			var server := Node3D.new()
			root.add_child(server)
			Art.build(server, id >> 2, id % 4, false)
			Art.build(site, id >> 2, id % 4, true)
			var shapes := _collision(server, id)
			if shapes.is_empty() or shapes.size() > 5 or shapes != _collision(site, id) or server.get_child_count() != 1:
				failures += 1
			server.free()
		var batches := 0
		for node in site.get_children():
			if node is MultiMeshInstance3D:
				batches += 1
				if graphical:
					var batch: MultiMesh = node.multimesh
					for i in batch.instance_count:
						_check(batch.get_instance_transform(i) * batch.mesh.get_aabb(), id)
		if batches == 0 or batches > 4:
			failures += 1
		for mesh in site.find_children("*", "MeshInstance3D", true, false):
			var bounds := AABB(mesh.global_position, Vector3.ZERO)
			for vertex in mesh.mesh.get_faces():
				bounds = bounds.expand(mesh.global_transform*vertex)
			_check(bounds, id)
		if gallery:
			var target := Vector3.ZERO if id == 16 else Art.ORIGIN
			camera.position = target+Vector3(47, 33, 155)
			camera.look_at(target)
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			var w := roundi(frame.get_height()*4.0/3.0)
			frame = frame.get_region(Rect2i((frame.get_width()-w) >> 1, 0, w, frame.get_height()))
			frame.resize(400, 300, Image.INTERPOLATE_LANCZOS)
			frame.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(frame, Rect2i(0, 0, 400, 300), Vector2i(id%4*400, (id >> 2)*300))
		site.free()
	if gallery and sheet.save_png(OS.get_cmdline_user_args()[0]) != OK:
		failures += 1
	print("Survey art failures: ", failures)
	quit(1 if failures else 0)
