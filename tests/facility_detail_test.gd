extends SceneTree
## Pass an output directory after -- for isolated approach-face close-ups.

var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Detail := preload("res://scripts/facility_detail.gd")
const Hull := preload("res://scripts/expedition_landmarks.gd")
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var render := DisplayServer.get_name() != "headless" and not args.is_empty()
	if render:
		DirAccess.make_dir_recursive_absolute(args[0])
		_setup_camera()
	for map in 4:
		var previous := 0
		for stage in 4:
			# The dummy renderer does not retain instance transforms.
			var detail := Detail.new()
			detail._layout(map, stage)
			var fingerprint := hash(detail.yard.batches)
			_check(fingerprint != previous, "Missing refit change on %d" % map)
			previous = fingerprint
			var count := 0
			for batch in detail.yard.batches:
				count += batch.size()
				for part in batch:
					var bounds: AABB = part[0] * AABB(-Vector3.ONE*0.5, Vector3.ONE)
					var near := Vector3.ZERO.clamp(bounds.position, bounds.end)
					_check(Vector2(near.x, near.y).length() >= 100, "Blocked bore on %d" % map)
			_check(count > 0 and count <= 750, "Detail instance budget on %d: %d" % [map, count])
			var hub := Node3D.new()
			root.add_child(hub)
			Detail.decorate(hub, map, stage)
			var fittings := hub.get_node("FacilityDetail")
			_check(fittings.get_child_count() in range(1, 5), "Unexpected draw count")
			for node in fittings.get_children():
				_check(node is MultiMeshInstance3D and node.visibility_range_end >= 500 and node.visibility_range_end <= 1100
					and not node.is_processing(), "Expected static, distance-limited batch")
			if render and (stage == 2 or (stage == 0 and map == 3)):
				Hull.decorate(hub, map, stage)
				await _capture(map, stage, args[0])
			hub.free()
	print("Facility detail checks: %d failures" % failures)
	quit(1 if failures else 0)


func _setup_camera() -> void:
	var camera := Camera3D.new()
	camera.fov = 43
	camera.near = 0.4
	root.add_child(camera)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("10192b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("7f97b8")
	env.ambient_light_energy = 0.4
	env.glow_enabled = true
	camera.environment = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, -45, 0)
	sun.light_energy = 2.1
	sun.light_color = Color("ffdfbd")
	root.add_child(sun)


func _capture(map: int, stage: int, output: String) -> void:
	var camera := root.get_camera_3d()
	var target: Vector3 = [Vector3(0, 278, 41), Vector3(85, -201, 32),
		Vector3(120, -76, 140), Vector3(157, 93, 51) if stage == 0 else Vector3(192, 186, 35)][map]
	var rotation := Basis(Vector3.BACK, 6*TAU/32) if map == 0 else Basis.IDENTITY
	var offset := Vector3(17, 8, 48) if map != 3 else Vector3(12, 4, 33)
	if map == 3 and stage == 2:
		offset = Vector3(17, 6, 27)
	camera.position = rotation * (target + offset)
	camera.look_at(rotation * target, rotation.y)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var path := output.path_join("facility-%d-%d.png" % [map, stage])
	_check(root.get_texture().get_image().save_png(path) == OK, "Could not save " + path)
