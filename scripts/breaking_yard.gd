class_name BreakingYard
extends Node3D
## Ashfall's breaking yard, in flight metres. Only the client sees the wrecks.
## The M4 to relay crossing passes through the break in the carrier.

const ART := "res://assets/sector/yard/"
const KIT := ["shell", "deck", "keel", "bridge"]
## Model, centre, rotation in degrees, uniform scale.
const WRECKS := [
	["forecastle", Vector3(-18, 140, 227), Vector3(22, 78, -4), 0.9],
	["stern", Vector3(79, 148, -62), Vector3(22, 38, 5), 1.0],
	# Torn off the drive and thrown back towards the M2 gate.
	["ribs", Vector3(561, -81, 54), Vector3(-159, 2, 5), 1.14],
	["bell", Vector3(498, -193, -42), Vector3(26, 13, 18), 1.16],
	["keel", Vector3(448, -241, 13), Vector3(-20, 33, -26), 0.64],
	["bridge", Vector3(290, -220, 441), Vector3(25, 18, -36), 1.24],
	# A second ship's keel under the run out to M4.
	["keel", Vector3(-380, -238, 222), Vector3(52, 94, -21), 1.93],
	["scallop", Vector3(-255, -80, -316), Vector3(14, 53, -33), 1.63],
	["keel", Vector3(-353, 10, -358), Vector3(33, 30, -22), 0.79],
	["deck", Vector3(-170, -156, -450), Vector3(10, -33, 14), 2.22],
	# Banks across the east and south horizons, seen on the return to M2.
	["keel", Vector3(1030, 28, -191), Vector3(30, 71, -27), 2.65],
	["shell", Vector3(1027, -21, -316), Vector3(-35, 18, 30), 1.45],
	["deck", Vector3(-72, 46, 893), Vector3(-36, -24, -17), 3.2],
	["shell", Vector3(-235, 43, 930), Vector3(30, 4, 36), 1.8],
	["deck", Vector3(-620, 80, -82), Vector3(23, 67, -33), 1.8],
	["gantry", Vector3(-570, 24, -124), Vector3(30, 25, 11), 1.4],
	["shell", Vector3(-235, -127, 508), Vector3(-34, 136, 28), 1.78],
	["deck", Vector3(-290, -97, 626), Vector3(33, 25, -31), 1.91],
]
## Across the surrounding hunting grounds each wreck sheds smaller fragments
## along the same axis. Leave windows to the sky between the drifts.
const DRIFTS := [
	Vector3(-1030, -180, 640), Vector3(-1380, -490, -670),
	Vector3(730, -330, -1290), Vector3(1280, 200, -280),
	Vector3(500, 930, -350), Vector3(-2000, 50, 80),
	Vector3(-2450, -330, -1750), Vector3(2010, -90, 1070),
]
const DUST := [
	[Vector3(32, 132, 190), 890.0, 320.0, 1.05],
	[Vector3(530, -195, 40), 580.0, 240.0, 0.74],
	[Vector3(-670, -200, -260), 1080.0, 390.0, 0.82],
	[Vector3(1150, -280, -410), 1730.0, 520.0, 0.87],
	[Vector3(-610, -180, -1430), 2010.0, 820.0, 0.92],
	[Vector3(120, -270, 1390), 2100.0, 740.0, 0.86],
	[Vector3(-1810, -190, -510), 1620.0, 720.0, 0.68],
]

static var _slag: Dictionary[bool, ShaderMaterial] = {}

var flight: Sector
var alloy := ShaderMaterial.new()
var sheets: MultiMeshInstance3D
var filings: MultiMeshInstance3D
var focus := Vector4.ZERO


static func build(parent: Node3D, sector: Sector, settings: GameSettings) -> BreakingYard:
	var yard := BreakingYard.new()
	yard.name = "BreakingYard"
	yard.scale = Vector3.ONE / parent.scale.x
	yard.flight = sector
	parent.add_child(yard)
	yard.populate()
	var grit := parent.get_node("MineralGrit") as MultiMeshInstance3D
	var surface := grit.material_override as ShaderMaterial
	surface.set_shader_parameter("stone", slag(false).get_shader_parameter("stone"))
	for i in 3:
		var belt := parent.get_node("AsteroidBelt%d" % i) as MultiMeshInstance3D
		belt.multimesh.mesh = body("slag-%d-far" % i)
		belt.material_override = slag(true)
	surface.set_shader_parameter("scatter", Vector3(0.16, 0.17, 0.22))
	surface.set_shader_parameter("fresh", Vector3(0.13, 0.15, 0.18))
	surface.set_shader_parameter("rim", Vector3(0.047, 0.055, 0.069))
	if settings:
		yard.apply(settings)
	return yard


static func body(kind: String) -> Mesh:
	return OuterPatrol.body(kind, ART)


static func slag(distant: bool) -> ShaderMaterial:
	if not _slag.has(distant):
		var finish := ShaderMaterial.new()
		finish.shader = preload("res://shaders/yard_slag.gdshader")
		finish.set_shader_parameter("stone", load(HuntingLane.ART + "basalt-albedo.webp"))
		finish.set_shader_parameter("relief", load(HuntingLane.ART + "basalt-normal.webp"))
		finish.set_shader_parameter("weather", load(SurfaceKit.FOLDER + "weather.png"))
		finish.set_shader_parameter("distant", distant)
		_slag[distant] = finish
	return _slag[distant]


static func physical_rock(index: int) -> MeshInstance3D:
	var rock := MeshInstance3D.new()
	rock.mesh = body("slag-%d" % (index % 3))
	rock.material_override = slag(false)
	return rock


## The drive housings are physical. They must never crumble on approach.
static func engine_banks(field: Node3D) -> MultiMesh:
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://shaders/yard_alloy.gdshader")
	finish.set_shader_parameter("physical", true)
	SurfaceKit.apply(finish)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = body("bank")
	batch.instance_count = 8
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = finish
	field.add_child(node)
	return batch


static func warm_probe() -> Node3D:
	var probe := Node3D.new()
	var sample := MeshInstance3D.new()
	sample.mesh = body("deck")
	probe.add_child(sample)
	OuterPatrol.dab(sample, preload("res://shaders/yard_alloy.gdshader"))
	var rock := physical_rock(0)
	probe.add_child(rock)
	OuterPatrol.dab(rock, preload("res://shaders/yard_slag.gdshader"))
	for kind: String in ["slag-0-far", "shard"]:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = kind == "slag-0-far"
		batch.mesh = body(kind)
		batch.instance_count = 1
		batch.set_instance_transform(0, Transform3D.IDENTITY)
		var sample_batch := MultiMeshInstance3D.new()
		sample_batch.multimesh = batch
		probe.add_child(sample_batch)
		var shader := preload("res://shaders/yard_slag.gdshader") if batch.use_colors else preload("res://shaders/yard_alloy.gdshader")
		OuterPatrol.dab(sample_batch, shader)
	return probe


func piece(kind: String, at: Vector3, turn: Vector3, size: float) -> void:
	var part := MeshInstance3D.new()
	part.name = kind.capitalize()
	part.mesh = body(kind)
	part.position = at
	part.rotation_degrees = turn
	part.scale = Vector3.ONE * size
	part.material_override = alloy
	if at.length() > 900.0 or size < 0.65:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part, true)


func populate() -> void:
	alloy.shader = preload("res://shaders/yard_alloy.gdshader")
	SurfaceKit.apply(alloy)
	for wreck: Array in WRECKS:
		piece(wreck[0], wreck[1], wreck[2], wreck[3])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7894
	var routes := OuterPatrol.routes(2)
	for i in DRIFTS.size():
		var roll := Vector3(rng.randf_range(-32, 32), rng.randf_range(0, 360), rng.randf_range(-30, 30))
		var axis := Basis.from_euler(roll * PI / 180.0)
		var occupied: Array[Vector4] = []
		for j in 5:
			var kind: String = KIT[(i * 3 + j) % KIT.size()]
			var size := rng.randf_range(2.1, 3.5) if j == 0 else rng.randf_range(0.27, 0.85) / sqrt(j)
			var radius := 98.0 * size
			for attempt in 12:
				var p: Vector3 = DRIFTS[i] + axis * OuterPatrol.within(Vector3.ZERO, Vector3(345, 137, 211), rng)
				if OuterPatrol.route_distance(p, routes) < radius + 50.0 or p.length() < radius + 790.0:
					continue
				var clear := true
				for other in occupied:
					if p.distance_to(Vector3(other.x, other.y, other.z)) < radius + other.w:
						clear = false
						break
				if clear:
					occupied.append(Vector4(p.x, p.y, p.z, radius))
					piece(kind, p, roll + Vector3(rng.randfn(), rng.randfn(), rng.randfn()) * j * 6.0, size)
					break
	scatter_shards(rng, routes)
	sheets = OuterPatrol.dust_layer(DUST, rng, Color("984628"))
	sheets.name = "Ash"
	add_child(sheets)


## Clusters of torn fasteners and plate at the keel break and the kit edges.
## Pack them into one shadowless draw, interleaved by host for the Low preset.
func scatter_shards(rng: RandomNumberGenerator, routes: Array[PackedVector3Array]) -> void:
	var poses: Array[Transform3D] = []
	for i in 32:
		for wreck: Array in WRECKS:
			var centre: Vector3 = wreck[1]
			var spread := 74.0 * float(wreck[3])
			if wreck[0] == "forecastle" or wreck[0] == "stern":
				centre = Vector3(21, 132, 95)
				spread = 115.0
			elif i > 14:
				continue
			var at := OuterPatrol.within(centre, Vector3(1.0, 0.75, 1.0) * spread, rng)
			var radius := lerpf(0.65, 9.5, pow(rng.randf(), 2.2))
			if OuterPatrol.route_distance(at, routes) > radius + 46.0:
				var turn := Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU
				poses.append(Transform3D(Basis.from_euler(turn).scaled(Vector3.ONE * radius), at))
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = body("shard")
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
	filings = MultiMeshInstance3D.new()
	filings.name = "Splinters"
	filings.multimesh = batch
	filings.material_override = alloy
	filings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(filings)


func apply(settings: GameSettings) -> void:
	var batch := filings.multimesh
	batch.visible_instance_count = batch.instance_count / 2 if settings.effects_quality < 2 else -1
	(sheets.material_override as ShaderMaterial).set_shader_parameter("soften", settings.effects_quality >= 2)


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var aim := Vector4.ZERO
	if flight and is_instance_valid(flight.target):
		var p := flight.target.global_position
		aim = Vector4(p.x, p.y, p.z, 1.0)
	if aim != focus:
		focus = aim
		alloy.set_shader_parameter("sightline", aim)
