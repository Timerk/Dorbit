extends SceneTree
## Outer Patrol: visuals that match the server's rocks, and scenery that stays
## off the routes, out of physics and inside each preset's budget.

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
	warm_up()
	var sector: Sector = preload("res://scenes/sector.tscn").instantiate()
	sector.offline = true
	root.add_child(sector)
	await process_frame
	sector.set_process(false)
	sector.set_physics_process(false)
	sector.activate_map(1)
	var ground := sector.get_node_or_null("Map2Backdrop/OuterPatrol") as OuterPatrol
	check(ground != null, "The client builds the quarry on the first visit to M2")
	# The near plane must stay inside the chase arm's margin at its corners.
	var lens := sector.player.camera
	var corner := lens.near * Vector3(tan(deg_to_rad(lens.fov) * 0.5) * 16.0 / 9.0, tan(deg_to_rad(lens.fov) * 0.5), 1.0).length()
	check(lens.near > 0.2 and corner < sector.player.arm.margin, "The M2 near plane separates far plates without cutting into walls")
	if ground:
		ground.set_process(false)
		physical_rocks(sector)
		placement(ground)
		presets(ground)
		motion(sector, ground)
		sightline(sector, ground)
	sector.queue_free()
	await process_frame
	# Last: without a data directory, the server asks the tree to quit.
	servers()
	print("Outer Patrol: %s" % ("passed" if failures == 0 else "%d failures" % failures))
	quit(1 if failures else 0)


## A rock drawn for a physical sphere fills it and never reaches past it.
func fitted_rocks() -> void:
	for kind in OuterPatrol.PHYSICAL:
		var mesh := OuterPatrol.body(kind)
		var faces := mesh.generate_triangle_mesh()
		var reach := 0.0
		var mean := 0.0
		var hollow := 1.0
		for point: Vector3 in mesh.get_faces():
			reach = maxf(reach, point.length())
		for i in 200:
			var y := 1.0 - 2.0 * (i + 0.5) / 200.0
			var direction := Vector3(cos(i * 2.399963) * sqrt(1.0 - y * y), y, sin(i * 2.399963) * sqrt(1.0 - y * y))
			var hit := faces.intersect_ray(direction * 2.0, -direction)
			var depth := (hit["position"] as Vector3).length() if not hit.is_empty() else 0.0
			hollow = minf(hollow, depth)
			mean += depth / 200.0
		print("%s: reach %.3f, mean surface %.3f, deepest %.3f" % [kind, reach, mean, hollow])
		check(reach <= 1.001, "%s stays inside its collision sphere at any angle" % kind)
		check(mean > 0.78 and hollow > 0.55, "%s fills its collision sphere" % kind)


## The menu compiles every surface a pilot meets on the first jump to M2.
func warm_up() -> void:
	check(BrowserWarmup.probe_factories.count(OuterPatrol.warm_probe) == 1, "M2 surfaces are warmed once behind the menu")
	var probe := OuterPatrol.warm_probe()
	var warmed := {}
	for part: GeometryInstance3D in probe.get_children():
		warmed[(part.material_override as ShaderMaterial).shader.resource_path.get_file()] = true
	check(warmed.has_all(["sandstone.gdshader", "sandstone_passable.gdshader", "sandstone_far.gdshader",
		"patrol_machine.gdshader", "patrol_shell.gdshader", "patrol_quarry.gdshader", "patrol_works.gdshader"]),
		"The probe draws each M2 surface")
	probe.free()


func physical_rocks(sector: Sector) -> void:
	var rocks := sector.get_node("Map2Rocks")
	check(rocks.get_child_count() == 24, "M2 keeps its 24 physical asteroids")
	for index in 24:
		var body := sector.map_terrain[1].get_child(index) as StaticBody3D
		var rock := rocks.get_child(index) as MeshInstance3D
		check(rock.global_position.is_equal_approx(body.global_position)
			and is_equal_approx(rock.global_basis.x.length(), (body.get_child(0).shape as SphereShape3D).radius),
			"Asteroid %d is centred on its collider and has its size" % index)
		check((rock.material_override as ShaderMaterial).shader == preload("res://shaders/sandstone.gdshader"),
			"Physical asteroids never crumble: they look as solid as they are")


func servers() -> void:
	var server: Sector = preload("res://scenes/sector.tscn").instantiate()
	server.dedicated_server = true
	root.add_child(server)
	check(server.find_children("*", "OuterPatrol", true, false).is_empty() and not server.has_node("Map2Backdrop"),
		"A dedicated server builds no quarry")
	server.free()


func placement(ground: OuterPatrol) -> void:
	check(ground.global_transform.is_equal_approx(Transform3D(Basis.IDENTITY, SectorMaps.origin(1))), "The quarry is laid out in flight metres")
	check(ground.find_children("*", "CollisionObject3D", true, false).is_empty(), "The client adds no collision of its own")
	check(ground.rocks.size() > 130 and ground.rocks.size() < 190, "The banks keep their share of large rocks (%d)" % ground.rocks.size())
	var lines := OuterPatrol.routes()
	var tightest := INF
	for part: MeshInstance3D in ground.find_children("*", "MeshInstance3D", true, false):
		var pose := part.transform
		var label := "%s at %s" % [part.get_meta("rock", part.name), pose.origin]
		var bounds := pose * part.mesh.get_aabb()
		if OuterPatrol.route_distance(bounds.get_center(), lines) > bounds.size.length() * 0.5 + 90.0:
			continue
		var near := INF
		for point: Vector3 in part.mesh.get_faces():
			near = minf(near, OuterPatrol.route_distance(pose * point, lines))
		tightest = minf(tightest, near)
		if near < 60.0:
			print("%s: %.1f m from a route" % [label, near])
		check(near > 40.0, "%s leaves the route open (%.1f m)" % [label, near])
	print("Closest scenery to a route: %.1f m" % tightest)
	# Nothing loose may stand where the server has real ground.
	for i in ground.rocks.size():
		var at := ground.rocks[i].position
		check(OuterPatrol.grounded(at) > 150.0, "Rock at %s stays clear of the hub, veins and survey sites" % at)
		if i < OuterPatrol.SET_PIECE.size():
			continue
		check(OuterPatrol.grounded(at) - ground.reaches[i] > 60.0, "Bank rock at %s reaches into physical ground" % at)
	if DisplayServer.get_name() == "headless":
		return
	for layer in ground.fine:
		for i in layer.multimesh.instance_count:
			var pose := layer.multimesh.get_instance_transform(i)
			var size := maxf(pose.basis.x.length(), pose.basis.z.length())
			check(OuterPatrol.route_distance(pose.origin, lines) - size > 10.0, "Loose stone stays beside the routes")


func presets(ground: OuterPatrol) -> void:
	var settings := GameSettings.new()
	var counts: Array[int] = []
	for level in GameSettings.PRESET_NAMES.size():
		settings.apply_preset(level)
		ground.apply(settings)
		var shown := 0
		for layer in ground.fine:
			var batch := layer.multimesh
			shown += batch.instance_count if batch.visible_instance_count < 0 else batch.visible_instance_count
		counts.append(shown)
		check(ground.rocks.all(func(rock: MeshInstance3D) -> bool: return rock.visible)
			and (ground.get_node("Hauler") as Node3D).visible and (ground.get_node("Cutter") as Node3D).visible,
			"Every preset keeps the bearings pilots steer by")
	check(counts[0] < counts[-1] and counts[-1] < 2200, "Low draws less loose stone than Ultra (%s)" % [counts])


func motion(sector: Sector, ground: OuterPatrol) -> void:
	var settings := GameSettings.new()
	settings.reduce_motion = false
	ground.settings = settings
	ground._process(0.1)
	var rock := sector.get_node("Map2Rocks").get_child(0) as MeshInstance3D
	var place := rock.global_position
	var start := rock.basis
	ground._process(1.0)
	check(not rock.basis.is_equal_approx(start), "Physical asteroids turn slowly")
	check(start.x.angle_to(rock.basis.x) < deg_to_rad(2.0), "Rocks turn by less than two degrees a second")
	check(rock.global_position == place, "Turning never moves a rock off its collider")
	for i in 2000:
		ground._process(0.05)
	check(absf(rock.basis.x.length() / start.x.length() - 1.0) < 0.001, "Long sessions keep each rock's size")
	settings.reduce_motion = true
	start = rock.basis
	ground._process(1.0)
	check(rock.basis == start, "Reduce motion holds every rock still")


func sightline(sector: Sector, ground: OuterPatrol) -> void:
	var foe := sector.aliens.values()[0] as Alien
	sector.target = foe
	ground._process(0.0)
	check(ground.focus == Vector4(foe.global_position.x, foe.global_position.y, foe.global_position.z, 1.0),
		"Scenery clears the line to the selected target")
	for finish in ground.passable:
		check(finish.get_shader_parameter("sightline") == ground.focus, "Every passable surface follows the target")
	for kind: String in OuterPatrol.ROCKS:
		var began := Time.get_ticks_usec()
		var cells := RockSolid.fill(OuterPatrol.body(kind))
		var filled := cells.count(255) / float(cells.size())
		print("%s: %.2f solid in %.1f ms" % [kind, filled, (Time.get_ticks_usec() - began) / 1000.0])
		check(filled > 0.2 and filled < 0.8, "%s is solid inside and open around its edges" % kind)
		check(OuterPatrol.surface(kind, false).get_shader_parameter("rock_volume") == RockSolid.volume(OuterPatrol.body(kind)),
			"%s hides its far folds behind its own volume" % kind)
	var ball := SphereMesh.new()
	var round_cells := RockSolid.fill(ball)
	var middle := RockSolid.CELLS / 2
	check(absf(round_cells.count(255) / float(round_cells.size()) - PI / 6.0) < 0.03
		and round_cells[(middle * RockSolid.CELLS + middle) * RockSolid.CELLS + middle] == 255 and round_cells[0] == 0,
		"The volume of a sphere matches the sphere")
	# A rock the camera went through stays away while the ship flies on ahead.
	var slab := MeshInstance3D.new()
	slab.mesh = ball
	slab.scale = Vector3.ONE * 100.0
	slab.material_override = ShaderMaterial.new()
	RockSolid.fit(slab.material_override, ball)
	root.add_child(slab)
	var slabs: Array[MeshInstance3D] = [slab]
	var finishes: Array[ShaderMaterial] = [slab.material_override]
	var skim := RockSolid.Passage.new()
	skim.follow(slabs, Transform3D(Basis.IDENTITY, Vector3(0, 0, 60)), 0.1, finishes)
	check(skim.open.is_empty(), "Skimming past a rock leaves it solid")
	# Fly 40 m/s out of the middle, to 80 m away, then do something else.
	for turn: String in ["on", "turn", "stop", "back"]:
		var passage := RockSolid.Passage.new()
		var view := Transform3D.IDENTITY
		for i in 21:
			view.origin.z = -4.0 * i
			passage.follow(slabs, view, 0.1, finishes)
		var passed: PackedVector4Array = slab.material_override.get_shader_parameter("passed")
		check(passed.size() == 4 and passed[0] == Vector4(0, 0, 0, 1), "A rock stays hidden while the ship flies on from it")
		if turn == "turn":
			view.basis = Basis(Vector3.UP, PI * 0.5)
		for i in 7:
			view.origin.z += {"on": -4.0, "turn": -4.0, "stop": 0.0, "back": 4.0}[turn]
			passage.follow(slabs, view, 0.1, finishes)
		passed = slab.material_override.get_shader_parameter("passed")
		if turn == "on":
			check(passed[0].w == 1.0, "The rock is still away a moment later")
			for i in 10:
				view.origin.z -= 4.0
				passage.follow(slabs, view, 0.1, finishes)
			passed = slab.material_override.get_shader_parameter("passed")
		check(passage.open.is_empty() and passed[0].w == 0.0, "The rock returns: " + turn)
	slab.free()
	# A rock right beside the eye must be able to open; a distant one stays cheap.
	var eye := ground.rocks[0].global_position
	sector.target = null
	ground._process(0.0)
	check(ground.focus == Vector4.ZERO, "Dropping the target restores the scenery")
	ground.open_up(eye)
	check(ground.rocks[0].material_override == OuterPatrol.surface(ground.rocks[0].get_meta("rock"), false),
		"A rock around the camera can crumble")
	ground.open_up(eye + Vector3(0, 0, 500))
	check(ground.rocks[0].material_override == OuterPatrol.surface(ground.rocks[0].get_meta("rock"), true),
		"A rock well away from the hull stays solid")
	ground.open_up(eye + Vector3(0, 0, 6000))
	check(ground.rocks[0].material_override == OuterPatrol.rubble(false), "A rock deep in the haze uses the plain surface")
