class_name BreakingYard
extends Node3D
## Ashfall's breaking yard, in flight metres. Only the client sees the wrecks.
## The M4 to relay crossing passes through the break in the carrier.

const ART := "res://assets/sector/yard/"
const KIT := ["shell", "ribs", "deck", "keel", "bridge"]
## Model, centre, rotation in degrees, uniform scale.
const WRECKS := [
	["forecastle", Vector3(43, 160, 346), Vector3(48, 78, -12), 1.0],
	["stern", Vector3(112, 146, 14), Vector3(25, 39, -7), 1.0],
	# Torn off the drive and thrown back towards the M2 gate.
	["bell", Vector3(498, -193, -42), Vector3(26, 13, 18), 1.52],
	["keel", Vector3(422, -249, 57), Vector3(-20, 33, -26), 0.81],
	["shell", Vector3(593, -218, 27), Vector3(52, 48, -22), 0.61],
	["ribs", Vector3(290, -220, 441), Vector3(-22, 4, -31), 1.55],
	["deck", Vector3(475, -191, 473), Vector3(25, 30, -16), 0.68],
	["shell", Vector3(250, -291, 556), Vector3(16, 25, -33), 0.85],
	# A second ship's keel under the run out to M4.
	["keel", Vector3(-380, -238, 222), Vector3(52, 94, -21), 1.93],
	["bridge", Vector3(-502, -114, 139), Vector3(-41, 58, 25), 1.34],
	["shell", Vector3(-311, -170, 143), Vector3(38, 76, -14), 1.16],
	["ribs", Vector3(-255, -80, -316), Vector3(14, 53, -33), 1.63],
	["ribs", Vector3(-353, 10, -358), Vector3(33, 66, -22), 1.3],
	["deck", Vector3(-170, -156, -450), Vector3(10, -33, 14), 2.22],
	["bell", Vector3(365, -121, -357), Vector3(30, 132, 27), 1.41],
	["deck", Vector3(-620, 80, -82), Vector3(23, 67, -33), 1.8],
	["ribs", Vector3(-570, 42, -118), Vector3(30, 25, 11), 1.45],
	["ribs", Vector3(-235, -127, 508), Vector3(-11, 136, 18), 1.85],
	["deck", Vector3(-290, -97, 626), Vector3(54, 25, -31), 1.91],
	["deck", Vector3(605, 192, -250), Vector3(48, 41, 13), 1.86],
	["shell", Vector3(588, 158, -102), Vector3(-43, 11, 45), 1.2],
]
## Across the surrounding hunting grounds each wreck sheds smaller fragments
## along the same axis. Leave windows to the sky between the drifts.
const DRIFTS := [
	Vector3(-1030, -180, 640), Vector3(-1380, -490, -670),
	Vector3(-1450, 420, -1260), Vector3(-380, -340, -1250),
	Vector3(730, -330, -1290), Vector3(1280, 200, -280),
	Vector3(1220, -590, 530), Vector3(280, 80, 1200),
	Vector3(-710, -480, 1680), Vector3(70, -980, -140),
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
	surface.set_shader_parameter("scatter", Vector3(0.39, 0.15, 0.082))
	surface.set_shader_parameter("fresh", Vector3(0.36, 0.22, 0.13))
	surface.set_shader_parameter("rim", Vector3(0.095, 0.038, 0.018))
	if settings:
		yard.apply(settings)
	return yard


static func body(kind: String) -> Mesh:
	return OuterPatrol.body(kind, ART)


static func warm_probe() -> Node3D:
	var probe := Node3D.new()
	var sample := MeshInstance3D.new()
	sample.mesh = body("deck")
	probe.add_child(sample)
	OuterPatrol.dab(sample, preload("res://shaders/yard_alloy.gdshader"))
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
		for j in 9:
			var kind: String = KIT[(i * 3 + j) % KIT.size()]
			var size := rng.randf_range(1.7, 2.9) if j == 0 else rng.randf_range(0.32, 1.2) / sqrt(j)
			var radius := 87.0 * size
			for attempt in 12:
				var p: Vector3 = DRIFTS[i] + axis * OuterPatrol.within(Vector3.ZERO, Vector3(470, 160, 235), rng)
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
	for i in 42:
		for wreck: Array in WRECKS:
			var centre: Vector3 = wreck[1]
			var spread := 104.0 * float(wreck[3])
			if wreck[0] == "forecastle" or wreck[0] == "stern":
				centre = Vector3(65, 128, 122)
				spread = 155.0
			elif i > 24:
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
