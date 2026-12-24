extends "res://tests/encounter_test.gd"
## Visual upgrades must not change authoritative obstacles or add server rendering.


func run() -> void:
	check_backdrop_faces()
	singularity_checks()
	var client := Node3D.new()
	var server := Node3D.new()
	root.add_child(client)
	root.add_child(server)
	SectorVisuals.environment(client, true)
	SectorVisuals.environment(server, false)
	SectorVisuals.station(client, Sector.STATION_POSITION, true)
	SectorVisuals.station(server, Sector.STATION_POSITION, false)
	var graphics := GameSettings.new()
	graphics.bloom = true
	graphics.ssao = true
	graphics.shadow_quality = 3
	graphics.effects_quality = 0
	SectorVisuals.apply_graphics(server, graphics)
	var client_shapes := collision_manifest(client)
	var server_shapes := collision_manifest(server)
	check(client_shapes == server_shapes, "Rendered and dedicated sectors have identical obstacle geometry")
	check(client_shapes.size() == 107, "All 24 asteroids and 83 simple station collision shapes are present")
	check(render_nodes(server) == 0, "Dedicated server creates no meshes, lights or environment")
	check(client.get_node_or_null("DistantScenery") != null, "Client has distant scenery")
	check(server.get_node_or_null("DistantScenery") == null, "Server skips distant scenery")
	check_station_operations(client)
	space_dust_checks(client, server)
	await sync_physics()
	await sun_flare_checks(client)
	# Keep the server copy's overlapping colliders out of the client cast.
	server.position = Vector3.DOWN * 10000.0
	await check_pier_turn(client)
	server.position = Vector3.ZERO
	check(client.get_node_or_null("SunFlare") is SunFlare and server.get_node_or_null("SunFlare") == null, "Only rendering clients create the sun flare")
	var clouds := client.get_node_or_null("DistantScenery/NebulaClouds") as MultiMeshInstance3D
	check(clouds != null and clouds.multimesh.instance_count == SectorBackdrop.CLOUD_COUNT, "Nebula wisps share one instanced draw")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7301
	for index in range(24):
		var side := -1.0 if index % 2 == 0 else 1.0
		var expected := Vector3(side * rng.randf_range(80, 280), rng.randf_range(-90, 90), rng.randf_range(-400, -70))
		var radius := rng.randf_range(4.0, 16.0)
		var _angles := Vector3(rng.randf(), rng.randf(), rng.randf())
		var rock := server.get_node("Asteroid%d" % index) as StaticBody3D
		check(rock.position.is_equal_approx(expected), "Asteroid %d preserves its original position" % index)
		check(is_equal_approx((rock.get_child(0).shape as SphereShape3D).radius, radius), "Asteroid %d preserves its original radius" % index)
	await sync_physics()
	check_dock_clearance(server.get_world_3d().direct_space_state)
	client.free()
	server.free()
	await check_campaign_backdrops()
	print("Sector visual checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


func check_dock_clearance(space: PhysicsDirectSpaceState3D) -> void:
	var center := Sector.STATION_POSITION
	var hull := SphereShape3D.new()
	hull.radius = 2.2
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = hull
	query.collision_mask = 1
	# Sweep a pilot's full collision volume along each open lane.
	for lane in [
		[Vector3(0, 0, 120), Vector3.ZERO],
		[Vector3(-10, -3, 0), Vector3(35, 3, -20)],
		[Vector3(0, 8, -230), Vector3(0, 8, -350)],
	]:
		query.transform = Transform3D(Basis.IDENTITY, center + lane[0])
		query.motion = lane[1] - lane[0]
		check(space.intersect_shape(query).is_empty() and space.cast_motion(query)[0] == 1.0,
			"Service, starboard departure and amber gap stay open at %s" % lane[0])
	for ray in [
		[Vector3(-10, 4, -40), Vector3(-10, -12, -40), "working deck"],
		[Vector3(0, 4, 0), Vector3(-25, 4, 0), "gallery"],
		[Vector3(0, -63, 95), Vector3(0, -63, 20), "hanging keel"],
		[Vector3(-28, 12, -127), Vector3(-28, -3, -127), "transfer crane"],
		[Vector3(10, -4, -249), Vector3(10, -15, -249), "flared sill"],
		[Vector3(-37, -37, -65), Vector3(-37, -37, -120), "stepped apron"],
		[Vector3(-40, 58, -220), Vector3(-40, 58, -330), "west tower"],
		[Vector3(51, 125, -220), Vector3(51, 125, -330), "east tower"],
		[Vector3(14, 14, -220), Vector3(14, 14, -270), "amber guide"],
		[Vector3(190, -15, 70), Vector3(190, -15, 0), "starboard outrigger"],
	]:
		var cast := PhysicsRayQueryParameters3D.create(center + ray[0], center + ray[1], 1)
		check(not space.intersect_ray(cast).is_empty(), "Ships and weapons are blocked by the " + ray[2])


func check_station_operations(client: Node3D) -> void:
	var docks := client.get_node("Outpost01/TidalDocks")
	var count := 0
	var batches := 0
	var freight: ShaderMaterial
	for part in docks.get_children():
		if part is MultiMeshInstance3D:
			count += part.multimesh.instance_count
			batches += 1
			if freight == null:
				freight = part.material_override
			check(part.material_override == freight and part.visibility_range_end == StationOperations.FREIGHT_RANGE,
				"All hover variants share one finish and culling distance")
	check(count == 22 and batches < count, "Hover traffic uses instancing for repeated cargo sleds")
	var operations := client.get_node("Outpost01/StationOperations") as StationOperations
	check_haulers(client, operations)


func check_haulers(client: Node3D, operations: StationOperations) -> void:
	if DisplayServer.get_name() == "headless":
		# Dummy rendering discards instance transforms. Exercise the same
		# controller with the authored berths and conservative hull sizes.
		var fleet := MultiMesh.new()
		fleet.transform_format = MultiMesh.TRANSFORM_3D
		fleet.instance_count = 10
		var hull := BoxMesh.new()
		hull.size = Vector3(3.8, 3.0, 6.4)
		fleet.mesh = hull
		for berth in [695, 660, 612, 576, 468, 300, 662, 630, 587, 507]:
			var x := -15 if operations.haulers.size() < 6 else -35
			var pose := Transform3D(Basis.IDENTITY, Vector3(x, 0, berth))
			operations.haulers.append(StationOperations.Hauler.new(fleet, operations.haulers.size(), pose))
	check(operations.haulers.size() == 10, "Ten shoulder haulers work while twelve load")
	var sweeps: Array[AABB] = []
	var nearest: StationOperations.Hauler
	for hauler in operations.haulers:
		if hauler.run == StationOperations.RUNS[695]:
			nearest = hauler
		var sweep := hauler.swept_bounds()
		check(sweep.position.z > 220 and sweep.end.z < 710 and (
			(sweep.end.x < -32 and sweep.position.x > -37) or (sweep.position.x > -18 and sweep.end.x < -13.2)),
			"Entire freight run clears the launch lane, workshop and rails")
		for other in sweeps:
			check(not sweep.intersects(other), "Freight runs never overlap, regardless of phase")
		sweeps.append(sweep)
		if DisplayServer.get_name() != "headless":
			check(hauler.batch.custom_aabb.encloses(sweep), "Batch culling contains the complete run")
		var leg := hauler.run.z + StationOperations.LOAD_TIME
		for arrival: float in [leg - hauler.run.w, 2.0 * leg - hauler.run.w]:
			hauler.present(arrival - 0.01)
			var last := hauler.pose.origin.z
			hauler.present(arrival + 0.01)
			check(absf(last - hauler.pose.origin.z) < 0.01, "Turnaround and loop remain continuous")
		hauler.present(0.0)
	if nearest == null:
		check(false, "Opening shot has an active rail-side hauler")
		return
	var start := nearest.pose.origin.z
	operations._process(2.0)
	check((start - nearest.pose.origin.z) * StationOperations.SCALE > 6, "Opening hauler visibly recedes in two seconds")
	if DisplayServer.get_name() != "headless":
		check(nearest.batch.get_instance_transform(nearest.index).is_equal_approx(nearest.pose),
			"Hauler movement reaches the rendered instance")
	var stopped := nearest.pose
	var settings := GameSettings.new()
	settings.reduce_motion = true
	SectorVisuals.apply_graphics(client, settings)
	operations._process(5.0)
	check(nearest.pose == stopped, "Reduced motion freezes travel and hover")
	settings.reduce_motion = false
	SectorVisuals.apply_graphics(client, settings)
	operations.sector = Sector.new()
	operations.sector.paused = true
	operations._process(5.0)
	check(nearest.pose == stopped, "Pausing keeps the hauler in place")
	operations.sector.free()
	operations.sector = null
	operations._process(0.5)
	check(nearest.pose.origin.z < stopped.origin.z, "Hauling resumes on the same leg")
	var stop := nearest.pose.origin.z
	operations._process(1.0)
	check(is_equal_approx(nearest.pose.origin.z, stop), "Hauler dwells at its loading stop")


func check_backdrop_faces() -> void:
	# Collectors share one material between the processing ring, spokes and
	# armor. Inspect the faces drawn, since the AABB includes unused vertices.
	var parts := SectorBackdrop.Geometry.new()
	var second := SectorBackdrop.Geometry.new()
	check(parts.panel is SectorBackdrop.Stamp and parts.panel == second.panel
		and parts.cylinder == second.cylinder and parts.sphere == second.sphere,
		"Landmark assembly reuses CPU-side source geometry across batches")
	var sphere_faces := parts.sphere.get_faces().size()
	parts.ball(Vector3.UP, 2.0, 1)
	var other := parts.surfaces[1].commit()
	check(sphere_faces > 0 and other.get_faces().size() == sphere_faces
		and second.surfaces[1].commit_to_arrays()[Mesh.ARRAY_VERTEX] == null,
		"Each landmark keeps an independent set of transformed faces")
	parts.box(Vector3.LEFT * 3, Vector3.ONE, 0)
	parts.tube(Vector3.DOWN, Vector3.UP, 0.25, 0)
	parts.box(Vector3.RIGHT * 3, Vector3.ONE, 0)
	var mesh := parts.surfaces[0].commit()
	var expected := 2 * parts.panel.get_faces().size() + parts.cylinder.get_faces().size()
	check(mesh.get_faces().size() == expected and expected > 0,
		"Merging a pipe with panels preserves all faces on either side of the pipe")


func check_campaign_backdrops() -> void:
	var flight := preload("res://scenes/sector.tscn").instantiate() as Sector
	flight.offline = true
	root.add_child(flight)
	flight.set_physics_process(false)
	var authority := preload("res://scenes/sector.tscn").instantiate() as Sector
	authority.dedicated_server = true
	authority.server_port = preload("res://tests/network_test.gd").free_udp_port(24967 + int(OS.get_environment("DORBIT_TEST_PORT_OFFSET")))
	var previous_directory := OS.get_environment("DORBIT_DATA_DIR")
	var directory := ProjectSettings.globalize_path("user://backdrop-server-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(directory)
	var ledger := FileAccess.open(directory.path_join("pilots.json"),FileAccess.WRITE)
	ledger.store_string(JSON.stringify({"version":1,"pilots":{"backdrop":{"verifier":"backdrop-test-token".sha256_text(),"credits":0}}}))
	ledger.close()
	OS.set_environment("DORBIT_DATA_DIR",directory)
	root.add_child(authority)
	authority.set_physics_process(false)
	var client_obstacles := static_obstacles(flight)
	var additions := [0, 0, 0, 0, 0, 0, 0]
	for map in SectorMaps.network_maps():
		additions[map] = static_obstacles(flight.get_node("ExpeditionTerrain%d" % map)).size()
		check(additions[map] > ExpeditionLandmarks.boxes(map).size(), "Playable discovery sites and field terrain have physics")
	check(client_obstacles == static_obstacles(authority) and client_obstacles.size() == 251 + additions.reduce(func(a, b): return a + b), "All four rendered maps and three gate arenas retain identical server obstacles")
	check(render_nodes(authority) == 0, "Four-map server creates no campaign planets, machines or sky")
	check(flight.map_scenery.keys() == [0], "Startup builds only the current map's scenery")
	check(authority.map_scenery.is_empty(), "Dedicated startup has no visual map cache")
	for map: int in SectorMaps.MAPS:
		if map != 0:
			check(flight.get_node_or_null("Map%dBackdrop" % (map+1)) == null and flight.get_node_or_null("Map%dGates" % (map+1)) == null and flight.get_node_or_null("Map%dRocks" % (map+1)) == null, "Unvisited map has no backdrop, gate or asteroid visuals")
			check(flight.map_terrain[map].get_child_count() == 24 and render_nodes(flight.map_terrain[map]) == 0, "Unvisited terrain contains all 24 physical obstacles without meshes")
		flight.map_id = map
		flight.autopilot.collect_obstacles()
		check(flight.autopilot.obstacles.size() == (107 if map == 0 else 24) + additions[map], "Autopilot sees every map's obstacles before its scenery exists")
		var enemy: Alien = authority.map_rosters[map].values()[0]
		if SectorMaps.MAPS[map].get("instance", false):
			check(not enemy.alive and not enemy.visible, "Gate arena aliens stay dormant until a run spawns them")
		else:
			check(authority.alien_home_clear(enemy.home_position, enemy), "Alien relocation uses complete startup collision and gate data")
		flight.player.map_id = map
		for destination: int in SectorMaps.links(map, -1):
			flight.player.position = SectorMaps.gate_position(map, destination)
			# Gate arenas deliberately have no safe zone; every other gate protects pilots.
			check(SectorMaps.protected(flight.player) != GalaxyGates.is_arena(map), "Unvisited gate protection is available at startup")
			check(SectorMaps.arrival(map, destination).distance_to(flight.player.position) <= SectorMaps.JUMP_RADIUS, "Unvisited reciprocal spawn stays inside the gate trigger range")
	flight.player.map_id = 0
	flight.player.position = Sector.SPAWN_POSITION
	flight.map_id = 0
	for map: int in SectorMaps.MAPS:
		var before_count := flight.map_scenery.size()
		var was_built := flight.map_scenery.has(map)
		flight.activate_map(map)
		check(flight.map_scenery.has(map) and flight.map_scenery.size() == before_count + (0 if was_built else 1), "Entering a map builds only that map's visuals")
		check(static_obstacles(flight) == client_obstacles, "First visit preserves every collider's dimensions and transform")
		if map != 0:
			var rocks := flight.get_node("Map%dRocks" % (map+1))
			for index in range(24):
				var body := flight.map_terrain[map].get_child(index) as StaticBody3D
				var model := rocks.get_child(index) as Node3D
				check(model.global_position.is_equal_approx(body.global_position) and is_equal_approx(model.scale.x, body.get_child(0).shape.radius), "Lazy asteroid visuals align with their existing collider")
		for destination: int in SectorMaps.links(map, -1):
			var gate := flight.get_node("Map%dGates/GateToM%d" % [map+1,destination+1]) as Node3D
			check(gate.global_position.is_equal_approx(SectorMaps.gate_position(map,destination)), "Detailed gate retains its authoritative travel position")
			check(gate.find_children("*","CollisionObject3D",true,false).is_empty(), "Transit armor and portal add no collision bodies")
			check(gate.global_basis.z.dot((gate.global_position-SectorMaps.origin(map)).normalized()) > 0.99, "Transit gate aperture faces the local sector")
			var parts := gate.find_children("*","MeshInstance3D",true,false)
			var surfaces := 0
			for part: MeshInstance3D in parts:
				surfaces += part.mesh.get_surface_count()
				check((part.transform*part.get_aabb()).size.length() < SectorMaps.PROTECTION_RADIUS, "Gate presentation stays within its protected approach")
			check(surfaces <= 6, "Shared detailed gate uses at most six mesh surfaces including the portal")
			var portal := gate.get_node("Portal") as MeshInstance3D
			check((portal.material_override as ShaderMaterial).get_shader_parameter("turbulence") is Texture2D, "Animated portal has its packaged turbulence texture")
		var backdrop_name := "DistantScenery" if map == 0 else "Map%dBackdrop" % (map+1)
		var backdrop := flight.get_node(backdrop_name) as Node3D
		check(backdrop.is_visible_in_tree() and backdrop.position == SectorMaps.origin(map), "Current map backdrop follows its sector origin")
		check(backdrop.find_children("*", "CollisionObject3D", true, false).is_empty(), "Background landmarks add no collision or targeting bodies")
		check_asteroid_art(flight, backdrop, map)
		check(backdrop.has_node("PatrolQuarry") == (map == 1), "Only Outer Patrol runs the bucket wheel")
		if map == 1:
			check_quarry(flight, backdrop.get_node("PatrolQuarry"))
			if DisplayServer.get_name() != "headless":
				await check_patrol_lighting(backdrop.get_node("PatrolQuarry"))
		check(backdrop.has_node("SeveredDrive") == (map == 2), "Only Debris Fields has the severed drive")
		if map == 2:
			check_freighter_finish(backdrop.get_node("DerelictFreighter"))
			check_salvage_approach(backdrop)
		var arena := GalaxyGates.is_arena(map)
		var radius := Sector.flight_radius(map)
		var scale_factor := radius / 1200.0
		check(is_equal_approx(flight.player.camera.far, 8500.0 * scale_factor),
			"Map changes restore the appropriate flight camera range")
		var planet := backdrop.get_node_or_null("ColonyPlanet") as MeshInstance3D
		var planet_material: ShaderMaterial
		check((planet == null) == arena, "Gate arenas replace the colony planet with their own landmark")
		if arena:
			check_arena(flight, backdrop, map)
		else:
			var sphere := planet.mesh as SphereMesh
			var center: Vector3 = SectorBackdrop.THEMES[map]["planet"]
			var authored_radius: float = SectorBackdrop.THEMES[map]["radius"]
			check((planet.global_position - SectorMaps.origin(map)).is_equal_approx(center * scale_factor)
				and is_equal_approx(sphere.radius, authored_radius * scale_factor),
				"Planet preserves its center view and shader distance in planet radii")
			check(is_equal_approx(sphere.height, 2.0 * sphere.radius) and planet.global_basis.get_scale().is_equal_approx(Vector3.ONE),
				"Planet geometry and its world transform preserve a sphere")
			planet_material = planet.material_override as ShaderMaterial
			var surface_map := planet_material.get_shader_parameter("surface_map") as Texture2D
			check(surface_map != null and surface_map.get_width() >= 1700 and surface_map.get_width() == surface_map.get_height()*2, "Planet has its complete spherical surface texture")
			check(surface_map.resource_path.ends_with("colony-surface-war.png" if map == 0 else "mineral-surface.png"), "Only the home colony uses the revised war-damage surface")
			check(planet_material.get_shader_parameter("war_damage") == (1.0 if map == 0 else 0.0), "Burned settlement light suppression applies only on M1")
			check(backdrop.has_node("PlanetDustRing") == (map == 1), "A dust ring marks the Outer Patrol")
			check_collector_clearance(backdrop, map)
			check(backdrop.has_node("Atmosphere"), "Planet has a separate atmosphere beyond the solid limb")
		check(backdrop.has_node("FrontierOrbit/CapturedHumanRing") == (map == 3), "Only Frontier has a captured ring")
		if map == 3:
			check_frontier_arrival(flight.player, backdrop)
		check(backdrop.has_node("SupplyStaging") == (map == 0), "Outpost 01 has a dedicated reconstruction gantry")
		check(backdrop.has_node("OrbitalDebris") == (map == 0), "The Outpost colony has its own orbital debris field")
		if map == 0:
			check(not backdrop.has_node("LostDefensePlatform") and not backdrop.has_node("ShatteredDefenses"),
				"Orbital wreckage replaces the intact ring segments and foreground defense frame")
			check_gantry_finish(backdrop.get_node("SupplyStaging"))
			var haze := (backdrop.get_node("Atmosphere") as MeshInstance3D).material_override as ShaderMaterial
			var exposure: float = planet_material.get_shader_parameter("night_exposure")
			check(exposure < 0.25 and haze.get_shader_parameter("night_exposure") == exposure,
				"The colony's night surface and atmospheric shell both suppress ambient light")
		var environment := (flight.get_node("WorldEnvironment") as WorldEnvironment).environment
		var sky := environment.sky.sky_material as ShaderMaterial
		check(environment.ambient_light_source == Environment.AMBIENT_SOURCE_SKY
			and environment.ambient_light_sky_contribution > 0.0 and environment.ambient_light_sky_contribution < 1.0,
			"Diffuse light mixes the sector sky with a shadow floor")
		var landmark: Vector3 = SectorBackdrop.THEMES[map]["planet"]
		check(landmark.normalized().is_equal_approx(sky.get_shader_parameter("planet_axis"))
			and is_equal_approx(SectorBackdrop.THEMES[map]["radius"] / landmark.length(), sky.get_shader_parameter("planet_radius"))
			and (planet == null or planet.position.is_equal_approx(landmark)),
			"Reflections follow the active planet's direction and angular size relative to the map origin")
		var sun_direction := (flight.get_node("Sun") as DirectionalLight3D).basis.z
		check((planet_material == null or sun_direction.is_equal_approx(planet_material.get_shader_parameter("sun_direction")))
			and sun_direction.is_equal_approx(sky.get_shader_parameter("sun_direction")),
			"Planet terminator, sector light and sky share the same sun direction after map activation")
		var panorama := sky.get_shader_parameter("nebula_panorama") as Texture2D
		check(panorama != null and panorama.get_width() == panorama.get_height()*2, "Sky has its panoramic texture after map activation")
		check(sky.get_shader_parameter("nebula_warm") == SectorBackdrop.THEMES[map]["warm"], "Map transfer updates its nebula palette")
		if RenderPipeline.cinematic():
			var haze_color := (flight.get_node("WorldEnvironment") as WorldEnvironment).environment.volumetric_fog_albedo
			var sunlight := (flight.get_node("Sun") as DirectionalLight3D).light_volumetric_fog_energy
			var fill := (flight.get_node("Fill") as DirectionalLight3D).light_volumetric_fog_energy
			if map in [1, 2]:
				check(haze_color.r > haze_color.b and sunlight < 1.0 and fill < 0.2,
					"Warm sectors retain dark relief on the backlit salvage and belt")
			elif map == 3:
				check(absf(haze_color.r - haze_color.b) < 0.02 and sunlight < 0.3 and fill < 0.2,
					"Frontier keeps neutral ash haze behind the ring")
			elif arena:
				check(sunlight < 0.2, "Arena haze leaves distant rock and shards dark against their landmark")
			else:
				check(haze_color.b > haze_color.r and sunlight > 1.0 and is_equal_approx(fill, 1.0),
					"Leaving the warm sectors restores the cool light shafts")
		for key: int in flight.map_scenery:
			for node: Node3D in flight.map_scenery[key]:
				check(node.visible == (key == map), "Map transfer hides all other maps' scenery")
		check_background_bounds(backdrop, SectorMaps.origin(map), radius, flight.player.camera.far)
		# Enter and leave each map twice so a prior visit cannot leave a visible backdrop.
		flight.activate_map(0)
		flight.activate_map(map)
		check(backdrop.is_visible_in_tree(), "Revisited map restores its background")
		check(flight.get_node(backdrop_name) == backdrop, "Revisiting reuses the original scenery without duplicates")
		authority.activate_map(map)
		authority.build_map_visuals(map)
		check(authority.map_scenery.is_empty() and render_nodes(authority) == 0, "Dedicated map activation never creates visual scenery")
	authority.session.disconnect_session("Backdrop validation complete")
	if previous_directory.is_empty():
		OS.unset_environment("DORBIT_DATA_DIR")
	else:
		OS.set_environment("DORBIT_DATA_DIR",previous_directory)
	flight.free()
	authority.free()


func check_salvage_approach(backdrop: Node3D) -> void:
	var drive := backdrop.get_node_or_null("SeveredDrive") as Node3D
	if drive == null:
		return
	var arrival := SectorMaps.arrival(2, 1, 2)
	var inward := arrival.direction_to(SectorMaps.origin(2))
	var right := inward.cross(Vector3.UP).normalized()
	var left_edge := INF
	var right_edge := -INF
	var surfaces := 0
	var reflection := backdrop.get_node("DriveReflection") as OmniLight3D
	check(is_equal_approx(reflection.omni_range, 1230.0 * backdrop.scale.x),
		"Drive reflection reaches the scaled wreck")
	check(not reflection.shadow_enabled and reflection.light_cull_mask == 4
		and is_zero_approx(reflection.light_volumetric_fog_energy), "Only the torn drive catches the reflected light")
	for part: MeshInstance3D in drive.get_children():
		check(part.layers == reflection.light_cull_mask, "Debris Fields keeps its other lights on separate layers")
		check(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Salvage casts no distant shadows")
		surfaces += part.mesh.get_surface_count()
		var transform := part.global_transform
		transform.origin -= arrival
		for vertex: Vector3 in part.mesh.get_faces():
			var point := transform * vertex
			var angle := atan2(point.dot(right), point.dot(inward))
			left_edge = minf(left_edge, angle)
			right_edge = maxf(right_edge, angle)
	check(surfaces <= 4 and not backdrop.has_node("LostDefensePlatform"), "Salvage replaces the defense frame within its draw budget")
	check(left_edge > deg_to_rad(-50) and right_edge < deg_to_rad(-12) and right_edge - left_edge > deg_to_rad(15),
		"M2 arrivals see a broad wreck silhouette left of the central flight corridor")


func check_asteroid_art(flight: Sector, backdrop: Node3D, map: int) -> void:
	var rock_root := flight.get_node("Asteroid0" if map == 0 else "Map%dRocks" % (map + 1))
	var rock := rock_root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	if map == 1:
		check_patrol_art(flight, backdrop, rock)
		return
	# The connected maps have their own stone except Debris Fields.
	var grain: Texture2D
	var surface := rock.material_override as StandardMaterial3D
	if map == 3:
		var glass := rock.material_override as ShaderMaterial
		check(glass != null and glass.shader == preload("res://shaders/frontier_glass.gdshader"),
			"M4 physical asteroids use the solid glass finish")
		grain = glass.get_shader_parameter("stone")
		for map_name: String in ["stone_normal", "relief", "wear"]:
			check(glass.get_shader_parameter(map_name) is Texture2D, "M4 glass has its %s texture" % map_name)
	elif map == 0:
		var basalt := rock.material_override as ShaderMaterial
		check(basalt != null and basalt.shader == preload("res://shaders/basalt.gdshader"),
			"M1 asteroids use the solid basalt finish")
		grain = basalt.get_shader_parameter("stone")
		for map_name: String in ["stone_normal", "stone_mask", "relief", "wear"]:
			check(basalt.get_shader_parameter(map_name) is Texture2D, "M1 basalt has its %s texture" % map_name)
	else:
		check_rock_surface(surface, map)
		grain = surface.albedo_texture
	check(rock.mesh.get_faces().size() <= 5000 * 3, "Foreground rock geometry fits its authoring budget")
	var grit := backdrop.get_node("MineralGrit") as MultiMeshInstance3D
	var grit_surface := grit.material_override as ShaderMaterial
	var slab := grit.multimesh.mesh
	check(slab.get_surface_count() == 1 and slab.get_aabb().size.z > 0.5
		and slab.get_faces().size() <= 28 * 3 and grit.multimesh.use_custom_data
		and grit.multimesh.instance_count == SectorBackdrop.GRIT_GROUPS * 3
		and grit.multimesh.instance_count <= 576
		and grit.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Faceted mineral fragments and dust share one bounded shadowless batch")
	check(grit_surface.get_shader_parameter("stone") == grain,
		"Local fragments reuse the sector rock grain")
	check(not ArenaScenery.SCATTER.has(map) or grit_surface.get_shader_parameter("scatter") == ArenaScenery.SCATTER[map],
		"Loose mineral in a gate arena picks up the glow of its gas")
	check(grit_surface.get_shader_parameter("close_chips") == (map == 2),
		"Of the maps with shared rock, only Debris Fields uses the close chip layer")
	check(backdrop.has_node("SplitCrags") == (map == 2) and backdrop.has_node("StrippedDebris") == (map == 2)
		and backdrop.has_node("BrokenWorks") == (map == 2),
		"Only Debris Fields has loose wreckage along its gate lanes")
	check(not backdrop.has_node("OuterPatrol"), "Only Outer Patrol has the sandstone quarry")
	if map == 2:
		for layer: Node3D in [backdrop.get_node("SplitCrags"), backdrop.get_node("StrippedDebris"), backdrop.get_node("BrokenWorks")]:
			check(layer.global_transform.is_equal_approx(Transform3D(Basis.IDENTITY, SectorMaps.origin(map))),
				"%s stays aligned with the gate lane in flight metres" % layer.name)
		check_mineral_passes(map, grit_surface.get_shader_parameter("wrap_basis"))
		check_lane_passes(flight, map, backdrop.get_node("SplitCrags"), true)
		check_lane_passes(flight, map, backdrop.get_node("StrippedDebris"), false)
		check_works(flight, map, backdrop.get_node("BrokenWorks"))
	check(grit.global_position == SectorMaps.origin(map)
		and grit.global_basis.is_equal_approx(Basis.IDENTITY)
		and grit.custom_aabb.has_point(Vector3.RIGHT * Sector.MAP_RADIUS)
		and grit_surface.get_shader_parameter("span") == SectorBackdrop.GRIT_SPAN,
		"Fragment field follows its sector and stays in view at the flight boundary")
	check(grit_surface.get_shader_parameter("mineral") == (HuntingLane.GRIT if map == 0 else SectorBackdrop.ROCK_TINTS[map])
		and (flight.get_node("Sun") as DirectionalLight3D).basis.z.is_equal_approx(grit_surface.get_shader_parameter("sun_direction")),
		"Local fragments inherit the sector minerals and sun direction")
	check(grit_surface.get_shader_parameter("station_radius") == (Sector.PROTECTION_RADIUS if map == 0 else 0.0)
		and grit_surface.get_shader_parameter("station_position") == Sector.STATION_POSITION,
		"Only Outpost 01 clears the fragment field around station services")
	var previous_drift := INF
	for variant in range(3):
		var belt := backdrop.get_node("AsteroidBelt%d" % variant) as SectorBackdrop.BeltLayer
		var initial := belt.rotation
		var reduced := flight.settings.reduce_motion
		flight.settings.reduce_motion = false
		belt._process(1.0)
		var drift := belt.rotation.y - initial.y
		check(drift > 0.0 and drift < previous_drift, "Outer belt layers drift more slowly")
		previous_drift = drift
		var moving := belt.rotation
		flight.settings.reduce_motion = true
		belt._process(1.0)
		check(belt.rotation == moving, "Reduce motion freezes the belt in place")
		flight.settings.reduce_motion = reduced
		belt.rotation = initial
		var shape := belt.multimesh.mesh
		check(belt.multimesh.instance_count == 160 and belt.multimesh.use_colors
			and (shape.get_faces().size() <= 900 * 3 if map in [0, 3] else shape.get_faces().size() == 320 * 3),
			"Each asteroid belt family uses its low-detail mesh in one batch")
		if map == 3:
			check(shape.get_faces().size() <= 320 * 3 and belt.material_override == Frontier.material("belt"),
				"The belt around Frontier is made of the same glass")
			continue
		if map == 0:
			check(belt.multimesh.use_custom_data and belt.material_override == HuntingLane.rubble(true),
				"The belt around Outpost 01 is made of the lane's basalt")
			continue
		var belt_finish := belt.material_override as StandardMaterial3D
		if not OS.has_feature("web"):
			check(belt_finish.vertex_color_use_as_albedo and belt_finish.normal_scale < surface.normal_scale
				and belt_finish.metallic_specular < surface.metallic_specular,
				"Desktop belt rocks use instance shading and softer highlights than foreground rocks")
		check(belt_finish.normal_enabled and belt_finish.normal_texture == surface.normal_texture
			and belt_finish.roughness_texture == surface.roughness_texture
			and belt_finish.metallic_texture == surface.metallic_texture,
			"Belt rocks retain the shared detail normal and packed mineral finish")


## Outer Patrol draws its rocks, loose grit and belt in quarried sandstone.
## tests/outer_patrol_test.gd covers the composed scenery itself.
func check_patrol_art(flight: Sector, backdrop: Node3D, rock: MeshInstance3D) -> void:
	var stone := rock.material_override as ShaderMaterial
	check(stone != null and stone.shader == preload("res://shaders/sandstone.gdshader"), "M2 asteroids use the solid sandstone finish")
	for map_name: String in ["stone", "stone_normal", "stone_mask", "relief", "wear"]:
		check(stone.get_shader_parameter(map_name) is Texture2D, "M2 sandstone has its %s texture" % map_name)
	check(rock.mesh.get_faces().size() <= 5000 * 3, "Foreground rock geometry fits its authoring budget")
	check(backdrop.has_node("OuterPatrol") and not backdrop.has_node("BrokenWorks") and not backdrop.has_node("SplitCrags"),
		"The composed quarry replaces the generic lane debris")
	var grit := backdrop.get_node("MineralGrit") as MultiMeshInstance3D
	var loose := grit.material_override as ShaderMaterial
	check(grit.multimesh.mesh.get_faces().size() <= 100 * 3 and grit.multimesh.instance_count == SectorBackdrop.GRIT_GROUPS * 3
		and grit.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Loose sandstone shares one bounded shadowless batch")
	check(loose.get_shader_parameter("stone") == stone.get_shader_parameter("stone") and loose.get_shader_parameter("mineral") == OuterPatrol.GRIT
		and loose.get_shader_parameter("close_chips"), "Loose slivers come from the same amber stone")
	check(grit.global_position == SectorMaps.origin(1) and grit.global_basis.is_equal_approx(Basis.IDENTITY)
		and grit.custom_aabb.has_point(Vector3.RIGHT * Sector.MAP_RADIUS), "The slivers follow the sector to its flight boundary")
	check((flight.get_node("Sun") as DirectionalLight3D).basis.z.is_equal_approx(loose.get_shader_parameter("sun_direction"))
		and (flight.get_node("Sun") as DirectionalLight3D).basis.z.is_equal_approx(stone.get_shader_parameter("sun_direction")),
		"Sandstone and slivers face the sector sun")
	check_mineral_passes(1, loose.get_shader_parameter("wrap_basis"))
	for variant in 3:
		var belt := backdrop.get_node("AsteroidBelt%d" % variant) as SectorBackdrop.BeltLayer
		check(belt.multimesh.instance_count == 160 and belt.multimesh.mesh.get_faces().size() <= 320 * 3
			and belt.material_override == OuterPatrol.rubble(true), "The belt around M2 is made of the same stone")


func check_rock_surface(surface: StandardMaterial3D, map: int) -> void:
	var expected: Color = SectorBackdrop.ROCK_TINTS[map]
	# Compatibility compensates for cool reflections, except on Sylith ice.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility" and map != 6:
		expected *= SectorVisuals.COMPATIBILITY_ROCK_WARMTH
	check(surface.albedo_color.is_equal_approx(expected), "Asteroid minerals follow the current map palette on map %d" % map)
	check(surface.ao_enabled and surface.normal_enabled and surface.roughness_texture != null
		and surface.roughness_texture == surface.ao_texture and surface.metallic_texture == surface.ao_texture
		and surface.ao_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_RED
		and surface.roughness_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		and surface.metallic_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_BLUE,
		"Foreground rocks have a detail normal and share packed mineral, roughness and occlusion data")


func check_mineral_passes(map: int, wrap_basis: Basis) -> void:
	# Sample the first kilometre inward. Count only lateral slabs in the middle
	# distance, excluding the reticle, the screen edges and both fade limits.
	var start := SectorMaps.arrival(map, map - 1, 2) - SectorMaps.origin(map)
	var forward := -start.normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var up := right.cross(forward)
	var occupied := 0
	for step in 40:
		var camera := wrap_basis.transposed() * (start + forward * step * 25.0)
		for group in SectorBackdrop.GRIT_GROUPS:
			var cell := SectorBackdrop.mineral_center(map, group) - camera / SectorBackdrop.GRIT_SPAN
			var delta := wrap_basis * ((cell + Vector3.ONE * 0.5).posmod(1.0) - Vector3.ONE * 0.5) * SectorBackdrop.GRIT_SPAN
			var depth := forward.dot(delta)
			var side := absf(right.dot(delta))
			if delta.length() > 60 and delta.length() < 151 and side > depth * 0.35 \
					and side < depth and absf(up.dot(delta)) < depth * 0.44:
				occupied += 1
				break
	check(occupied >= 32, "M%d keeps passing fragments on the flanks well beyond arrival" % (map + 1))


func check_lane_passes(flight: Sector, map: int, layer: SectorBackdrop.GateDebris, close: bool) -> void:
	var surface := layer.material_override as ShaderMaterial
	var band: Vector4 = surface.get_shader_parameter("pass_band")
	var parts := SectorBackdrop.lane_fragments(map, close)
	check(layer.multimesh.mesh.get_surface_count() == 1 and layer.multimesh.instance_count == parts.size()
		and parts.size() <= 150 and layer.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"Each gate debris layer shares a single bounded batch")
	var reduced := flight.settings.reduce_motion
	flight.settings.reduce_motion = false
	layer._process(0.5)
	flight.settings.reduce_motion = true
	layer._process(1.0)
	check(surface.get_shader_parameter("turn") == 0.5, "Reduce motion stops tumbling without resetting the debris")
	flight.settings.reduce_motion = reduced

	# Reproduce the chase camera and the shader's two fades with the CPU
	# placements. Sample every 5 m without fetching any instance buffers.
	var start := SectorMaps.arrival(map, map - 1, 1) - SectorMaps.origin(map)
	var ship := Transform3D(Basis.looking_at(-start), start)
	var arm := Transform3D(flight.player.arm.basis, Pilot.ARM_POSITION)
	var camera := (ship * arm).translated_local(Vector3.BACK * flight.player.arm.spring_length)
	var lens := Projection.create_perspective(flight.player.camera.fov, 1.6, 0.1, 8500.0)
	for third in 3:
		var occupied := 0
		var seen := {}
		for step in range(third * 50, (third + 1) * 50):
			var eye := camera.translated(-ship.basis.z * step * 5.0).affine_inverse()
			var visible := false
			for part in parts:
				var p := eye * part.origin
				var clip := lens * Vector4(p.x, p.y, p.z, 1.0)
				if clip.w <= 0.0 or absf(clip.x) > clip.w * 0.96 or absf(clip.y) > clip.w * 0.93:
					continue
				var sight := Vector2(clip.x, clip.y * 0.6) / clip.w
				var opacity := smoothstep(band.x, band.y, p.length()) * (1.0 - smoothstep(band.z, band.w, p.length()))
				if opacity * smoothstep(0.2, 0.48, sight.length()) > 0.48:
					visible = true
					seen[part.origin] = true
			occupied += int(visible)
		check(occupied >= 40 and seen.size() >= (8 if close else 3),
			"M%d %s keeps passing on the flanks across metres %d–%d" % [map + 1, layer.name, third * 250, (third + 1) * 250])


func check_works(flight: Sector, map: int, works: SectorBackdrop.BrokenWorks) -> void:
	var source := SectorBackdrop.BrokenWorks.new()
	source.populate(map)
	var pivots := {}
	var triangles := 0
	var gate := SectorMaps.gate_point(map, map - 1)
	var clearance := INF
	for shape in works.get_child_count():
		var layer := works.get_child(shape) as MultiMeshInstance3D
		var batch := layer.multimesh
		check(batch.instance_count == source.poses[shape].size() and batch.use_custom_data
			and layer.material_override == works.material and layer.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"Stone and machinery reuse the same shadowless finish")
		var vertices := batch.mesh.get_faces()
		triangles += vertices.size() / 3 * batch.instance_count
		for i in batch.instance_count:
			var pose: Transform3D = source.poses[shape][i]
			var anchor: Color = source.details[shape][i]
			var pivot := pose.origin + Vector3(anchor.r, anchor.g, anchor.b)
			pivots[pivot.snapped(Vector3.ONE * 0.1)] = true
			for point in vertices:
				clearance = minf(clearance, (pose * point).slide(gate.normalized()).length())
	source.free()
	check(works.get_child_count() == 3 and triangles <= 35000 and clearance > 25.0,
		"M%d has three static batches with an open gate lane (%d triangles, %.1f m)" % [map + 1, triangles, clearance])
	var probe := SectorBackdrop.works_probe()
	var warm := false
	for layer: MultiMeshInstance3D in probe.get_children():
		warm = warm or (layer.material_override as ShaderMaterial).shader == works.material.shader
	check(warm and BrowserWarmup.probe_factories.count(SectorBackdrop.works_probe) == 1,
		"M%d warms its actual wreck shader behind the menu" % (map + 1))
	probe.free()
	var prior := flight.target
	flight.target = flight.map_rosters[map].values()[0]
	works._process(0.0)
	var lock: Vector4 = works.material.get_shader_parameter("target")
	var p := flight.target.global_position
	flight.target = null
	works._process(0.0)
	check(lock == Vector4(p.x, p.y, p.z, 1) and works.material.get_shader_parameter("target") == Vector4.ZERO,
		"Lock and release supply the correct world-space sightline for fading")
	flight.target = prior

	# Measure actual lateral travel in the chase view. A large but nearly
	# stationary assembly on the horizon does not count as a close pass.
	var arrival := SectorMaps.arrival(map, map - 1, 1) - SectorMaps.origin(map)
	var ship := Transform3D(Basis.looking_at(-arrival), arrival)
	var camera := (ship * Transform3D(flight.player.arm.basis, Pilot.ARM_POSITION)).translated_local(Vector3.BACK * flight.player.arm.spring_length)
	var lens := Projection.create_perspective(75.0, 1.6, 0.1, 8500.0)
	var inner_passes := {}
	var outer_passes := {}
	for third in 3:
		var passes := {}
		for step in range(50 * third, 50 * (third + 1)):
			var eye := camera.translated(-ship.basis.z * step * 5.0).affine_inverse()
			for pivot: Vector3 in pivots:
				var a := eye * pivot
				var b := eye * (pivot + ship.basis.z * 10.0)
				if b.z >= 0.0 or a.length() > 160 or b.length() < 43:
					continue
				var here := frontier_screen_point(lens, a)
				var next := frontier_screen_point(lens, b)
				var delta := (here - next) * Vector2(960, 600)
				if Rect2(0, 0, 1, 1).has_point(here) and delta.length() >= 26.0:
					passes[pivot] = true
					var radius := pivot.slide(gate.normalized()).length()
					if radius < 50.0:
						inner_passes[pivot] = true
					elif radius > 72.0:
						outer_passes[pivot] = true
		check(passes.size() >= 2, "M%d has successive fast passes in cruise third %d" % [map + 1, third + 1])
	check(inner_passes.size() >= 2 and outer_passes.size() >= 2,
		"M%d alternates close and wide passes at visibly different distances from the lane" % (map + 1))


func check_pier_turn(world: Node3D) -> void:
	# Look away from the gallery while turning along the launch lane.
	var pilot := Pilot.new()
	world.add_child(pilot)
	pilot.camera.make_current()
	var space := world.get_world_3d().direct_space_state
	for pose in [Vector2(7.85, 0.895), Vector2(2.87, 1.034), Vector2(0.19, 1.103),
			Vector2(-5.51, 1.242), Vector2(-11.63, 1.381)]:
		pilot.position = Sector.STATION_POSITION + Vector3(-11, 3, pose.x)
		pilot.rotation.y = -pose.y
		await sync_physics()
		pilot._process(1.0 / 60.0)
		var eye := pilot.camera.global_position
		var offset := eye - pilot.model.global_position
		check(space.intersect_ray(PhysicsRayQueryParameters3D.create(pilot.model.global_position, eye, 1)).is_empty(),
			"Workshop turn keeps an open sightline at z=%s" % pose.x)
		check(offset.length() > 9.0 and pilot.camera.global_basis.z.angle_to(offset) < deg_to_rad(24),
			"Workshop turn keeps the whole ship in frame at z=%s" % pose.x)
	pilot.position = Sector.SPAWN_POSITION
	pilot.rotation = Vector3.ZERO
	await sync_physics()
	for frame in 90:
		pilot._process(1.0 / 60.0)
	check(pilot.camera.position.is_equal_approx(Vector3.BACK * pilot.arm.spring_length)
		and pilot.camera.basis.is_equal_approx(Basis.IDENTITY), "Chase returns to its launch framing in clear space")
	pilot.position = Sector.STATION_POSITION + Vector3(14, 14, -288)
	pilot.rotation = Vector3(0.45, deg_to_rad(101), 0)
	await sync_physics()
	pilot._process(1.0 / 60.0)
	var before := pilot.camera.global_position
	pilot.rotation.y = deg_to_rad(102)
	await sync_physics()
	pilot._process(1.0 / 60.0)
	check(before.distance_to(pilot.camera.global_position) < 1.0, "One degree of steering across a grazing view stays smooth")
	pilot.position = Sector.STATION_POSITION + Vector3(-13, 14, -288)
	pilot.rotation = Vector3(0, deg_to_rad(215), 0)
	await sync_physics()
	for frame in 60:
		pilot._process(1.0 / 60.0)
	check(not pilot.chase_correction.is_zero_approx(), "The west tower initially pushes the camera off the arm")
	# Compare presented poses. Between the physics and process callbacks
	# the spring arm has updated but the hull cast has not yet run.
	before = pilot.camera.global_position
	pilot.rotation.y = deg_to_rad(210)
	await sync_physics()
	var largest_step := 0.0
	for frame in 60:
		pilot._process(1.0 / 60.0)
		largest_step = maxf(largest_step, before.distance_to(pilot.camera.global_position))
		before = pilot.camera.global_position
	check(largest_step < 2.0 and pilot.chase_correction.is_zero_approx(), "Releasing the wall does not snap to a shortened shoulder cast")
	pilot.position = Sector.STATION_POSITION + Vector3(15, 14, -288)
	pilot.rotation = Vector3(0, PI / 2, 0)
	await sync_physics()
	pilot.chase_correction = Vector3.ZERO
	pilot._process(1.0 / 60.0)
	check(not pilot.chase_correction.is_zero_approx()
		and space.intersect_ray(PhysicsRayQueryParameters3D.create(pilot.position, pilot.camera.global_position, 1)).is_empty(),
		"The distant east tower triggers a camera slide and preserves the sightline")
	pilot.free()


func check_freighter_finish(freighter: Node3D) -> void:
	var hull_surfaces := 0
	var lamp_surfaces := 0
	for part: MeshInstance3D in freighter.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		for index in mesh.get_surface_count():
			var finish := part.get_active_material(index) as StandardMaterial3D
			if (mesh.surface_get_format(index) & Mesh.ARRAY_FORMAT_COLOR) != 0:
				check(finish.vertex_color_use_as_albedo and finish.uv1_triplanar
					and finish.albedo_texture != null and finish.albedo_texture.resource_path.ends_with("freighter-panel-albedo.png"),
					"Freighter armor renders its vertex paint under the weathered panel texture")
				hull_surfaces += 1
			elif finish.emission_enabled:
				lamp_surfaces += 1
	check(hull_surfaces == 1 and lamp_surfaces == 1, "Freighter keeps a separate emergency light surface")


func check_gantry_finish(gantry: Node3D) -> void:
	var painted := 0
	var lamps := 0
	for part: MeshInstance3D in gantry.find_children("*", "MeshInstance3D", true, false):
		var shape := part.mesh as ArrayMesh
		for index in shape.get_surface_count():
			var finish := part.get_active_material(index) as StandardMaterial3D
			if finish.emission_enabled:
				lamps += 1
			else:
				check(finish.vertex_color_use_as_albedo and finish.uv1_triplanar
					and finish.albedo_texture is Texture2D and finish.roughness_texture is Texture2D,
					"Gantry panels retain their vertex paint, weathering and roughness map")
				painted += 1
	check(painted == 1 and lamps == 3, "The gantry batches armor and each of its three lamp colors")


func static_obstacles(node: Node) -> Array:
	var shapes: Array = []
	if node is StaticBody3D:
		for child: Node in node.get_children():
			if child is CollisionShape3D:
				shapes.append([child.global_transform, child.shape.get_class(), child.shape.radius if child.shape is SphereShape3D else child.shape.size])
	for child: Node in node.get_children():
		shapes.append_array(static_obstacles(child))
	return shapes


func check_collector_clearance(backdrop: Node3D, map: int) -> void:
	var planet := backdrop.get_node("ColonyPlanet") as MeshInstance3D
	var orbit := backdrop.get_node("FrontierOrbit") as Node3D if map == 3 else backdrop
	# Measure the clearances in orbit-local metres. Only the planet bakes
	# the sector scale into its mesh instead of inheriting the backdrop scale.
	var foreground := orbit.to_local(planet.global_position).z + (planet.mesh as SphereMesh).radius * planet.scale.x
	var ring := backdrop.get_node_or_null("PlanetDustRing") as MeshInstance3D
	if ring != null:
		# Project the tilted disc onto the approach axis, excluding its transparent corners.
		var radius := (ring.mesh as PlaneMesh).size.x * 0.5
		var near_edge := ring.position.z + radius * Vector2(ring.basis.x.z, ring.basis.z.z).length()
		foreground = maxf(foreground, near_edge)
	var collectors: Dictionary[Node3D, float] = {}
	for child: Node in orbit.get_children():
		if not child.has_meta("extraction_target"):
			continue
		var machine := child as Node3D
		var reach := 0.0
		for part: MeshInstance3D in child.get_children():
			var bounds: AABB = machine.transform * part.transform * part.get_aabb()
			# Bound actual vertices so rotated panels don't inflate the clearance envelope.
			var transform := machine.transform * part.transform
			transform.origin -= machine.position
			var gap := bounds.position.z - foreground
			var limb := INF
			for vertex: Vector3 in part.mesh.get_faces():
				reach = maxf(reach, (transform * vertex).length())
				if gap < 0.0:
					# The stem reaches back past the limb's front plane. Measure
					# to the sphere and to the tilted disc themselves.
					var point := transform * vertex + machine.position
					limb = minf(limb, point.distance_to(orbit.to_local(planet.global_position)) - (planet.mesh as SphereMesh).radius * planet.scale.x)
					if ring != null:
						var across := ring.transform.affine_inverse() * point
						limb = minf(limb, maxf(absf(across.y), Vector2(across.x, across.z).length() - (ring.mesh as PlaneMesh).size.x * 0.5))
			check(limb > 15.0, "Collector clears planet and dust on map %d" % map)
		for other: Node3D in collectors:
			check(machine.position.distance_to(other.position) > reach + collectors[other],
				"Collector claws have independent clearance on map %d" % map)
		collectors[machine] = reach
	if map == 1:
		check(collectors.size() == 2, "Both Outer Patrol collectors are present")
	elif map == 3:
		check(collectors.size() == 3, "Frontier retains all three extractors")
		var surface := planet.material_override as ShaderMaterial
		var axis = surface.get_shader_parameter("mining_axis")
		for machine: Node3D in collectors:
			var endpoint := orbit.to_global(machine.get_meta("extraction_target"))
			var direction := planet.to_local(endpoint).normalized()
			var facing := Vector2(direction.x, direction.z)
			check(axis is Vector2 and facing.dot(axis) > 0.98 and absf(facing.dot(Vector2(axis.y, -axis.x)) + 0.12) < 0.01
				and absf(direction.y - 0.08) < 0.01, "Frontier streams land inside the rotated surface excavation")
		check_captured_ring(orbit.get_node("CapturedHumanRing"), planet, collectors)


func check_captured_ring(ring: Node3D, planet: MeshInstance3D, collectors: Dictionary[Node3D, float]) -> void:
	var clamp_node := ring.get_node("OccupationClamp") as Node3D
	var parts := ring.find_children("*", "MeshInstance3D", true, false)
	check(parts.size() <= 8, "The captured deck and its alien clamp each fit four material batches")
	var orbit := ring.get_parent_node_3d()
	var nearest := INF
	var front := -INF
	var mount_distance := INF
	var inner := INF
	var outer := 0.0
	var left := INF
	var right := -INF
	for part: MeshInstance3D in parts:
		var bounds: AABB = orbit.global_transform.affine_inverse() * part.global_transform * part.get_aabb()
		front = maxf(front, bounds.end.z)
		for vertex: Vector3 in part.mesh.get_faces():
			var point := orbit.to_local(part.global_transform * vertex)
			var radius := point.distance_to(orbit.to_local(planet.global_position))
			nearest = minf(nearest, radius)
			if part.get_parent() == ring:
				left = minf(left, point.x)
				right = maxf(right, point.x)
				mount_distance = minf(mount_distance, point.distance_to(orbit.to_local(clamp_node.global_position)))
				inner = minf(inner, radius)
				outer = maxf(outer, radius)
	var planet_radius := (planet.mesh as SphereMesh).radius * planet.scale.x
	check(left < -planet_radius and right < planet_radius, "The arc frames the left limb and leaves the extractor side open")
	check(nearest > planet_radius + 100.0, "Ring and clamp clear the planetary limb")
	check(outer - inner >= 120.0 and mount_distance < 100.0, "A broad human deck runs under the alien clamp")
	for machine: Node3D in collectors:
		check(front < machine.position.z - collectors[machine], "The ring stays behind the extractor claws")


func check_frontier_arrival(pilot: Pilot, backdrop: Node3D) -> void:
	# Use the pilot's actual chase arm and lens without moving the test ship
	# or relying on a physics frame to extend the spring arm.
	var arrival := SectorMaps.arrival(3, 2)
	var ship := Transform3D(Basis.looking_at(SectorMaps.origin(3) - arrival), arrival)
	var arm := Transform3D(pilot.arm.basis, Pilot.ARM_POSITION)
	var camera := (ship * arm).translated_local(Vector3.BACK * pilot.arm.spring_length)
	var lens := Projection.create_perspective(pilot.camera.fov, 16.0 / 9.0, pilot.camera.near, pilot.camera.far)
	var view := lens * Projection(camera.affine_inverse())
	var orbit := backdrop.get_node("FrontierOrbit") as Node3D
	var ring := orbit.get_node("CapturedHumanRing") as Node3D
	var clamp_node := ring.get_node("OccupationClamp") as Node3D
	var gate := frontier_screen_point(view, SectorMaps.gate_position(3, 1))
	var planet := backdrop.get_node("ColonyPlanet") as MeshInstance3D
	var center := frontier_screen_point(view, planet.global_position)
	var grip := frontier_screen_point(view, clamp_node.global_position)
	check(center.x > 0.70 and center.x < 0.86 and center.y > 0.22 and center.y < 0.46,
		"The Frontier planet anchors the upper right of the M3 approach")
	check(grip.x > gate.x + 0.07 and grip.x < center.x - 0.10 and grip.y > 0.15 and grip.y < 0.36,
		"The clamp silhouettes above the gate lane and left of the planet")
	var machinery: Array[Rect2] = []
	for child: Node3D in orbit.get_children():
		if not child.has_meta("extraction_target"):
			continue
		var bounds := Rect2(frontier_screen_point(view, child.global_position), Vector2.ZERO)
		for part: MeshInstance3D in child.get_children():
			for vertex: Vector3 in part.mesh.get_faces():
				bounds = bounds.expand(frontier_screen_point(view, part.global_transform * vertex))
		machinery.append(bounds)
	var clear := true
	var span := Rect2(grip, Vector2.ZERO)
	for part: MeshInstance3D in ring.find_children("*", "MeshInstance3D", true, false):
		for vertex: Vector3 in part.mesh.get_faces():
			var point := frontier_screen_point(view, part.global_transform * vertex)
			span = span.expand(point)
			for bounds: Rect2 in machinery:
				clear = clear and not bounds.has_point(point)
	check(clear, "The three collector silhouettes leave the broken deck and clamp exposed")
	check(span.position.x > gate.x + 0.05 and span.position.y > 0.0 and span.end.y < 0.80
		and span.size.y > 0.55 and span.size.x > 0.28,
		"Both broken spans frame the limb without crossing the M2 gate label")


func frontier_screen_point(view: Projection, point: Vector3) -> Vector2:
	var clip := view * Vector4(point.x, point.y, point.z, 1.0)
	if clip.w <= 0.0:
		return Vector2(-1, -1)
	return Vector2(0.5 + 0.5 * clip.x / clip.w, 0.5 - 0.5 * clip.y / clip.w)


# Exercise the actual wheel and cutter finishes without the HUD, dust or
# moving geometry. A baked key light can look right in a single screenshot.
func check_patrol_lighting(quarry: SectorBackdrop.PatrolQuarry) -> void:
	var view := SubViewport.new()
	view.size = Vector2i(128, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.set_orthogonal(64.0, 0.1, 200.0)
	camera.position.z = 100.0
	view.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 2.0
	view.add_child(sun)

	# One world unit per pixel. The quad spans all three UV finish bands.
	var swatch := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(48, 48)
	swatch.mesh = quad
	swatch.material_override = quarry.wheel.material_override
	swatch.position.x = -32.0
	view.add_child(swatch)
	var plate := MeshInstance3D.new()
	plate.mesh = quad
	var cutter := OuterPatrol.machine("cutter", 0.3)
	plate.material_override = cutter.material_override
	cutter.free()
	plate.position.x = 32.0
	view.add_child(plate)
	await RenderingServer.frame_post_draw
	var lit := view.get_texture().get_image()
	sun.visible = false
	await RenderingServer.frame_post_draw
	var dark := view.get_texture().get_image()
	for x in [14, 32, 96]:
		check(lit.get_pixel(x, 32).get_luminance() > dark.get_pixel(x, 32).get_luminance() + 0.05,
			"Patrol rock, wheel and cutter follow the scene light at x=%d" % x)
	check(dark.get_pixel(50, 32).get_luminance() > 0.5, "The haul lamps still glow without the sun")
	view.free()


func check_quarry(flight: Sector, quarry: SectorBackdrop.PatrolQuarry) -> void:
	var wheel := quarry.wheel
	var start := wheel.transform
	var reduced := flight.settings.reduce_motion
	flight.settings.reduce_motion = false
	quarry._process(1.0)
	var moving := wheel.transform
	check(moving.origin == start.origin and moving.basis.z.is_equal_approx(start.basis.z)
		and not moving.basis.x.is_equal_approx(start.basis.x), "Buckets turn on the fixed axle")
	flight.settings.reduce_motion = true
	quarry._process(1.0)
	check(wheel.transform == moving, "Reduce motion stops the quarry drive")
	flight.settings.reduce_motion = reduced
	wheel.transform = start
	var radius := 0.0
	for vertex in wheel.mesh.get_faces():
		radius = maxf(radius, (wheel.global_basis * vertex).length())
	check(wheel.global_position.distance_to(quarry.global_position) - radius > Sector.MAP_RADIUS, "The full wheel sweep clears safe space")


## Each gate arena has one landmark, and only the Rift bends its sky.
func check_arena(flight: Sector, backdrop: Node3D, map: int) -> void:
	var environment := (flight.get_node("WorldEnvironment") as WorldEnvironment).environment
	var sky := environment.sky.sky_material as ShaderMaterial
	var hole: float = sky.get_shader_parameter("hole_scale")
	check((hole > 0.0) == (map == ArenaScenery.VASHAR), "Only Vashar Rift has a black hole in its sky")
	check(backdrop.has_node("BastionDrift/BrokenWorld") == (map == ArenaScenery.KORRATH), "Only Korrath Bastion has a broken world")
	check(backdrop.has_node("HollowDrift/Pulsar") == (map == ArenaScenery.SYLITH), "Only Sylith Hollow has a pulsar")
	var drifts := backdrop.find_children("*Drift", "Node3D", true, false)
	check(drifts.size() == 1 and drifts[0] is ArenaScenery.Drift, "One clock drives every moving part of the landmark")
	if drifts.is_empty():
		return
	var drift := drifts[0] as ArenaScenery.Drift
	var reduced := flight.settings.reduce_motion
	flight.settings.reduce_motion = true
	var held := drift.clock
	drift._process(1.0)
	check(drift.clock == held, "Reduced motion holds the landmark still")
	flight.settings.reduce_motion = false
	drift._process(1.0)
	check(is_equal_approx(drift.clock, held + 1.0), "The landmark moves in real time")
	flight.settings.reduce_motion = reduced
	drift.clock = held
	# Headless multimeshes keep no transforms, so bound their pieces when rendered.
	if DisplayServer.get_name() == "headless":
		return
	for layer: MultiMeshInstance3D in backdrop.find_children("*", "MultiMeshInstance3D", true, false):
		if not (layer.name.begins_with("Ejecta") or layer.name.begins_with("Choir")):
			continue
		var bounds := layer.multimesh.mesh.get_aabb()
		var nearest := INF
		for index in layer.multimesh.instance_count:
			var pose := layer.global_transform * layer.multimesh.get_instance_transform(index)
			var reach := ((bounds.get_center().abs() + bounds.size * 0.5) * pose.basis.get_scale()).length()
			nearest = minf(nearest, pose.origin.distance_to(SectorMaps.origin(map)) - reach)
		check(nearest > Sector.flight_radius(map), "%s stays outside safe space" % layer.name)


## The lookup table follows real light paths past a black hole.
func singularity_checks() -> void:
	var critical := 1.5 * sqrt(3.0)
	check(Singularity.orbit_map() == Singularity.orbit_map(), "The light paths are integrated once")
	check(absf(Singularity.CRITICAL - critical) < 0.001, "The shadow has the radius of the photon capture orbit")
	var image := Singularity.orbit_map().get_image()
	check(image.get_size() == Vector2i(Singularity.WIDTH, Singularity.HEIGHT), "Every impact and angle has its own texel")
	var worst := 0.0
	var captured := true
	for column in Singularity.WIDTH:
		var impact := Singularity.impact(column)
		var escape := image.get_pixel(column, 0).b
		if impact < critical * 0.995:
			captured = captured and absf(escape - Singularity.CAPTURED) < 0.01
		elif impact > 12.0:
			# Second-order bending angle. The straight path alone turns by PI.
			var bend := 2.0 / impact + (15.0 * PI / 16.0) / (impact * impact)
			worst = maxf(worst, absf(escape - PI - bend) / bend)
	check(captured, "Light inside the critical impact never leaves the hole")
	check(worst < 0.06, "Distant starlight bends by the angle general relativity predicts (off by %.3f)" % worst)


func check_background_bounds(node: Node, origin: Vector3, flight_radius: float, camera_far: float) -> void:
	if node is MeshInstance3D and node.name == "PlanetDustRing":
		# The ring shader discards the corners of its plane. Bound the visible disc.
		var radius: float = (node.mesh as PlaneMesh).size.x * 0.5 * node.global_basis.get_scale().x
		check(node.global_position.distance_to(origin) - radius > flight_radius,
			"Planet dust ring stays outside safe space")
		check(node.global_position.distance_to(origin) + radius + flight_radius < camera_far,
			"Planet dust ring stays in camera range from the opposite boundary")
	elif node is HuntingLane or node is OuterPatrol or node is Frontier:
		# Deliberately inside safe space; their own tests cover the clearances.
		return
	elif node is MeshInstance3D:
		var bounds: AABB = node.global_transform * node.get_aabb()
		var nearest := Vector3(clampf(origin.x,bounds.position.x,bounds.end.x),clampf(origin.y,bounds.position.y,bounds.end.y),clampf(origin.z,bounds.position.z,bounds.end.z))
		check(nearest.distance_to(origin) > flight_radius,
			"Decorative landmark %s stays outside safe space" % node.get_path())
		var farthest := (bounds.get_center() - origin).abs() + bounds.size * 0.5
		check(farthest.length() + flight_radius < camera_far,
			"Decorative landmark %s stays in camera range across the sector" % node.get_path())
	# The dummy headless rendering server does not retain MultiMesh GPU transforms.
	if node is MultiMeshInstance3D and str(node.name).begins_with("AsteroidBelt") and DisplayServer.get_name() != "headless":
		var elongated := 0
		for index in node.multimesh.instance_count:
			var transform: Transform3D = node.global_transform * node.multimesh.get_instance_transform(index)
			var axes := transform.basis.get_scale()
			if axes[axes.max_axis_index()] > 2.0 * axes[axes.min_axis_index()]:
				elongated += 1
			var bounds: AABB = node.multimesh.mesh.get_aabb()
			var radius := ((bounds.get_center().abs() + bounds.size * 0.5) * axes).length()
			check(transform.origin.distance_to(origin)-radius > flight_radius, "Instanced belt rock remains outside safe space")
		check(elongated > 0 and elongated < node.multimesh.instance_count, "Each belt mixes compact and elongated rocks")
	for child: Node in node.get_children():
		check_background_bounds(child, origin, flight_radius, camera_far)


func collision_manifest(node: Node) -> Array:
	var result: Array = []
	if node is CollisionShape3D:
		var shape := node.shape as Shape3D
		result.append([node.global_transform, shape.get_class(), shape.radius if shape is SphereShape3D else shape.size])
	for child in node.get_children():
		result.append_array(collision_manifest(child))
	return result


func render_nodes(node: Node) -> int:
	var count := 1 if node is VisualInstance3D or node is WorldEnvironment else 0
	for child in node.get_children():
		count += render_nodes(child)
	return count


func space_dust_checks(client: Node3D, server: Node3D) -> void:
	var dust := client.get_node_or_null("SpaceDust") as SpaceDust
	check(dust != null and server.get_node_or_null("SpaceDust") == null, "Only rendering clients create space dust")
	if dust == null:
		return
	check(dust.multimesh.instance_count == SpaceDust.COUNT and dust.multimesh.use_custom_data, "Dust motes share one instanced draw with per-mote seeds")
	var camera := Camera3D.new()
	client.add_child(camera)
	camera.make_current()
	# Drive the tracker directly so the result does not depend on frame timing.
	dust._process(1.0 / 60.0)
	for index in range(30):
		camera.position += Vector3(0, 0, -41.0 / 60.0)
		dust._process(1.0 / 60.0)
	check(absf(dust.velocity.z + 41.0) < 1.0, "Dust streaks follow the camera's cruise velocity")
	camera.position += Vector3(0, 0, -5000)
	dust._process(1.0 / 60.0)
	check(dust.velocity == Vector3.ZERO, "Jumps and rescues reset dust streaks instead of smearing them")
	camera.position += Vector3(0, 0, -5.0)
	for index in range(30):
		camera.position += Vector3(0, 0, -5.0)
		dust._process(1.0 / 60.0)
	check(dust.velocity.length() <= SpaceDust.MAX_STREAK_SPEED + 0.01, "Fast camera motion cannot stretch streaks beyond the cap")
	camera.free()


func sun_flare_checks(client: Node3D) -> void:
	var flare := client.get_node("SunFlare") as SunFlare
	var camera := Camera3D.new()
	client.add_child(camera)
	camera.make_current()
	var sky := (client.get_node("WorldEnvironment") as WorldEnvironment).environment.sky.sky_material as ShaderMaterial
	var sun := (sky.get_shader_parameter("sun_direction") as Vector3).normalized()
	camera.global_position = Vector3(0, 0, 900)
	camera.look_at(camera.global_position + sun)
	check(flare.visibility() > 0.9, "Looking straight at an unobstructed sun shows the flare")
	camera.look_at(camera.global_position - sun)
	check(flare.visibility() == 0.0, "Facing away from the sun hides the flare")
	var rock := client.get_node("Asteroid4") as Node3D
	camera.global_position = rock.global_position - sun * 30.0
	camera.look_at(camera.global_position + sun)
	check(flare.visibility() == 0.0, "An asteroid between the camera and the sun blocks the flare")
	# Ships use collision layer 2, separate from obstacles.
	var ship := StaticBody3D.new()
	ship.collision_layer = 2
	var hull := CollisionShape3D.new()
	hull.shape = SphereShape3D.new()
	(hull.shape as SphereShape3D).radius = 3.0
	ship.add_child(hull)
	client.add_child(ship)
	camera.global_position = Vector3(0, 0, 900)
	ship.global_position = camera.global_position + sun * 20.0
	camera.look_at(camera.global_position + sun)
	await sync_physics()
	check(flare.visibility() == 0.0, "A ship between the camera and the sun blocks the flare")
	ship.free()
	camera.free()
