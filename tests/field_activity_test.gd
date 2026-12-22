extends SceneTree
## On a graphical run pass an output directory after -- for the activity gallery.

var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Activity := preload("res://scripts/field_activity.gd")
const Kit := preload("res://scripts/expedition_landmarks.gd")
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	_run.call_deferred()


func _check_motion(batch: MultiMesh, map: int) -> void:
	for i in batch.instance_count:
		var frame := batch.get_instance_transform(i)
		var data := batch.get_instance_custom_data(i)
		var path := frame.basis * Vector3(data.r, data.g, data.b)
		var box := batch.mesh.get_aabb()
		if map == 0:
			box = AABB(Vector3(-1.35, -0.5, -0.5), Vector3(2.7, 1, 1))
		var start := frame * box
		var sweep := start.merge(AABB(start.position + path, start.size))
		if map == 2 and data.a > 1.5:
			var spread := Vector3(34, 53, 23)
			sweep = AABB(sweep.position - spread, sweep.size + spread*2)
		var nearest := Vector3.ZERO.clamp(sweep.position, sweep.end)
		if Vector2(nearest.x, nearest.y).length() < 100.0 or path.is_zero_approx() \
				or not AABB(Vector3.ONE * -460, Vector3.ONE * 920).encloses(sweep):
			push_error("Activity %d, part %d outside limits %s" % [map, i, sweep])
			failures += 1


func _run() -> void:
	var graphical := DisplayServer.get_name() != "headless"
	var gallery := graphical and OS.get_cmdline_user_args().size() > 0
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 43
	camera.far = 4000
	if gallery:
		DirAccess.make_dir_recursive_absolute(OS.get_cmdline_user_args()[0])
		SectorVisuals.environment_lighting(camera)
	for map in 4:
		var partial := 0
		for stage in 4:
			var yard := Node3D.new()
			root.add_child(yard)
			Activity.decorate(yard, map, stage)
			if yard.get_child_count() != mini(stage, 1):
				failures += 1
			if stage:
				var node := yard.get_child(0) as MultiMeshInstance3D
				var batch := node.multimesh
				yard.hide()
				if node.is_visible_in_tree() or node.is_processing() or batch.instance_count == 0 \
						or batch.instance_count > 200 or node.material_override.get_shader_parameter("stage") != stage:
					failures += 1
				yard.show()
				if map in [1, 2]:
					var finish := node.material_override as ShaderMaterial
					if not finish.get_shader_parameter("weather") or not finish.get_shader_parameter("plating"):
						push_error("Missing surface maps for moving machinery on map %d" % map)
						failures += 1
				if stage == 1:
					partial = batch.instance_count
				if stage == 2 and batch.instance_count <= partial:
					failures += 1
				if graphical:
					_check_motion(batch, map)
			if gallery:
				Kit.decorate(yard, map, stage)
				var target: Vector3 = [Vector3(0, 290, 190), Vector3(0, -184, 0),
					Vector3(0, -188, 0), Vector3(0, 21, 0)][map]
				camera.position = target + [Vector3(340, 117, 266), Vector3(115, 146, 476),
					Vector3(150, 195, 823), Vector3(339, 121, 1050)][map]
				camera.look_at(target)
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				var file := "activity-%d-%d.png" % [map, stage]
				if root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join(file)) != OK:
					failures += 1
			yard.free()
	print("Field activity failures: ", failures)
	quit(1 if failures else 0)
