extends SceneTree
## The M1 hunting lane: visuals that match the server's asteroids, and scenery
## that stays off the routes, out of physics and inside each preset's budget.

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
	physical_rocks()
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	await process_frame
	await process_frame
	sector.set_process(false)
	sector.set_physics_process(false)
	var lane := sector.get_node("DistantScenery/HuntingLane") as HuntingLane
	check(lane != null, "The client builds the hunting lane at Outpost 01")
	if lane:
		placement(lane)
		presets(lane)
		motion(sector, lane)
		sightline(sector, lane)
	sector.queue_free()
	await process_frame
	# Last: without a data directory, the server asks the tree to quit.
	servers()
	print("Hunting lane: %s" % ("passed" if failures == 0 else "%d failures" % failures))
	quit(1 if failures else 0)


## Clients and servers place the same spheres, and the rock drawn in each one
## fills it without reaching past it.
func physical_rocks() -> void:
	var client := Node3D.new()
	var server := Node3D.new()
	root.add_child(client)
	root.add_child(server)
	SectorVisuals.environment_rocks(client, true)
	SectorVisuals.environment_rocks(server, false)
	check(client.get_child_count() == 24 and server.get_child_count() == 24, "M1 keeps its 24 physical asteroids")
	for index in 24:
		var mine := client.get_child(index) as StaticBody3D
		var theirs := server.get_child(index) as StaticBody3D
		check(mine.name == "Asteroid%d" % index and mine.name == theirs.name and mine.position == theirs.position,
			"Asteroid %d stands in the same place on client and server" % index)
		var shape := (mine.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D).shape as SphereShape3D
		var other := (theirs.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D).shape as SphereShape3D
		check(shape.radius == other.radius, "Asteroid %d has one collider size" % index)
		check(theirs.find_children("*", "VisualInstance3D", true, false).is_empty(), "The server draws no asteroid")
		var rock := mine.get_node("Basalt") as MeshInstance3D
		check(rock.position == Vector3.ZERO and is_equal_approx(rock.scale.x, shape.radius), "The rock is centred on its collider")
	for kind in HuntingLane.PHYSICAL:
		var reach := 0.0
		var mean := 0.0
		var directions := PackedVector3Array()
		for i in 200:
			var y := 1.0 - 2.0 * (i + 0.5) / 200.0
			directions.append(Vector3(cos(i * 2.399963) * sqrt(1.0 - y * y), y, sin(i * 2.399963) * sqrt(1.0 - y * y)))
		var faces := HuntingLane.body(kind).generate_triangle_mesh()
		var hollow := 1.0
		for point: Vector3 in HuntingLane.body(kind).get_faces():
			reach = maxf(reach, point.length())
		for direction in directions:
			var hit := faces.intersect_ray(direction * 2.0, -direction)
			var depth := (hit["position"] as Vector3).length() if not hit.is_empty() else 0.0
			hollow = minf(hollow, depth)
			mean += depth / directions.size()
		print("%s: reach %.3f, mean surface %.3f, deepest %.3f" % [kind, reach, mean, hollow])
		check(reach <= 1.001, "%s stays inside its collision sphere at any angle" % kind)
		check(mean > 0.80 and hollow > 0.60, "%s fills its collision sphere" % kind)
	client.free()
	server.free()


func servers() -> void:
	var server: Sector = preload("res://scenes/sector.tscn").instantiate()
	server.client_only = false
	server.dedicated_server = true
	root.add_child(server)
	check(server.has_node("Asteroid0") and not server.has_node("DistantScenery"), "A dedicated server builds no lane")
	check(server.find_children("*", "HuntingLane", true, false).is_empty(), "No lane exists anywhere on the server")
	server.free()


func placement(lane: HuntingLane) -> void:
	check(lane.global_transform.is_equal_approx(Transform3D.IDENTITY), "The lane is laid out in flight metres")
	check(lane.find_children("*", "CollisionObject3D", true, false).is_empty(), "The client adds no collision of its own")
	var lines := HuntingLane.routes()
	var tightest := INF
	for rock: MeshInstance3D in lane.find_children("*", "MeshInstance3D", true, false):
		var pose := lane.global_transform.affine_inverse() * rock.global_transform
		var near := INF
		var bounds := pose * rock.mesh.get_aabb()
		if HuntingLane.route_distance(bounds.get_center(), lines) > bounds.size.length() * 0.5 + 60.0:
			continue
		for point: Vector3 in rock.mesh.get_faces():
			near = minf(near, HuntingLane.route_distance(pose * point, lines))
		tightest = minf(tightest, near)
		if near < 60.0:
			print("%s at %s: %.1f m from a route" % [rock.get_meta("rock", rock.name), pose.origin, near])
		check(near > 26.0, "%s at %s leaves the route open (%.1f m)" % [rock.get_meta("rock", rock.name), pose.origin, near])
	for layer in lane.fine:
		for i in layer.multimesh.instance_count:
			var pose := layer.multimesh.get_instance_transform(i)
			var size := maxf(pose.basis.x.length(), pose.basis.z.length())
			check(HuntingLane.route_distance(pose.origin, lines) - size > 10.0, "Loose stone stays beside the routes")
	print("Closest scenery to a route: %.1f m" % tightest)


func presets(lane: HuntingLane) -> void:
	var settings := GameSettings.new()
	var counts: Array[int] = []
	for level in GameSettings.PRESET_NAMES.size():
		settings.apply_preset(level)
		lane.apply(settings)
		var shown := 0
		for layer in lane.fine:
			var batch := layer.multimesh
			shown += batch.instance_count if batch.visible_instance_count < 0 else batch.visible_instance_count
		counts.append(shown)
	check(counts[0] < counts[-1], "Low draws less loose stone than Ultra")
	settings.apply_preset(0)
	lane.apply(settings)
	check(lane.lamps.all(func(lamp: OmniLight3D) -> bool: return not lamp.visible), "Low leaves out the wreck's lights")
	check(lane.has_node("TornFrigate") and (lane.get_node("TornFrigate") as Node3D).visible, "Low keeps the wreck as a bearing")
	settings.apply_preset(3)
	lane.apply(settings)
	check(lane.lamps.size() <= 3 and lane.lamps.all(func(lamp: OmniLight3D) -> bool: return lamp.visible and not lamp.shadow_enabled),
		"Ultra lights the wreck with a few shadowless lamps")


func motion(sector: Sector, lane: HuntingLane) -> void:
	var settings := GameSettings.new()
	settings.reduce_motion = false
	lane.settings = settings
	lane._process(0.1)
	var rock := sector.get_node("Asteroid0/Basalt") as MeshInstance3D
	var body := sector.get_node("Asteroid0") as StaticBody3D
	var start := rock.basis
	var place := body.transform
	lane._process(1.0)
	check(not rock.basis.is_equal_approx(start), "Physical asteroids turn slowly")
	check(start.x.angle_to(rock.basis.x) < deg_to_rad(2.0), "Rocks turn by less than two degrees a second")
	check(body.transform == place and rock.position == Vector3.ZERO, "Turning never moves a collider")
	for i in 2000:
		lane._process(0.05)
	check(absf(rock.basis.x.length() / start.x.length() - 1.0) < 0.001, "Long sessions keep each rock's size")
	settings.reduce_motion = true
	start = rock.basis
	lane._process(1.0)
	check(rock.basis == start, "Reduce motion holds every rock still")


func sightline(sector: Sector, lane: HuntingLane) -> void:
	var foe := sector.aliens.values()[0] as Alien
	sector.target = foe
	lane._process(0.0)
	check(lane.focus == Vector4(foe.global_position.x, foe.global_position.y, foe.global_position.z, 1.0),
		"Scenery clears the line to the selected target")
	for finish in lane.passable:
		check(finish.get_shader_parameter("sightline") == lane.focus, "Every passable surface follows the target")
	sector.target = null
	lane._process(0.0)
	check(lane.focus == Vector4.ZERO, "Dropping the target restores the scenery")
