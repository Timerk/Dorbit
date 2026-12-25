extends SceneTree
## Ashfall wrecks clear the flight lanes. Physical iron and engine banks stay solid.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	fitted_rocks()
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	await process_frame
	sector.set_process(false)
	sector.set_physics_process(false)
	check(not sector.has_node("Map3Backdrop"), "Ashfall scenery loads on first visit")
	sector.activate_map(2)
	var yard := sector.get_node_or_null("Map3Backdrop/BreakingYard") as BreakingYard
	check(yard != null, "M3 builds the breaking yard")
	if yard:
		check_salvage_approach(yard)
		physical_rocks(sector)
		engine_banks(sector)
		presets_and_target(sector, yard)
		if DisplayServer.get_name() != "headless":
			await lighting(yard)
	sector.queue_free()
	await process_frame
	print("Breaking yard: %d failures" % failures)
	quit(1 if failures else 0)


## A rock drawn for a physical sphere fills it and never reaches past it.
func fitted_rocks() -> void:
	for i in 3:
		var kind := "slag-%d" % i
		var distant := BreakingYard.body(kind + "-far")
		check(distant.surface_get_array_index_len(0) <= 320 * 3, "Distant slag stays within the belt budget")
		var mesh := BreakingYard.body(kind)
		var faces := mesh.generate_triangle_mesh()
		var reach := 0.0
		var mean := 0.0
		var hollow := 1.0
		for point: Vector3 in mesh.get_faces():
			reach = maxf(reach, point.length())
		for sample in 200:
			var y := 1.0 - 2.0 * (sample + 0.5) / 200.0
			var direction := Vector3(cos(sample * 2.399963) * sqrt(1.0 - y * y), y, sin(sample * 2.399963) * sqrt(1.0 - y * y))
			var hit := faces.intersect_ray(direction * 2.0, -direction)
			var depth := (hit["position"] as Vector3).length() if not hit.is_empty() else 0.0
			hollow = minf(hollow, depth)
			mean += depth / 200.0
		print("%s: reach %.3f, mean surface %.3f, deepest %.3f" % [kind, reach, mean, hollow])
		check(reach <= 1.001, "%s stays inside its collision sphere at any angle" % kind)
		check(mean > 0.78 and hollow > 0.55, "%s fills its collision sphere" % kind)


func physical_rocks(sector: Sector) -> void:
	var rocks := sector.get_node("Map3Rocks")
	check(rocks.get_child_count() == 24, "M3 keeps its 24 physical asteroids")
	for index in 24:
		var body := sector.map_terrain[2].get_child(index) as StaticBody3D
		var rock := rocks.get_child(index) as MeshInstance3D
		check(rock.global_position.is_equal_approx(body.global_position)
			and is_equal_approx(rock.global_basis.x.length(), (body.get_child(0).shape as SphereShape3D).radius),
			"Asteroid %d is centred on its collider and has its size" % index)
		check(rock.material_override == BreakingYard.slag(false) and rock.mesh == BreakingYard.body("slag-%d" % (index % 3)),
			"Physical asteroids never crumble: they look as solid as they are")


func check_salvage_approach(yard: BreakingYard) -> void:
	check(yard.global_transform.is_equal_approx(Transform3D(Basis.IDENTITY, SectorMaps.origin(2))),
		"The broken fleet stays aligned with the gate lanes in flight metres")
	var arrival := SectorMaps.arrival(2, 1, 2)
	var inward := arrival.direction_to(SectorMaps.origin(2))
	var right := inward.cross(Vector3.UP).normalized()
	var routes := OuterPatrol.routes(2)
	var closest := INF
	var count := 0
	var triangles := 0
	var collars := 0
	for part: MeshInstance3D in yard.find_children("*", "MeshInstance3D", true, false):
		count += 1
		if part.mesh == BreakingYard.body("ribs"):
			collars += 1
		triangles += part.mesh.surface_get_array_index_len(0) / 3
		check(part.material_override == yard.alloy, "%s shares the passable steel finish" % part.name)
		var bounds := part.transform * part.get_aabb()
		var clearance := OuterPatrol.route_distance(bounds.get_center(), routes) - bounds.size.length() * 0.5
		if clearance > 90.0 and part.name not in [&"Forecastle", &"Ribs"]:
			continue
		var left_edge := INF
		var right_edge := -INF
		for vertex: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var point := part.global_transform * vertex - arrival
			var angle := atan2(point.dot(right), point.dot(inward))
			left_edge = minf(left_edge, angle)
			right_edge = maxf(right_edge, angle)
			closest = minf(closest, OuterPatrol.route_distance(part.transform * vertex, routes))
		if part.name == &"Forecastle":
			check(left_edge > deg_to_rad(-32) and right_edge < 0 and right_edge - left_edge > deg_to_rad(15),
				"The carrier bow clears the objective on the left at the M2 arrival")
		if part.name == &"Ribs":
			var depth := (part.global_position - arrival).dot(inward)
			check(depth > 100.0 and depth < 250.0 and left_edge > 0.0 and right_edge - left_edge > deg_to_rad(15),
				"The first arch frames the right side at approach distance")
	print("Yard: %d meshes, %d triangles, nearest vertex to a route %.1f m" % [count, triangles, closest])
	check(collars == 1, "The socketed arch marks the M2 approach alone")
	check(count >= BreakingYard.WRECKS.size() and count < 70 and triangles < 220000, "Bounded clusters of wreckage")
	check(closest > 40.0, "Wrecks leave the flight routes open")
	check(yard.has_node("Forecastle") and yard.has_node("Stern"), "Both halves of the carrier mark the crossing")


func engine_banks(sector: Sector) -> void:
	var field := sector.get_node("Field2/FieldDebris")
	var bank := field.get_child(0) as MultiMeshInstance3D
	check(bank.multimesh.mesh == BreakingYard.body("bank") and bank.multimesh.instance_count == 8,
		"Eight detached drives share one batch")
	check((bank.material_override as ShaderMaterial).get_shader_parameter("physical") == true,
		"Drive banks are physical and cannot crumble")
	var box := bank.multimesh.mesh.get_aabb()
	check(AABB(Vector3(-144, -51, -51), Vector3(288, 102, 102)).encloses(box),
		"The new casing stays inside the original drive hull")
	if DisplayServer.get_name() == "headless":
		return # Dummy rendering discards MultiMesh transforms.
	var parent := Node3D.new()
	FieldTerrain.build(parent, 2, false)
	for i in 8:
		var pose := bank.multimesh.get_instance_transform(i)
		var hull := parent.get_child(0).get_child(i) as CollisionShape3D
		check(pose.origin.is_equal_approx(hull.position) and absf(pose.basis.x.z) > 0.999,
			"Drive %d follows its collider" % i)
	parent.free()


func presets_and_target(sector: Sector, yard: BreakingYard) -> void:
	check(yard.find_children("*", "CollisionObject3D", true, false).is_empty(), "Wrecks add no colliders")
	check(BrowserWarmup.probe_factories.count(BreakingYard.warm_probe) == 1, "The yard warms up once")
	var settings := GameSettings.new()
	var batch := yard.filings.multimesh
	for level in GameSettings.PRESET_NAMES.size():
		settings.apply_preset(level)
		settings.reduce_motion = true
		yard.apply(settings)
		check(yard.get_node("Forecastle").visible and yard.get_node("Stern").visible and yard.get_node("Ribs").visible,
			"All presets retain the carrier and near arch")
		if level == 0:
			check(batch.visible_instance_count == batch.instance_count / 2, "Low halves the loose metal")
		elif level == GameSettings.PRESET_NAMES.size() - 1:
			check(batch.visible_instance_count == -1, "Ultra keeps every splinter")
	check(batch.instance_count > 100 and batch.instance_count < 500, "Loose metal stays in budget")
	if DisplayServer.get_name() != "headless":
		var routes := OuterPatrol.routes(2)
		for index in batch.instance_count:
			var pose := batch.get_instance_transform(index)
			check(OuterPatrol.route_distance(pose.origin, routes) - pose.basis.x.length() > 40.0,
				"Splinter %d is outside the flight lanes" % index)
	var foe := sector.aliens.values()[0] as Alien
	sector.target = foe
	yard._process(0.0)
	var pos := foe.global_position
	check(yard.alloy.get_shader_parameter("sightline") == Vector4(pos.x, pos.y, pos.z, 1.0)
		and yard.filings.material_override == yard.alloy, "All loose metal clears the target")
	sector.target = null
	yard._process(0.0)
	check(yard.alloy.get_shader_parameter("sightline") == Vector4.ZERO, "Dropping target restores the view")


## Use the runtime bell and physical slag with no sky, fog or other lights.
func lighting(yard: BreakingYard) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(256, 128)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.set_orthogonal(80.0, 0.1, 200.0)
	camera.position.z = 100.0
	view.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 3.0
	view.add_child(sun)
	var bell := MeshInstance3D.new()
	bell.mesh = BreakingYard.body("bell")
	bell.material_override = yard.alloy
	bell.position.x = -40.0
	view.add_child(bell)
	var rock := BreakingYard.physical_rock(0)
	rock.position.x = 40.0
	rock.scale = Vector3.ONE * 33.0
	view.add_child(rock)
	await RenderingServer.frame_post_draw
	var lit := view.get_texture().get_image()
	sun.visible = false
	await RenderingServer.frame_post_draw
	var dark := view.get_texture().get_image()
	for centre in [64, 192]:
		var response := 0.0
		for x in range(centre - 24, centre + 24):
			for y in range(48, 80):
				response += lit.get_pixel(x, y).get_luminance() - dark.get_pixel(x, y).get_luminance()
		var gain := response / (48.0 * 32.0)
		print("Light response at %d: %.3f" % [centre, gain])
		check(gain > 0.05, "Steel and slag must both respond to the scene light")
	view.free()
