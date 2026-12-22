extends SceneTree
## Pass an output directory after -- on a graphical run for the terrain gallery.

var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Terrain := preload("res://scripts/field_terrain.gd")
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _clearance(map: int, p: Vector3, radius: float) -> void:
	var where := "M%d at %s" % [map+1, p]
	_check(p.length()-radius > 1200 and p.length()+radius < 3750, "Outside field " + where)
	_check(p.distance_to(ExpeditionSites.HUBS[map]) > radius+500, "Hub " + where)
	_check(p.distance_to(ExpeditionSites.RELAYS[map]) > radius+220, "Relay " + where)
	for slot in ExpeditionSites.SLOTS:
		_check(p.distance_to(ExpeditionSites.CATALOG[map][slot][1]) > radius+220, "Survey " + where)
	for step in Story.STEPS:
		if step.get("map") != map or not step.has("position"):
			continue
		var point: Vector3 = step.position
		var margin := 220.0 + (108.0 if step.get("drift", false) else 0.0)
		_check(p.distance_to(point) > radius+margin, step.id + " " + where)
		for next: Vector3 in step.get("route", []):
			var nearest := Geometry3D.get_closest_point_to_segment(p, point, next)
			_check(p.distance_to(nearest) > radius+margin, "Route " + where)
			point = next


func _run() -> void:
	var render := DisplayServer.get_name() != "headless"
	var output := ""
	var camera := Camera3D.new()
	camera.fov = 52
	camera.far = 15000
	root.add_child(camera)
	if render and OS.get_cmdline_user_args().size():
		output = OS.get_cmdline_user_args()[0]
		DirAccess.make_dir_recursive_absolute(output)
		var lights := Node3D.new()
		root.add_child(lights)
		SectorVisuals.environment_lighting(lights)
	for map in 4:
		var parent := Node3D.new()
		root.add_child(parent)
		Terrain.build(parent, map, false)
		var body := parent.get_child(0) as StaticBody3D
		_check(parent.get_child_count() == 1 and body.position == SectorMaps.origin(map), "Physics root")
		var count := body.get_child_count()
		_check(count > 0 and count <= 48, "Obstacle budget")
		for c: CollisionShape3D in body.get_children():
			var radius: float = c.shape.radius if map == 1 else c.shape.size.length()*0.5
			_clearance(map, c.position, radius)
			if map == 1:
				for i in c.get_index():
					var other := body.get_child(i) as CollisionShape3D
					_check(c.position.distance_to(other.position) > radius+other.shape.radius+30, "Rock spacing")
		Terrain.build(parent, map, true)
		var art := parent.get_child(1) as Node3D
		_check(art.position == body.position and art.get_child_count() in [1, 2, 3], "Visual batch budget")
		_check(parent.find_children("*", "CollisionShape3D", true, false).size() == count, "Extra physics")
		if render and map == 1:
			for i in count:
				var batch: MultiMesh = art.get_child(i%3).multimesh
				var center := batch.get_instance_transform(i/3)*batch.mesh.get_aabb().get_center()
				_check(center.distance_to(body.get_child(i).position) < 0.01, "Rock centre")
		elif render:
			for node: MultiMeshInstance3D in art.get_children():
				var batch := node.multimesh
				for i in batch.instance_count:
					var bounds := batch.get_instance_transform(i)*batch.mesh.get_aabb()
					var covered := false
					for collider: CollisionShape3D in body.get_children():
						var size: Vector3 = collider.shape.size
						var hull := AABB(collider.position-size*0.5, size)
						if hull.grow(8).encloses(bounds):
							covered = true
							break
					_check(covered, "Detached panel M%d %s" % [map+1, bounds])
		if output:
			var target: Vector3 = body.get_child([6, 16, 4, 7][map]).global_position
			camera.position = target + [Vector3(-214, 178, 391), Vector3(-315, 185, 515),
				Vector3(-275, 217, -473), Vector3(497, 163, 691)][map]
			camera.look_at(target)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png(output.path_join("terrain-%d.png" % map)) == OK, "Save gallery")
		parent.free()
	print("Field terrain checks: %d failures" % failures)
	quit(1 if failures else 0)
