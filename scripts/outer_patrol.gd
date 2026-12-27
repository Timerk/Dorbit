class_name OuterPatrol
extends Node3D
## Quarried rock, stranded machinery and dust across M2. Client-only: the server
## knows nothing here, so none of it collides. Rocks stand clear of every route
## in the sector (see routes), and the shaders crumble them ahead of a hull and
## along the line of fire. The physical asteroids, the vein and the ore bodies
## of the Kepler hub take their look from the same kit.

const ART := "res://assets/sector/patrol/"
const ROCKS: Array[String] = ["bench", "ledge", "fin", "boulder-a", "boulder-b", "boulder-c"]
## Compact members of the kit. They fill the sphere the server collides with.
const PHYSICAL: Array[String] = ["boulder-a", "boulder-b", "boulder-c"]
## Rock surfaces stay at least this far from the routes ships fly between contacts.
const ROUTE_CLEARANCE := 46.0
## Bodies this close cast and receive shadows; the ring beyond does neither.
const SHADOW_REACH := 900.0
## Range where a large rock drops its own relief for the plain chip surface.
const HAZED := 1350.0
const GRIT := Color("8d6544")
const GRIT_SCATTER := Vector3(0.50, 0.29, 0.13)
const TURN := 0.010
## The quarry's beds dip the same way across the sector.
const DIP := Vector3(0.10, 0.0, -0.17)

## Composed by eye for the 65 degree chase camera: [rock, position, rotation in
## degrees, size in metres per model unit]. Sizes are roughly half-extents.
const SET_PIECE := [
	# Right foreground: the ledge the cutter was working, below the lane to M4.
	["ledge", Vector3(212, -208, 640), Vector3(6, 24, 15), Vector3(105, 78, 95)],
	["bench", Vector3(330, -262, 520), Vector3(-4, 208, 12), Vector3(118, 92, 104)],
	["boulder-a", Vector3(118, -232, 590), Vector3(20, 40, 8), 26.0],
	["boulder-c", Vector3(150, -262, 700), Vector3(8, 130, -14), 34.0],
	["fin", Vector3(268, -246, 470), Vector3(10, 70, -22), 58.0],
	# The far wall of the same cut, stepping down towards the planet.
	["bench", Vector3(250, -306, 180), Vector3(4, 150, 10), Vector3(120, 84, 100)],
	["ledge", Vector3(150, -276, 60), Vector3(-6, 300, 8), Vector3(84, 60, 78)],
	["boulder-b", Vector3(196, -170, 268), Vector3(30, 20, 10), 24.0],
	# Left foreground: the bench where the hauler broke its back.
	["bench", Vector3(-262, -306, 430), Vector3(3, 18, -9), Vector3(128, 84, 112)],
	["ledge", Vector3(-150, -330, 300), Vector3(-5, 200, -6), Vector3(100, 66, 88)],
	["boulder-c", Vector3(-150, -250, 470), Vector3(12, 80, 20), 22.0],
	["boulder-a", Vector3(-372, -262, 330), Vector3(-10, 30, 16), 40.0],
	["fin", Vector3(-330, -240, 180), Vector3(8, 120, 20), 52.0],
	# Broken pillars that frame the wheel from the lane.
	["fin", Vector3(-96, 118, 330), Vector3(16, 40, 24), 36.0],
	["boulder-b", Vector3(-96, 41, 290), Vector3(40, 10, 30), 17.0],
	["boulder-a", Vector3(157, 131, 254), Vector3(24, 60, -20), 22.0],
]
## Banks beyond the lane and around the hunting grounds: [centre, half-extents,
## large rocks, small rocks, size of the largest].
const BANKS := [
	# Ahead of the arrival, under the planet and beside the wheel.
	[Vector3(640, -330, -1330), Vector3(330, 130, 260), 12, 80, 140.0],
	[Vector3(-560, -420, -1500), Vector3(330, 130, 260), 10, 70, 130.0],
	[Vector3(1300, -260, -2350), Vector3(520, 170, 360), 11, 50, 190.0],
	[Vector3(120, -640, -2700), Vector3(560, 160, 330), 10, 40, 180.0],
	# Irregular shoals ring the patrol area, with open sky between them.
	[Vector3(1290, -120, 90), Vector3(220, 170, 330), 13, 100, 140.0],
	[Vector3(1230, 330, -830), Vector3(260, 140, 260), 10, 70, 115.0],
	[Vector3(980, -170, 1060), Vector3(300, 160, 250), 12, 90, 130.0],
	[Vector3(-1010, -230, 1010), Vector3(290, 150, 260), 12, 90, 130.0],
	[Vector3(-1370, 90, 60), Vector3(210, 170, 330), 12, 90, 128.0],
	[Vector3(180, -1190, -260), Vector3(360, 130, 330), 8, 40, 100.0],
	[Vector3(-300, 1230, 160), Vector3(320, 120, 300), 6, 34, 78.0],
	# Company for the outer survey sites.
	[Vector3(2260, 330, -900), Vector3(330, 150, 300), 9, 50, 120.0],
	[Vector3(1750, -640, 1330), Vector3(300, 130, 280), 9, 50, 120.0],
	[Vector3(-1650, 340, 1950), Vector3(330, 150, 250), 9, 50, 120.0],
	[Vector3(-1900, -760, -900), Vector3(420, 130, 330), 9, 50, 130.0],
]
## Loose stone near the set piece: [centre, half-extents, count, largest].
const SPALL := [
	[Vector3(190, -150, 590), Vector3(130, 50, 130), 130, 6.0],
	[Vector3(-230, -210, 400), Vector3(130, 50, 130), 130, 6.0],
	[Vector3(200, -160, 160), Vector3(130, 60, 150), 110, 6.5],
	[Vector3(-98, 84, 306), Vector3(60, 60, 80), 60, 4.5],
	[Vector3(155, 122, 262), Vector3(60, 60, 90), 60, 4.5],
	[Vector3(0, -40, 420), Vector3(150, 110, 330), 150, 3.0],
]
## Dust sheets: [centre, width, height, strength].
const SHEETS := [
	[Vector3(420, -330, -260), 1100.0, 420.0, 0.75],
	[Vector3(-420, -360, -200), 1100.0, 420.0, 0.75],
	[Vector3(700, -340, -1750), 1900.0, 640.0, 1.0],
	[Vector3(-700, -430, -1950), 2100.0, 700.0, 1.0],
	[Vector3(1650, -120, -200), 1700.0, 760.0, 0.9],
	[Vector3(-1750, 40, 200), 1700.0, 720.0, 0.8],
	[Vector3(1300, -160, 1450), 1800.0, 760.0, 0.8],
	[Vector3(-1300, -200, 1400), 1800.0, 760.0, 0.8],
	[Vector3(300, -500, -3600), 4200.0, 1150.0, 1.0],
]
## Machines stranded along the lane: [model, position, rotation, scale, wear].
const MACHINES := [
	# The cutter still grips the lip of the ledge it was working.
	["cutter", Vector3(98, -176, 652), Vector3(-20, -117, 12), 1.5, 0.30],
	# The hauler came down across the bench and broke its back there.
	["hauler", Vector3(-262, -212, 420), Vector3(-10, 128, 9), 1.25, 0.85],
	# Two more of its convoy, adrift beyond the working ground.
	["hauler", Vector3(-2300, 120, -7100), Vector3(24, 60, 38), 7.5, 0.6],
	["hauler", Vector3(5900, -1650, -4100), Vector3(-18, 212, -26), 8.5, 0.7],
]
## Physical ground: no loose scenery may pose as part of it.
const KEEP_OUT := 330.0

static var _bodies: Dictionary[String, Mesh] = {}
static var _surfaces: Dictionary[String, ShaderMaterial] = {}

var flight: Sector
var settings: GameSettings
var rocks: Array[MeshInstance3D] = []
var reaches: PackedFloat32Array = []
var spinning: Array[Node3D] = []
var spins: PackedVector3Array = []
var fine: Array[MultiMeshInstance3D] = []
var passable: Array[ShaderMaterial] = []
var sheets: MultiMeshInstance3D
var focus := Vector4.ZERO
var passage := RockSolid.Passage.new()
var adopted := false


static func build(parent: Node3D, sector: Sector, preferences: GameSettings) -> OuterPatrol:
	var ground := OuterPatrol.new()
	ground.name = "OuterPatrol"
	ground.flight = sector
	ground.settings = preferences
	# Placed in flight metres, whatever scale the distant scenery uses.
	ground.scale = Vector3.ONE / parent.scale.x
	parent.add_child(ground)
	ground.populate()
	dress_belt(parent)
	dress_grit(parent.get_node("MineralGrit"))
	if preferences:
		ground.apply(preferences)
	return ground


## Every straight run pilots and the autopilot make between contacts.
static func routes(map: int = 1) -> Array[PackedVector3Array]:
	var gates: Array[Vector3] = []
	for gate: Vector3 in SectorMaps.endpoints(map).values():
		gates.append(gate)
	var ends := gates.duplicate()
	ends.append(ExpeditionSites.relay(map) - SectorMaps.origin(map))
	ends.append(ExpeditionSites.hub(map) - SectorMaps.origin(map))
	ends.append(ExpeditionSites.memory(map) - SectorMaps.origin(map))
	for slot in ExpeditionSites.SLOTS:
		ends.append(ExpeditionSites.point(map, slot) - SectorMaps.origin(map))
	var result: Array[PackedVector3Array] = []
	for end in ends:
		result.append(PackedVector3Array([Vector3.ZERO, end]))
	for gate in gates:
		for end in ends:
			if end != gate:
				result.append(PackedVector3Array([gate, end]))
	return result


static func route_distance(point: Vector3, lines: Array[PackedVector3Array]) -> float:
	var nearest := INF
	for line in lines:
		nearest = minf(nearest, point.distance_to(Geometry3D.get_closest_point_to_segment(point, line[0], line[1])))
	return nearest


static func body(rock: String, folder: String = ART) -> Mesh:
	var path := folder + rock + ".glb"
	if not _bodies.has(path):
		var source := (load(path) as PackedScene).instantiate()
		_bodies[path] = (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		source.free()
	return _bodies[path]


static func shared(surface: ShaderMaterial) -> ShaderMaterial:
	surface.set_shader_parameter("stone", load(ART + "sandstone-albedo.webp"))
	surface.set_shader_parameter("stone_normal", load(ART + "sandstone-normal.webp"))
	surface.set_shader_parameter("stone_mask", load(ART + "sandstone-mask.webp"))
	surface.set_shader_parameter("patches", load(HuntingLane.ART + "vapour.webp"))
	surface.set_shader_parameter("sun_direction", Basis.from_euler(SectorBackdrop.sun_rotation(1) * PI / 180.0).z)
	return surface


static func surface(rock: String, solid: bool) -> ShaderMaterial:
	var key := "%s-%s" % [rock, solid]
	if not _surfaces.has(key):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/sandstone.gdshader") if solid else preload("res://shaders/sandstone_passable.gdshader")
		finish.set_shader_parameter("relief", load(ART + rock + "-normal.webp"))
		finish.set_shader_parameter("wear", load(ART + rock + "-mask.webp"))
		if not solid:
			RockSolid.fit(finish, body(rock))
		_surfaces[key] = finish
	return _surfaces[key]


## Low-detail rock for instanced chips, or for the belt on the horizon.
static func rubble(horizon: bool) -> ShaderMaterial:
	var key := "horizon" if horizon else "rubble"
	if not _surfaces.has(key):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/sandstone_far.gdshader")
		if horizon:
			finish.set_shader_parameter("haze_range", Vector2(1800.0, 9500.0))
			finish.set_shader_parameter("grain_size", 190.0)
			finish.set_shader_parameter("bed_size", 210.0)
			finish.set_shader_parameter("bedding", 0.55)
			finish.set_shader_parameter("relief_range", Vector2(7000.0, 15000.0))
			finish.set_shader_parameter("vanish", 1100.0)
		_surfaces[key] = finish
	return _surfaces[key]


## The visual inside a physical asteroid. Its mesh fits the unit sphere the
## server collides with, so it can turn without opening a gap.
static func physical_rock(index: int, radius: float) -> MeshInstance3D:
	var rock := MeshInstance3D.new()
	var kind := PHYSICAL[index % PHYSICAL.size()]
	rock.name = "Sandstone%d" % index
	rock.mesh = body(kind)
	rock.material_override = surface(kind, true)
	rock.scale = Vector3.ONE * radius
	return rock


## The pit wall behind the bucket wheel, or its mirrored twin at the depot. The
## haul roads and lamps of patrol-quarry.glb rest on its steps.
static func terraces(depot: bool) -> MeshInstance3D:
	if not _surfaces.has("terraces"):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/sandstone.gdshader")
		finish.set_shader_parameter("relief", load(ART + "terraces-normal.webp"))
		finish.set_shader_parameter("wear", load(ART + "terraces-mask.webp"))
		finish.set_shader_parameter("grain_size", 760.0)
		finish.set_shader_parameter("bed_size", 900.0)
		finish.set_shader_parameter("haze_range", Vector2(3500.0, 15000.0))
		finish.set_shader_parameter("works", 1.0)
		_surfaces["terraces"] = finish
	var wall := MeshInstance3D.new()
	wall.name = "Terraces"
	wall.mesh = body("terraces")
	wall.material_override = _surfaces["terraces"]
	wall.scale = Vector3(-780, 780, 780) if depot else Vector3.ONE * 1100.0
	wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return wall


static func machine(model: String, wear: float) -> MeshInstance3D:
	var key := "machine-" + model
	if not _surfaces.has(key):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/patrol_machine.gdshader")
		finish.set_shader_parameter("age", wear)
		SurfaceKit.apply(finish)
		_surfaces[key] = finish
	var node := MeshInstance3D.new()
	node.name = model.capitalize()
	node.mesh = body(model)
	node.material_override = _surfaces[key]
	return node


## The alien collectors over the planet: sculpted claws in place of the block
## assembly the other sectors use. Position, size and stream stay the same.
static func dress_collectors(backdrop: Node3D) -> void:
	if not _surfaces.has("shell"):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/patrol_shell.gdshader")
		finish.set_shader_parameter("haze_range", Vector2(3500.0, 26000.0))
		finish.set_shader_parameter("kit_weather", load(SurfaceKit.FOLDER + "weather.png"))
		_surfaces["shell"] = finish
	for collector in backdrop.get_children():
		if not collector.has_meta("collector_radius"):
			continue
		var size: float = collector.get_meta("collector_radius")
		for part in collector.get_children():
			part.free()
		var claws := MeshInstance3D.new()
		claws.name = "Claws"
		claws.mesh = body("collector")
		claws.material_override = _surfaces["shell"]
		claws.scale = Vector3.ONE * size
		claws.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		collector.add_child(claws)


## Outer Patrol carries the same stone out to the horizon.
static func dress_belt(backdrop: Node3D) -> void:
	for variant in 3:
		var belt := backdrop.get_node("AsteroidBelt%d" % variant) as MultiMeshInstance3D
		belt.multimesh.mesh = body(["fin-far", "ledge-far", "boulder-c-far"][variant])
		belt.material_override = rubble(true)


## Loose slivers beside the hull: broken sandstone in amber light.
static func dress_grit(grit: MultiMeshInstance3D) -> void:
	grit.multimesh.mesh = body("chip")
	var finish := grit.material_override as ShaderMaterial
	finish.set_shader_parameter("stone", load(ART + "sandstone-albedo.webp"))
	finish.set_shader_parameter("mineral", GRIT)
	finish.set_shader_parameter("fresh", GRIT.lightened(0.18))
	finish.set_shader_parameter("scatter", GRIT_SCATTER)
	finish.set_shader_parameter("rim", Vector3(0.12, 0.065, 0.028))


## Tiny stand-ins with the vertex layouts of the real thing, drawn behind the
## menu so the first jump to M2 finds these shaders compiled. No textures needed.
static func warm_probe() -> Node3D:
	var probe := Node3D.new()
	for entry: Array in [
		["boulder-b", preload("res://shaders/sandstone.gdshader")],
		["boulder-b", preload("res://shaders/sandstone_passable.gdshader")],
		["boulder-b", preload("res://shaders/sandstone_far.gdshader")],
		["cutter", preload("res://shaders/patrol_machine.gdshader")],
		["cutter", preload("res://shaders/patrol_shell.gdshader")],
		["cutter", preload("res://shaders/patrol_quarry.gdshader")],
	]:
		var stand_in := MeshInstance3D.new()
		stand_in.mesh = body(entry[0])
		probe.add_child(stand_in)
		dab(stand_in, entry[1])
	for entry: Array in [
		[body("boulder-b-far"), preload("res://shaders/sandstone_far.gdshader")],
		[BoxMesh.new(), preload("res://shaders/patrol_works.gdshader")],
	]:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = entry[0]
		batch.instance_count = 1
		batch.set_instance_transform(0, Transform3D.IDENTITY)
		var stand_in := MultiMeshInstance3D.new()
		stand_in.multimesh = batch
		probe.add_child(stand_in)
		dab(stand_in, entry[1])
	return probe


static func dab(stand_in: GeometryInstance3D, shader: Shader) -> void:
	var finish := ShaderMaterial.new()
	finish.shader = shader
	stand_in.material_override = finish
	stand_in.scale = Vector3.ONE * 0.05
	stand_in.position.x = (stand_in.get_index() - 3) * 0.12


func populate() -> void:
	var lines := routes()
	var rng := RandomNumberGenerator.new()
	rng.seed = 41907
	for piece: Array in SET_PIECE:
		var turn: Vector3 = piece[2] * PI / 180.0
		add_rock(piece[0], Transform3D(Basis.from_euler(turn).scaled_local(piece[3] if piece[3] is Vector3 else Vector3.ONE * float(piece[3])), piece[1]), rng)
	for spec: Array in MACHINES:
		var node := machine(spec[0], spec[4])
		node.position = spec[1]
		node.rotation_degrees = spec[2]
		node.scale = Vector3.ONE * float(spec[3])
		add_child(node)
		passable.append(node.material_override)
	var loose: Dictionary[String, Array] = {}
	for bank: Array in BANKS:
		scatter(bank, lines, rng, loose)
	for spill: Array in SPALL:
		for i in int(spill[2]):
			var at := within(spill[0], spill[1], rng)
			var size := lerpf(0.45, float(spill[3]), pow(rng.randf(), 3.2))
			if route_distance(at, lines) > size + 24.0:
				chip(loose, at, size, rng)
	chips(loose)
	dust_sheets(rng)
	for rock in ROCKS:
		passable.append(surface(rock, false))


## Denser towards the middle of a bank, thinning along its long axis.
static func within(centre: Vector3, extent: Vector3, rng: RandomNumberGenerator) -> Vector3:
	return centre + Vector3(rng.randfn(0.0, 0.46), rng.randfn(0.0, 0.42), rng.randfn(0.0, 0.46)).limit_length(1.25) * extent


## Metres to the nearest ground the server collides with, or a survey site.
static func grounded(point: Vector3) -> float:
	var nearest := point.distance_to(ExpeditionSites.hub(1) - SectorMaps.origin(1)) - 330.0
	for vein: Vector3 in FieldTerrain.VEINS:
		nearest = minf(nearest, point.distance_to(vein) - 60.0)
	for slot in ExpeditionSites.SLOTS:
		nearest = minf(nearest, point.distance_to(ExpeditionSites.point(1, slot) - SectorMaps.origin(1)))
	return nearest


func scatter(bank: Array, lines: Array[PackedVector3Array], rng: RandomNumberGenerator, loose: Dictionary[String, Array]) -> void:
	var placed: Array[Vector4] = []
	for i in int(bank[2]):
		# A few dominant masses, then their debris.
		var size := float(bank[4]) * (1.0 if i == 0 else lerpf(0.16, 0.72, pow(rng.randf(), 1.7)))
		var kind: String = ["bench", "ledge", "bench", "fin", "ledge", "boulder-c", "bench"][i % 7]
		for attempt in 24:
			var at := within(bank[0], bank[1], rng)
			var clear := at.length() > Sector.CORE_RADIUS - 120.0 + size and route_distance(at, lines) > size * 1.5 + ROUTE_CLEARANCE
			clear = clear and grounded(at) > KEEP_OUT + size
			for other in placed:
				clear = clear and at.distance_to(Vector3(other.x, other.y, other.z)) > (size + other.w) * 0.52
			if clear:
				placed.append(Vector4(at.x, at.y, at.z, size))
				var shape := Vector3(rng.randf_range(0.86, 1.22), rng.randf_range(0.76, 1.05), rng.randf_range(0.86, 1.15))
				# Large pieces keep the dip of the quarry; small ones have tumbled.
				var loosened := 0.16 if size > 45.0 else 0.62
				var turn := DIP + Vector3(rng.randf_range(-loosened, loosened), rng.randf() * TAU, rng.randf_range(-loosened, loosened))
				add_rock(kind, Transform3D(Basis.from_euler(turn).scaled_local(shape * size), at), rng)
				break
	for i in int(bank[3]):
		# Rubble hangs around the large pieces, not evenly through the bank.
		var at := within(bank[0], bank[1] * 1.15, rng)
		if not placed.is_empty() and rng.randf() < 0.72:
			var host := placed[rng.randi() % placed.size()]
			at = Vector3(host.x, host.y, host.z) + Vector3(rng.randfn(), rng.randfn() * 0.6, rng.randfn()) * host.w * 1.25
		var size := lerpf(1.6, 13.0, pow(rng.randf(), 2.6))
		if route_distance(at, lines) > size + 30.0 and grounded(at) > 200.0:
			chip(loose, at, size, rng)


func add_rock(kind: String, pose: Transform3D, rng: RandomNumberGenerator) -> void:
	var rock := MeshInstance3D.new()
	rock.mesh = body(kind)
	rock.material_override = surface(kind, true)
	rock.transform = pose
	rock.set_meta("rock", kind)
	if pose.origin.length() > SHADOW_REACH or pose.basis.y.length() < 36.0:
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rock)
	rocks.append(rock)
	var half := rock.mesh.get_aabb().size.length() * 0.5
	reaches.append(half * maxf(pose.basis.x.length(), maxf(pose.basis.y.length(), pose.basis.z.length())))
	rock.lod_bias = 1.15
	if pose.basis.x.length() < 40.0:
		turning(rock, rng)


func turning(rock: Node3D, rng: RandomNumberGenerator) -> void:
	spinning.append(rock)
	spins.append(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized() * TURN * rng.randf_range(0.5, 1.8))


## A material that can crumble also runs in full before every depth test. Only
## rocks near the hull or across the line of fire carry it.
func open_up(eye: Vector3) -> void:
	for i in rocks.size():
		var rock := rocks[i]
		var middle := rock.global_position
		var near := middle.distance_to(eye) < reaches[i] + 50.0
		if near:
			# Large slabs reach far beyond their thickness. Measure to the box.
			var box := rock.mesh.get_aabb()
			var local := rock.global_transform.affine_inverse() * eye
			near = (rock.global_transform * local.clamp(box.position, box.end)).distance_to(eye) < 50.0
		if not near and focus.w > 0.0:
			var aim := Vector3(focus.x, focus.y, focus.z)
			near = middle.distance_to(Geometry3D.get_closest_point_to_segment(middle, eye, aim)) < reaches[i] + 20.0
		near = near or passage.open.has(rock)
		# Deep in the haze a bank reads by outline and light alone.
		var finish := rubble(false) if middle.distance_to(eye) - reaches[i] > HAZED else surface(rock.get_meta("rock"), not near)
		if rock.material_override != finish:
			rock.material_override = finish


## The physical asteroids turn too, inside the spheres that stand for them.
func adopt() -> void:
	var physical := flight.get_node_or_null("Map2Rocks") if flight else null
	if physical == null:
		return
	adopted = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 7302
	for rock: Node3D in physical.get_children():
		turning(rock, rng)


static func chip(loose: Dictionary[String, Array], at: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	var kind: String = ["ledge", "fin", "boulder-b", "boulder-c", "boulder-a"][mini(int(rng.randf() * rng.randf() * 7.0), 4)]
	var shape := Vector3(rng.randf_range(0.7, 1.4), rng.randf_range(0.5, 0.95), rng.randf_range(0.7, 1.2)) * size
	var pose := Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU).scaled_local(shape), at)
	# One batch per kind and per side of the map keeps culling useful.
	var key := "%s %d" % [kind, posmod(roundi(atan2(at.x, -at.z) / (TAU / 5.0)), 5)]
	if not loose.has(key):
		loose[key] = []
	loose[key].append([pose, rng.randf()])


func chips(loose: Dictionary[String, Array]) -> void:
	for key: String in loose:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = body(key.get_slice(" ", 0) + "-far")
		var poses: Array = loose[key]
		batch.instance_count = poses.size()
		for i in poses.size():
			batch.set_instance_transform(i, poses[i][0])
			batch.set_instance_color(i, Color(poses[i][1], 0, 0))
		var layer := MultiMeshInstance3D.new()
		layer.name = "Rubble-" + key.replace(" ", "-")
		layer.multimesh = batch
		layer.material_override = rubble(false)
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(layer)
		fine.append(layer)


func dust_sheets(rng: RandomNumberGenerator) -> void:
	sheets = dust_layer(SHEETS, rng, Color("5f3a17"))
	sheets.name = "QuarryDust"
	add_child(sheets)


static func dust_layer(layout: Array, rng: RandomNumberGenerator, tint: Color) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = layout.size()
	for i in layout.size():
		var sheet: Array = layout[i]
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sheet[1], sheet[2], 1.0)), sheet[0]))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), sheet[3]))
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://shaders/lane_dust.gdshader")
	finish.set_shader_parameter("vapour", load(HuntingLane.ART + "vapour.webp"))
	finish.set_shader_parameter("tint", tint)
	var layer := MultiMeshInstance3D.new()
	layer.multimesh = batch
	layer.material_override = finish
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader turns each sheet to the camera; cull by its full reach.
	layer.extra_cull_margin = 4000.0
	return layer


## Presets scale the fine material. Every rock and wreck stays on Low, so the
## route reads the same for each pilot.
func apply(preferences: GameSettings) -> void:
	settings = preferences
	var low := preferences.effects_quality < 2
	for layer in fine:
		layer.multimesh.visible_instance_count = layer.multimesh.instance_count / 2 if low else -1
	if sheets:
		sheets.multimesh.visible_instance_count = 6 if low else -1
		(sheets.material_override as ShaderMaterial).set_shader_parameter("soften", not low)
	for finish: ShaderMaterial in _surfaces.values():
		finish.set_shader_parameter("close_grain", not low)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var aim := Vector4.ZERO
	if flight and is_instance_valid(flight.target):
		var p := flight.target.global_position
		aim = Vector4(p.x, p.y, p.z, 1.0)
	if aim != focus:
		focus = aim
		for finish in passable:
			finish.set_shader_parameter("sightline", aim)
	var camera := get_viewport().get_camera_3d()
	if camera:
		open_up(camera.global_position)
		passage.follow(rocks, camera.global_transform, delta, passable)
	if settings and settings.reduce_motion:
		return
	if not adopted:
		adopt()
	for i in spinning.size():
		var axis := spins[i]
		spinning[i].basis = spinning[i].basis.rotated(axis.normalized(), axis.length() * delta)
