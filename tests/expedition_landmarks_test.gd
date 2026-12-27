extends SceneTree
## Pass an output directory after -- on a graphical run to render the refit gallery.

var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Landmarks := preload("res://scripts/expedition_landmarks.gd")
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	_run.call_deferred()


func _check(bounds: AABB, map: int) -> void:
	var nearest := Vector3.ZERO.clamp(bounds.position, bounds.end)
	if Vector2(nearest.x, nearest.y).length() < 100.0 \
			or not AABB(Vector3.ONE * -460, Vector3.ONE * 920).encloses(bounds):
		failures += 1
		push_error("Sector %d outside limits: %s" % [map, bounds])


func _check_lighting(yard: Node3D, map: int) -> void:
	var lamps := yard.find_children("*", "OmniLight3D", false, false)
	if lamps.is_empty() or lamps.size() > 4:
		push_error("Missing or excessive work lights in sector %d" % map)
		failures += 1
	for light: OmniLight3D in lamps:
		if light.shadow_enabled or not light.distance_fade_enabled or light.omni_range > 160:
			push_error("Unbounded work light in sector %d" % map)
			failures += 1
	if map == 1:
		var rocks := 0
		for child in yard.get_children():
			if child is MeshInstance3D and child.name.begins_with("Sandstone"):
				rocks += 1
				var ore := child.material_override as ShaderMaterial
				if not ore or ore.shader != preload("res://shaders/sandstone.gdshader") or not ore.get_shader_parameter("relief") is Texture2D:
					push_error("Extraction rock lost its sculpted relief")
					failures += 1
		if rocks < 2:
			push_error("Missing captured asteroid")
			failures += 1


func _run() -> void:
	var render := DisplayServer.get_name() != "headless"
	var output := ""
	var camera := Camera3D.new()
	camera.fov = 43
	camera.near = 10.0
	camera.far = 4000
	root.add_child(camera)
	if render and OS.get_cmdline_user_args().size() > 0:
		output = OS.get_cmdline_user_args()[0]
		DirAccess.make_dir_recursive_absolute(output)
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("10192b")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("7f97b8")
		env.ambient_light_energy = 0.3
		env.glow_enabled = true
		camera.environment = env
		for main in [true, false]:
			var sun := DirectionalLight3D.new()
			sun.rotation_degrees = Vector3(-30, -45, 0) if main else Vector3(25, 145, 0)
			sun.light_energy = 2.1 if main else 0.3
			sun.light_color = Color("ffdfbd") if main else Color("6e9edb")
			root.add_child(sun)
	for map in 4:
		var boxes := Landmarks.boxes(map)
		for bounds in boxes:
			_check(bounds, map)
		var previous := -1
		for stage in 4:
			for visuals in [false, true]:
				var yard := Node3D.new()
				root.add_child(yard)
				Landmarks.build(yard, map, stage, visuals)
				var body := yard.get_child(0) as StaticBody3D
				if boxes.is_empty() or body.get_child_count() != boxes.size() or (not visuals and yard.get_child_count() != 1):
					failures += 1
				for i in boxes.size():
					var collider := body.get_child(i) as CollisionShape3D
					if not collider.position.is_equal_approx(boxes[i].get_center()) or not collider.shape.size.is_equal_approx(boxes[i].size):
						failures += 1
				if visuals:
					_check_lighting(yard, map)
					var fingerprint := 0
					for node in yard.get_children():
						if node is MultiMeshInstance3D:
							var batch: MultiMesh = node.multimesh
							fingerprint = hash([fingerprint, batch.buffer])
							if render:
								for j in batch.instance_count:
									_check(batch.get_instance_transform(j) * batch.mesh.get_aabb(), map)
						elif node != body:
							var parts: Array[Node] = node.find_children("*", "MeshInstance3D", true, false)
							if node.name.begins_with("Sandstone"):
								parts.append(node)
							for mesh in parts:
								var rock_bounds := AABB(mesh.global_position, Vector3.ZERO)
								for vertex in mesh.mesh.get_faces():
									rock_bounds = rock_bounds.expand(mesh.global_transform * vertex)
								_check(rock_bounds, map)
					if yard.get_child_count() < 3 or (render and fingerprint == previous):
						failures += 1
					previous = fingerprint
					if output:
						var target := Vector3.DOWN * 189 if map == 2 else Vector3.ZERO
						camera.position = target + [Vector3(370, 278, 1170), Vector3(330, 533, 920),
							Vector3(523, 356, 742), Vector3(410, 187, 1050)][map]
						camera.look_at(target)
						await RenderingServer.frame_post_draw
						await RenderingServer.frame_post_draw
						var path := output.path_join("landmark-%d-%d.png" % [map, stage])
						if root.get_texture().get_image().save_png(path) != OK:
							failures += 1
				yard.free()
	print("Landmark checks: %d failures" % failures)
	quit(1 if failures else 0)
