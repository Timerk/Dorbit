extends SceneTree
## Check the imported glass, the physical reeds and the passable orbital road.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))
var failures := 0


func _initialize() -> void:
	if TestProfile.guard(self):
		run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	for kind: String in Frontier.COMPACT:
		check_fit(kind)
	check_probe()
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	await process_frame
	sector.set_process(false)
	sector.set_physics_process(false)
	sector.activate_map(3)
	var field := sector.get_node("Map4Backdrop/Frontier") as Frontier
	field.set_process(false)
	check(field.global_transform.is_equal_approx(Transform3D(Basis.IDENTITY, SectorMaps.origin(3))),
		"Frontier is built in flight metres")
	check(field.find_children("*", "CollisionObject3D", true, false).is_empty(), "Scenery adds no physics")
	check_placement(field, sector.get_node("Map4Rocks"))
	check_ground(sector)
	check_quality(field)
	check_target(sector, field)
	if not RenderPipeline.cinematic():
		check_grade(sector)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	sector.queue_free()
	await process_frame
	print("Frontier: %d failures" % failures)
	quit(1 if failures else 0)


func check_grade(sector: Sector) -> void:
	var env := (sector.get_node("WorldEnvironment") as WorldEnvironment).environment
	var grade := sector.settings.color_grade
	check(env.adjustment_color_correction == RenderPipeline.grade_lut(false, grade, true),
		"Frontier keeps neutral shadows in Compatibility")
	sector.settings.color_grade = not grade
	sector.apply_graphics(false)
	check(env.adjustment_color_correction == RenderPipeline.grade_lut(false, not grade, true),
		"The live grade toggle retains the ash sky")
	sector.activate_map(0)
	check(env.adjustment_color_correction == RenderPipeline.grade_lut(false, not grade),
		"Leaving Frontier restores the normal Compatibility colours")


func check_fit(kind: String) -> void:
	var mesh := Frontier.body(kind)
	var faces := mesh.generate_triangle_mesh()
	var reach := 0.0
	for point: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		reach = maxf(reach, point.length())
	# Sample the entire surface, including the deepest conchoidal cuts.
	var mean := 0.0
	var minimum := 1.0
	for i in 200:
		var y := 1.0 - 2.0 * (i + 0.5) / 200.0
		var radial := sqrt(1.0 - y * y)
		var direction := Vector3(cos(i * 2.399963) * radial, y, sin(i * 2.399963) * radial)
		var hit := faces.intersect_ray(direction * 2.0, -direction)
		var depth := (hit["position"] as Vector3).length() if not hit.is_empty() else 0.0
		minimum = minf(minimum, depth)
		mean += depth / 200.0
	print("%s reach %.3f, mean %.3f, minimum %.3f" % [kind, reach, mean, minimum])
	check(reach <= 1.0 and reach > 0.98 and mean > 0.78 and minimum > 0.55,
		kind + " must fill its collision sphere without protruding")


func check_probe() -> void:
	check(BrowserWarmup.probe_factories.count(Frontier.warm_probe) == 1, "Warm the Frontier shaders exactly once")
	var sample := Frontier.warm_probe()
	var warmed := {}
	for part: GeometryInstance3D in sample.get_children():
		warmed[(part.material_override as ShaderMaterial).shader] = true
	for finish: ShaderMaterial in [Frontier.material("core"), Frontier.material("core", true),
			Frontier.material("structure"), Frontier.material("far")]:
		check(warmed.has(finish.shader), "Missing warmup for " + finish.shader.resource_path)
	sample.free()


func check_ground(sector: Sector) -> void:
	var rocks := sector.get_node("Map4Rocks")
	check(rocks.get_child_count() == 24, "All 24 physical asteroids must be dressed")
	for i in rocks.get_child_count():
		var rock := rocks.get_child(i) as MeshInstance3D
		var body := sector.map_terrain[3].get_child(i) as StaticBody3D
		var radius := (body.get_child(0).shape as SphereShape3D).radius
		var kind: String = Frontier.COMPACT[i % Frontier.COMPACT.size()]
		check(rock.global_position.is_equal_approx(body.global_position)
			and rock.scale.is_equal_approx(Vector3.ONE * radius)
			and rock.mesh == Frontier.body(kind) and rock.material_override == Frontier.material(kind),
			"Physical rock %d stays solid and aligned" % i)
	var reeds := sector.get_node("Field3/FieldDebris/Spindles") as MultiMeshInstance3D
	check(reeds.multimesh.instance_count == 10 and reeds.multimesh.mesh == Frontier.body("spindle")
		and (reeds.material_override as ShaderMaterial).get_shader_parameter("solid"),
		"The physical reeds do not crumble")
	check(sector.get_node("Field3/Hub/Spindles").multimesh.instance_count == 8,
		"Meridian Relay uses the same eight resonator mounts")


func check_placement(field: Frontier, physical: Node3D) -> void:
	var lines := OuterPatrol.routes(3)
	var nearest := INF
	for part: MeshInstance3D in field.find_children("*", "MeshInstance3D", true, false):
		var bounds := part.transform * part.get_aabb()
		# A passable shell must never hide an actual collision sphere.
		for solid: MeshInstance3D in physical.get_children():
			var margin := solid.scale.x + 8.0
			if not bounds.grow(margin).has_point(solid.position):
				continue
			var distance := INF
			for vertex: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				distance = minf(distance, (part.transform * vertex).distance_to(solid.position))
			check(distance > margin, "%s obscures physical rock %d" % [part.name, solid.get_index()])
		if OuterPatrol.route_distance(bounds.get_center(), lines) > bounds.size.length() * 0.5 + 65.0:
			continue
		var gap := INF
		for point: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			gap = minf(gap, OuterPatrol.route_distance(part.transform * point, lines))
		nearest = minf(nearest, gap)
		check(gap > 40.0, "%s is only %.1f m from a route" % [part.name, gap])
	print("Nearest route clearance %.2f m" % nearest)
	if DisplayServer.get_name() != "headless":
		# The dummy renderer does not retain MultiMesh transforms.
		for layer in field.fine:
			for i in layer.multimesh.instance_count:
				var pose := layer.multimesh.get_instance_transform(i)
				check(OuterPatrol.route_distance(pose.origin, lines) > 40.0 + pose.basis.x.length() * 1.7,
					"All loose fragments stay outside the flight corridors")


func check_quality(field: Frontier) -> void:
	var settings := GameSettings.new()
	var counts: Array[int] = []
	for level in GameSettings.PRESET_NAMES.size():
		settings.apply_preset(level)
		field.apply(settings)
		# Entering the clearance radius swaps materials. The grain must match
		# across the swap, including after a graphics change in flight.
		for kind: String in Frontier.ROCKS:
			for passable in [false, true]:
				var finish := Frontier.material(kind, passable)
				check(finish.get_shader_parameter("stone_mask") is Texture2D
					and finish.get_shader_parameter("close_grain") == (settings.effects_quality >= 2),
					"%s has the correct close detail on %s" % [kind, GameSettings.PRESET_NAMES[level]])
		var shown := 0
		for layer in field.fine:
			var batch := layer.multimesh
			shown += batch.instance_count if batch.visible_instance_count < 0 else batch.visible_instance_count
		counts.append(shown)
		check(field.get_node("Span").visible and field.get_node("Grip").visible
			and field.rocks.all(func(part: MeshInstance3D) -> bool: return part.visible),
			"Every preset retains the ring, the grip and the large rocks")
	check(counts[0] < counts[-1] and counts[-1] < 800, "Low thins the rubble")


func check_target(sector: Sector, field: Frontier) -> void:
	var foe := sector.aliens.values()[0] as Alien
	sector.target = foe
	field._process(0.0)
	var p := foe.global_position
	check(field.focus == Vector4(p.x, p.y, p.z, 1.0), "Target is tracked in world space")
	for finish: ShaderMaterial in [Frontier.material("structure"), Frontier.material("core", true), Frontier.material("far")]:
		check(finish.get_shader_parameter("sightline") == field.focus, "The shot clears every passable finish")
	for kind: String in Frontier.ROCKS:
		check(Frontier.material(kind, true).get_shader_parameter("shell_half") == Frontier.body(kind).get_aabb().size * 0.5,
			"%s clears as a whole once the camera is inside it" % kind)
	# The plates of the far ring stand metres apart. Keep the lens inside the arm's margin.
	for map in [1, 2, 3]:
		var near := SectorBackdrop.camera_near(map)
		var half := tan(deg_to_rad(Pilot.BOOST_FOV) * 0.5)
		check(near > 0.2 and near * Vector3(half * 16.0 / 9.0, half, 1.0).length() < sector.player.arm.margin,
			"The M%d near plane separates far plates without cutting into walls" % (map + 1))
	sector.target = null
	field._process(0.0)
	var rock := field.rocks[0]
	field.open_up(rock.global_position)
	check(field.focus == Vector4.ZERO and rock.material_override == Frontier.material("core", true),
		"Clearing the target leaves the camera path open")
	field.open_up(rock.global_position + Vector3.UP * 500.0)
	check(rock.material_override == Frontier.material("core"), "A distant rock uses the opaque finish")
