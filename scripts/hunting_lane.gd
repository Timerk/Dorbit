class_name HuntingLane
extends Node3D
## The rock banks and torn frigate outbound from Outpost 01. Client-only: the
## server knows nothing here, so none of it collides. Rocks stand clear of every
## route in M1 (see routes), and the shaders crumble them ahead of a hull and
## along the line of fire. The 24 physical asteroids take their look from here too.

const ART := "res://assets/sector/lane/"
const ROCKS: Array[String] = ["cliff", "wedge", "cleft", "sail", "fragment-a", "fragment-b", "fragment-c"]
## Compact members of the kit. They fill the sphere the server collides with.
const PHYSICAL: Array[String] = ["fragment-a", "fragment-c", "fragment-b"]
## Rock surfaces stay at least this far from the routes ships fly between contacts.
const ROUTE_CLEARANCE := 46.0
## Bodies this close cast and receive shadows; the ring beyond does neither.
const SHADOW_REACH := 900.0
## Range where a large rock drops its own relief for the plain chip surface.
const HAZED := 1350.0
const MINERAL := Color("b9c1cf")
const HAZE := Color("10263f")
const LAMP := Color("ff9a3a")
## Loose slivers beside the hull, in the dark of the basalt they came from.
const GRIT := Color("6d7582")
const TURN := 0.011

## Composed by eye for the 65 degree chase camera: [rock, position, rotation in
## degrees, size in metres per model unit]. Sizes are roughly half-extents.
## The cliff fills the pocket between the gate lane and the two cross runs to the
## western arena portal; hunting_lane_test measures what is left on each side.
const SET_PIECE := [
	# Left foreground: the column cliff, seen past its stepped side.
	["cliff", Vector3(-79.4, 5.6, -492.3), Vector3(-2.3, 8.7, -9.5), Vector3(60, 85, 54)],
	["wedge", Vector3(-132, -62, -452), Vector3(16, 118, 12), 40.0],
	["fragment-b", Vector3(-104, -46, -596), Vector3(30, 60, 10), 17.0],
	# Left bank, stepping away under the planet.
	["cleft", Vector3(-236, -28, -742), Vector3(8, 40, 14), 52.0],
	["wedge", Vector3(-178, -52, -792), Vector3(-8, 24, -10), 44.0],
	["fragment-a", Vector3(-262, 52, -818), Vector3(20, 80, 40), 30.0],
	["fragment-c", Vector3(-196, 8, -872), Vector3(70, 10, 20), 23.0],
	["fragment-c", Vector3(-118, -14, -742), Vector3(24, 70, 12), 20.0],
	["cleft", Vector3(-150, -70, -860), Vector3(-12, 130, 18), 34.0],
	["fragment-a", Vector3(-104, -58, -905), Vector3(50, 15, 30), 14.0],
	["fragment-b", Vector3(-150, 2, -930), Vector3(14, 200, 48), 19.0],
	["sail", Vector3(-318, -34, -902), Vector3(10, 150, 24), 58.0],
	# Right foreground: a cleft block low in the corner of the view.
	["cleft", Vector3(112, -46, -508), Vector3(-14, 205, -16), 47.0],
	["fragment-a", Vector3(62, -72, -566), Vector3(12, 40, 70), 15.0],
	# Right bank, piled around the frigate.
	["fragment-c", Vector3(176, -52, -652), Vector3(10, 200, 30), 36.0],
	["cleft", Vector3(262, -78, -686), Vector3(20, 80, -8), 62.0],
	["wedge", Vector3(212, -96, -772), Vector3(4, 196, 9), 60.0],
	["fragment-a", Vector3(175, 80, -1040), Vector3(48, 20, 12), 35.0],
	["fragment-b", Vector3(208, 54, -958), Vector3(8, 60, 33), 27.0],
	["fragment-c", Vector3(116, 28, -966), Vector3(18, 130, 60), 15.0],
]
const WRECK_POSITION := Vector3(196, 18, -742)
const WRECK_SCALE := 1.12
const WRECK_ROTATION := Vector3(-7, 17, 13)
## Banks beyond the lane and around the hunting grounds: [centre, half-extents,
## large rocks, small rocks, size of the largest].
const BANKS := [
	# Two receding arms beyond the gate leave the haze open between them.
	[Vector3(-470, -70, -1330), Vector3(230, 110, 230), 9, 60, 74.0],
	[Vector3(420, -40, -1420), Vector3(210, 120, 210), 8, 56, 66.0],
	[Vector3(-330, -110, -2050), Vector3(330, 120, 330), 10, 60, 105.0],
	[Vector3(560, 20, -2250), Vector3(330, 150, 330), 10, 60, 112.0],
	[Vector3(-780, 30, -2950), Vector3(520, 170, 380), 11, 40, 150.0],
	[Vector3(860, -160, -3250), Vector3(560, 170, 380), 11, 40, 160.0],
	# Irregular shoals ring the patrol area, with open sky between them.
	[Vector3(-1220, -160, -420), Vector3(210, 150, 330), 13, 100, 135.0],
	[Vector3(-1330, 270, 560), Vector3(200, 120, 280), 9, 70, 105.0],
	[Vector3(1190, -330, 260), Vector3(220, 150, 330), 13, 100, 140.0],
	[Vector3(-420, -300, 1320), Vector3(350, 120, 220), 12, 90, 125.0],
	[Vector3(720, 190, 1310), Vector3(280, 160, 220), 11, 80, 120.0],
	[Vector3(180, -1190, -260), Vector3(360, 130, 330), 8, 40, 92.0],
	[Vector3(-260, 1230, 220), Vector3(300, 120, 300), 6, 34, 74.0],
]
## Loose stone near the set piece: [centre, half-extents, count, largest].
const SPALL := [
	[Vector3(-150, -30, -560), Vector3(62, 74, 110), 90, 5.0],
	[Vector3(-232, 4, -800), Vector3(110, 70, 120), 120, 7.0],
	[Vector3(180, -52, -640), Vector3(96, 60, 120), 130, 6.5],
	[Vector3(172, 60, -950), Vector3(92, 74, 90), 90, 6.0],
	[Vector3(118, -70, -500), Vector3(50, 40, 60), 46, 3.4],
	[Vector3(-190, 0, -240), Vector3(120, 90, 170), 80, 3.6],
	[Vector3(190, 0, -240), Vector3(120, 90, 170), 80, 3.6],
]
## Dust sheets: [centre, width, height, strength].
const SHEETS := [
	[Vector3(-190, 10, -1080), 900.0, 420.0, 0.75],
	[Vector3(260, 0, -1180), 900.0, 430.0, 0.70],
	[Vector3(30, -60, -1700), 1900.0, 620.0, 1.0],
	[Vector3(-520, 0, -2500), 2400.0, 820.0, 0.9],
	[Vector3(700, 40, -2800), 2400.0, 860.0, 0.9],
	[Vector3(0, -40, -3700), 4200.0, 1150.0, 1.0],
	[Vector3(-1500, -60, 100), 1700.0, 720.0, 0.8],
	[Vector3(1450, -260, 260), 1700.0, 700.0, 0.8],
	[Vector3(100, -120, 1650), 2100.0, 760.0, 0.8],
]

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
var lamps: Array[OmniLight3D] = []
var sheets: MultiMeshInstance3D
var focus := Vector4.ZERO
var adopted := false


static func build(parent: Node3D, sector: Sector, preferences: GameSettings) -> HuntingLane:
	var lane := HuntingLane.new()
	lane.name = "HuntingLane"
	lane.flight = sector
	lane.settings = preferences
	# Placed in flight metres, whatever scale the distant scenery uses.
	lane.scale = Vector3.ONE / parent.scale.x
	parent.add_child(lane)
	lane.populate()
	if preferences:
		lane.apply(preferences)
	return lane


## Every straight run pilots and the autopilot make between M1 contacts.
static func routes() -> Array[PackedVector3Array]:
	var ends: Array[Vector3] = []
	for gate: Vector3 in SectorMaps.endpoints(0).values():
		ends.append(gate)
	ends.append(ExpeditionSites.relay(0))
	ends.append(ExpeditionSites.hub(0))
	ends.append(ExpeditionSites.memory(0))
	for slot in ExpeditionSites.SLOTS:
		ends.append(ExpeditionSites.point(0, slot))
	var result: Array[PackedVector3Array] = []
	for end in ends:
		result.append(PackedVector3Array([Sector.STATION_POSITION, end]))
	# Arrivals and departures at the working gate and the local relay.
	for hub: Vector3 in [SectorMaps.gate_point(0, 1), ExpeditionSites.relay(0)]:
		for end in ends:
			if end != hub:
				result.append(PackedVector3Array([hub, end]))
	return result


static func route_distance(point: Vector3, lines: Array[PackedVector3Array]) -> float:
	var nearest := INF
	for line in lines:
		nearest = minf(nearest, point.distance_to(Geometry3D.get_closest_point_to_segment(point, line[0], line[1])))
	return nearest


static func body(rock: String) -> Mesh:
	if not _bodies.has(rock):
		var source := (load(ART + rock + ".glb") as PackedScene).instantiate()
		_bodies[rock] = (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		source.free()
	return _bodies[rock]


static func shared(surface: ShaderMaterial) -> ShaderMaterial:
	surface.set_shader_parameter("stone", load(ART + "basalt-albedo.webp"))
	surface.set_shader_parameter("stone_normal", load(ART + "basalt-normal.webp"))
	surface.set_shader_parameter("stone_mask", load(ART + "basalt-mask.webp"))
	surface.set_shader_parameter("patches", load(ART + "vapour.webp"))
	surface.set_shader_parameter("mineral", MINERAL)
	surface.set_shader_parameter("haze_color", HAZE)
	surface.set_shader_parameter("sun_direction", Basis.from_euler(SectorBackdrop.sun_rotation(0) * PI / 180.0).z)
	return surface


static func surface(rock: String, solid: bool) -> ShaderMaterial:
	var key := "%s-%s" % [rock, solid]
	if not _surfaces.has(key):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/basalt.gdshader") if solid else preload("res://shaders/basalt_passable.gdshader")
		finish.set_shader_parameter("relief", load(ART + rock + "-normal.webp"))
		finish.set_shader_parameter("wear", load(ART + rock + "-mask.webp"))
		fit_shell(finish, body(rock))
		_surfaces[key] = finish
	return _surfaces[key]


## Bounds the shader needs to clear a whole rock once the camera is inside it.
static func fit_shell(surface: ShaderMaterial, rock: Mesh) -> void:
	var bounds := rock.get_aabb()
	surface.set_shader_parameter("shell_center", bounds.get_center())
	surface.set_shader_parameter("shell_half", bounds.size * 0.5)



## Low-detail rock for instanced chips, or for the belt on the horizon.
static func rubble(horizon: bool) -> ShaderMaterial:
	var key := "horizon" if horizon else "rubble"
	if not _surfaces.has(key):
		var finish := shared(ShaderMaterial.new())
		finish.shader = preload("res://shaders/basalt_far.gdshader")
		if horizon:
			finish.set_shader_parameter("haze_range", Vector2(1200.0, 6200.0))
			finish.set_shader_parameter("grain_size", 420.0)
			finish.set_shader_parameter("vanish", 1100.0)
		_surfaces[key] = finish
	return _surfaces[key]


static func belt_mesh(variant: int) -> Mesh:
	return body(["fragment-a-far", "wedge-far", "fragment-c-far"][variant])


## The visual inside a physical asteroid. Its mesh fits the unit sphere the
## server collides with, so it can turn without opening a gap.
static func physical_rock(index: int, radius: float) -> MeshInstance3D:
	var rock := MeshInstance3D.new()
	var kind := PHYSICAL[index % PHYSICAL.size()]
	rock.name = "Basalt"
	rock.mesh = body(kind)
	rock.material_override = surface(kind, true)
	rock.scale = Vector3.ONE * radius
	return rock


func populate() -> void:
	var lines := routes()
	var rng := RandomNumberGenerator.new()
	rng.seed = 90417
	for piece: Array in SET_PIECE:
		var turn: Vector3 = piece[2] * PI / 180.0
		add_rock(piece[0], Transform3D(Basis.from_euler(turn).scaled_local(piece[3] if piece[3] is Vector3 else Vector3.ONE * float(piece[3])), piece[1]), rng)
	frigate()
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


## Denser towards the middle of a bank, thinning along its long axis.
static func within(centre: Vector3, extent: Vector3, rng: RandomNumberGenerator) -> Vector3:
	return centre + Vector3(rng.randfn(0.0, 0.46), rng.randfn(0.0, 0.42), rng.randfn(0.0, 0.46)).limit_length(1.25) * extent


func scatter(bank: Array, lines: Array[PackedVector3Array], rng: RandomNumberGenerator, loose: Dictionary[String, Array]) -> void:
	var placed: Array[Vector4] = []
	for i in int(bank[2]):
		# A few dominant masses, then their debris.
		var size := float(bank[4]) * (1.0 if i == 0 else lerpf(0.16, 0.72, pow(rng.randf(), 1.7)))
		var kind: String = ["cleft", "wedge", "fragment-a", "sail", "fragment-c", "cliff", "fragment-b"][i % 7]
		for attempt in 24:
			var at := within(bank[0], bank[1], rng)
			var clear := at.length() > Sector.CORE_RADIUS - 120.0 + size and route_distance(at, lines) > size * 1.4 + ROUTE_CLEARANCE
			for other in placed:
				clear = clear and at.distance_to(Vector3(other.x, other.y, other.z)) > (size + other.w) * 0.82
			if clear:
				placed.append(Vector4(at.x, at.y, at.z, size))
				var shape := Vector3(rng.randf_range(0.86, 1.28), rng.randf_range(0.72, 1.0), rng.randf_range(0.86, 1.15))
				var turn := Vector3(rng.randf_range(-0.7, 0.7), rng.randf() * TAU, rng.randf_range(-0.7, 0.7))
				add_rock(kind, Transform3D(Basis.from_euler(turn).scaled_local(shape * size), at), rng)
				break
	for i in int(bank[3]):
		# Rubble hangs around the large pieces, not evenly through the bank.
		var at := within(bank[0], bank[1] * 1.15, rng)
		if not placed.is_empty() and rng.randf() < 0.72:
			var host := placed[rng.randi() % placed.size()]
			at = Vector3(host.x, host.y, host.z) + Vector3(rng.randfn(), rng.randfn() * 0.6, rng.randfn()) * host.w * 1.25
		var size := lerpf(1.6, 13.0, pow(rng.randf(), 2.6))
		if route_distance(at, lines) > size + 30.0:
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
	# Nothing here is lit by the station or a gate; keep imported LODs lively.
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
		# Deep in the haze a bank reads by outline and light alone.
		var finish := rubble(false) if middle.distance_to(eye) - reaches[i] > HAZED else surface(rock.get_meta("rock"), not near)
		if rock.material_override != finish:
			rock.material_override = finish


## The physical asteroids turn too, inside the spheres that stand for them.
func adopt() -> void:
	if not flight or not flight.has_node("Asteroid0"):
		return
	adopted = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 7302
	var index := 0
	while flight.has_node("Asteroid%d/Basalt" % index):
		turning(flight.get_node("Asteroid%d/Basalt" % index), rng)
		index += 1


static func chip(loose: Dictionary[String, Array], at: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	var kind: String = ["fragment-a", "fragment-b", "fragment-c", "wedge", "sail"][mini(int(rng.randf() * rng.randf() * 7.0), 4)]
	var shape := Vector3(rng.randf_range(0.7, 1.5), rng.randf_range(0.5, 0.95), rng.randf_range(0.7, 1.2)) * size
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
		batch.use_custom_data = true
		batch.mesh = body(key.get_slice(" ", 0) + "-far")
		var poses: Array = loose[key]
		batch.instance_count = poses.size()
		for i in poses.size():
			batch.set_instance_transform(i, poses[i][0])
			batch.set_instance_custom_data(i, Color(poses[i][1], 0, 0))
		var layer := MultiMeshInstance3D.new()
		layer.name = "Rubble-" + key.replace(" ", "-")
		layer.multimesh = batch
		layer.material_override = rubble(false)
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(layer)
		fine.append(layer)


func frigate() -> void:
	var model := (load(ART + "frigate-wreck.glb") as PackedScene).instantiate() as Node3D
	model.name = "TornFrigate"
	model.position = WRECK_POSITION
	model.rotation_degrees = WRECK_ROTATION
	model.scale = Vector3.ONE * WRECK_SCALE
	add_child(model)
	var finishes: Dictionary[String, ShaderMaterial] = {}
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var label := part.mesh.surface_get_material(index).resource_name
			if not finishes.has(label):
				finishes[label] = plating(label)
			part.set_surface_override_material(index, finishes[label])
	passable.assign(finishes.values())
	for rock in ROCKS:
		passable.append(surface(rock, false))
	# Surviving deck power: two in the open mouth, one low on the flank.
	for spec: Array in [[Vector3(2, 3, 6), 80.0, 9.0], [Vector3(-38, -14, 10), 64.0, 6.5], [Vector3(82, 2, 34), 66.0, 6.0]]:
		var lamp := OmniLight3D.new()
		lamp.position = spec[0]
		lamp.light_color = LAMP
		lamp.omni_range = spec[1]
		lamp.light_energy = spec[2]
		lamp.omni_attenuation = 1.1
		lamp.light_specular = 0.6
		lamp.light_volumetric_fog_energy = 0.0
		model.add_child(lamp)
		lamps.append(lamp)


static func plating(label: String) -> ShaderMaterial:
	var finish := shared(ShaderMaterial.new())
	finish.shader = preload("res://shaders/lane_wreck.gdshader")
	finish.set_shader_parameter("plate", load("res://assets/sector/freighter-panel-albedo.png"))
	match label:
		"Hull":
			finish.set_shader_parameter("paint", Color("b9b4aa"))
		"Frame":
			finish.set_shader_parameter("paint", Color("6b635b"))
			finish.set_shader_parameter("metal", 0.55)
			finish.set_shader_parameter("plate_size", 8.0)
		"Room":
			finish.set_shader_parameter("paint", Color("6c625a"))
			finish.set_shader_parameter("metal", 0.15)
			finish.set_shader_parameter("plate_size", 11.0)
		"Lamp":
			finish.set_shader_parameter("paint", Color.BLACK)
			finish.set_shader_parameter("lamp", LAMP)
			finish.set_shader_parameter("lamp_energy", 3.2)
	return finish


func dust_sheets(rng: RandomNumberGenerator) -> void:
	var card := QuadMesh.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = card
	batch.instance_count = SHEETS.size()
	for i in SHEETS.size():
		var sheet: Array = SHEETS[i]
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sheet[1], sheet[2], 1.0)), sheet[0]))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), sheet[3]))
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://shaders/lane_dust.gdshader")
	finish.set_shader_parameter("vapour", load(ART + "vapour.webp"))
	sheets = MultiMeshInstance3D.new()
	sheets.name = "LaneDust"
	sheets.multimesh = batch
	sheets.material_override = finish
	sheets.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader turns each sheet to the camera; cull by its full reach.
	sheets.extra_cull_margin = 4000.0
	add_child(sheets)


## Presets scale the fine material. Every rock and the wreck stay on Low, so
## the route reads the same for each pilot.
func apply(preferences: GameSettings) -> void:
	settings = preferences
	var low := preferences.effects_quality < 2
	for layer in fine:
		layer.multimesh.visible_instance_count = layer.multimesh.instance_count / 2 if low else -1
	for lamp in lamps:
		lamp.visible = not low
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
	if settings and settings.reduce_motion:
		return
	if not adopted:
		adopt()
	for i in spinning.size():
		var axis := spins[i]
		spinning[i].basis = spinning[i].basis.rotated(axis.normalized(), axis.length() * delta)
