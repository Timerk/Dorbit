class_name Frontier
extends Node3D
## The severed orbital road and glass field in M4. Distances are flight metres.
## Only the compact cores, field reeds and existing structures have server collision.

const ART := "res://assets/sector/frontier/"
const ROCKS := ["lancet", "shell", "flake", "core", "nodule"]
const COMPACT := ["core", "nodule"]
const SPAN := Vector3(-221, 58, -365)
const TILT := Vector3(-35, -63, 41)
const HAZE := Color("27272a")
const BARK := Color("202b2bf2")
const PLATE := Color("3a524ff2")
const SAP := Color("34988580")
const NODE := Color("61ceb480")
const SET_PIECE := [
	# Under the wrapped end of the broken ring. The roots dive into the crust.
	["core", Vector3(-337, -172, -347), Vector3(8, 75, 4), 108.0],
	["lancet", Vector3(-366, -157, -489), Vector3(9, -94, 15), 126.0],
	["shell", Vector3(-300, -222, -452), Vector3(38, -58, -7), 104.0],
	["lancet", Vector3(-401, -222, -382), Vector3(17, -45, 28), 68.0],
	["flake", Vector3(-290, -227, -297), Vector3(0, -77, -10), 80.0],
	["reed", Vector3(-354, -177, -470), Vector3(-15, -100, 19), 0.87],
	# The opposite lip frames the gate when the pilot looks back.
	["shell", Vector3(-165, 41, 604), Vector3(5, 96, -25), 102.0],
	["lancet", Vector3(-163, 132, 627), Vector3(10, -83, 16), 92.0],
	["lancet", Vector3(-200, 43, 564), Vector3(-18, -57, 14), 63.0],
	["nodule", Vector3(-202, -1, 612), Vector3(40, 42, -28), 61.0],
	["reed", Vector3(-178, 78, 600), Vector3(-8, -90, 10), 0.83],
	# A split shell near the M3 run, flanked by two leaning blades.
	["shell", Vector3(301, -175, -706), Vector3(0, 35, -15), 133.0],
	["lancet", Vector3(355, -120, -711), Vector3(15, 58, 14), 125.0],
	["lancet", Vector3(244, -175, -689), Vector3(19, -6, -9), 94.0],
	["core", Vector3(283, -234, -638), Vector3(12, 0, 54), 74.0],
	["reed", Vector3(342, -177, -679), Vector3(5, 80, 16), 1.18],
	["shell", Vector3(567, 148, -53), Vector3(16, 67, 41), 108.0],
	["flake", Vector3(509, 215, -27), Vector3(-22, 107, -28), 92.0],
	["lancet", Vector3(585, 247, -15), Vector3(16, -24, 31), 128.0],
	["reed", Vector3(566, 222, -60), Vector3(-8, 4, 10), 0.77],
	# A broken fin below the return lane. Its other side frames the east view.
	["shell", Vector3(768, -475, -128), Vector3(3, -107, -18), 156.0],
	["lancet", Vector3(755, -425, -164), Vector3(-12, -54, -24), 134.0],
	["flake", Vector3(702, -528, -133), Vector3(34, 55, 24), 145.0],
	["reed", Vector3(795, -464, -147), Vector3(-6, -12, -16), 1.14],
	# Keep the curved lip high for the view down into the field. Its
	# splintered edge frames the opposite side of the southern opening.
	["shell", Vector3(-170, 322, 562), Vector3(-17, 44, -33), 126.0],
	["reed", Vector3(-179, 342, 541), Vector3(-8, 41, -21), 0.93],
	["lancet", Vector3(286, -112, 591), Vector3(-11, 119, 32), 139.0],
	["flake", Vector3(298, -172, 573), Vector3(-41, 101, -19), 93.0],
]
# Each group has one dominant break with a trail of smaller shells and ash.
# Centre, spread, radius of leading piece, number of large pieces.
const BANKS := [
	[Vector3(-382, -248, -415), Vector3(210, 115, 230), 56.0, 4],
	[Vector3(-245, 76, 630), Vector3(190, 140, 180), 49.0, 3],
	[Vector3(304, -203, -749), Vector3(190, 140, 170), 50.0, 3],
	[Vector3(775, -248, -61), Vector3(200, 125, 193), 48.0, 3],
	[Vector3(-1040, -245, 180), Vector3(240, 150, 260), 135.0, 8],
	[Vector3(-1260, -315, 995), Vector3(365, 170, 230), 168.0, 7],
	[Vector3(-1490, 45, -870), Vector3(250, 190, 370), 152.0, 7],
	[Vector3(-425, 120, -1250), Vector3(355, 212, 145), 156.0, 8],
	[Vector3(355, -262, -1340), Vector3(340, 140, 230), 153.0, 6],
	[Vector3(975, 43, -1160), Vector3(360, 140, 190), 145.0, 9],
	[Vector3(1580, -345, -96), Vector3(290, 170, 300), 165.0, 9],
	[Vector3(1150, -188, 860), Vector3(270, 120, 330), 179.0, 8],
	[Vector3(537, 9, 1480), Vector3(170, 220, 290), 131.0, 7],
	[Vector3(-620, -235, 1350), Vector3(315, 130, 205), 124.0, 6],
	[Vector3(122, -1015, 135), Vector3(450, 160, 340), 148.0, 8],
	[Vector3(15, 1430, 600), Vector3(460, 110, 340), 118.0, 5],
	[Vector3(2060, -330, -1605), Vector3(330, 230, 401), 215.0, 6],
	[Vector3(-1610, -450, -2150), Vector3(400, 290, 345), 203.0, 5],
]

static var meshes: Dictionary[String, Mesh] = {}
static var surfaces: Dictionary[String, ShaderMaterial] = {}
var flight: Sector
var rocks: Array[MeshInstance3D] = []
var fine: Array[MultiMeshInstance3D] = []
var sheets: MultiMeshInstance3D
var focus := Vector4.INF
var passage := RockSolid.Passage.new()


static func build(parent: Node3D, sector: Sector, preferences: GameSettings) -> void:
	var field := Frontier.new()
	field.name = "Frontier"
	field.flight = sector
	field.scale = Vector3.ONE / parent.scale.x
	parent.add_child(field)
	field.populate()
	for i in 3:
		var belt := parent.get_node("AsteroidBelt%d" % i) as MultiMeshInstance3D
		belt.multimesh.mesh = body(ROCKS[i] + "-far")
		belt.material_override = material("belt")
		belt.multimesh.visible_instance_count = 73
	var grit := parent.get_node("MineralGrit") as MultiMeshInstance3D
	grit.multimesh.mesh = body("chip")
	var finish := grit.material_override as ShaderMaterial
	finish.set_shader_parameter("stone", load(HuntingLane.ART + "basalt-albedo.webp"))
	finish.set_shader_parameter("scatter", Vector3(0.23, 0.23, 0.24))
	finish.set_shader_parameter("fresh", Vector3(0.42, 0.43, 0.45))
	finish.set_shader_parameter("rim", Vector3(0.12, 0.115, 0.11))
	var clouds := parent.get_node("NebulaClouds") as MultiMeshInstance3D
	(clouds.material_override as ShaderMaterial).set_shader_parameter("density", 0.065)
	if preferences:
		field.apply(preferences)


## Compile the solid, passable and instanced variants during the menu pass.
static func warm_probe() -> Node3D:
	var probe := Node3D.new()
	for shader: Shader in [preload("res://shaders/frontier_glass.gdshader"),
			preload("res://shaders/frontier_passable.gdshader"), preload("res://shaders/frontier_span.gdshader"),
			preload("res://shaders/frontier_shards.gdshader")]:
		var sample := MeshInstance3D.new()
		sample.mesh = body("spindle") if shader == preload("res://shaders/frontier_span.gdshader") else body("core")
		probe.add_child(sample)
		OuterPatrol.dab(sample, shader)
	for shader: Shader in [preload("res://shaders/frontier_shards.gdshader"), preload("res://shaders/frontier_span.gdshader")]:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = body("spindle") if shader == preload("res://shaders/frontier_span.gdshader") else body("chip")
		batch.instance_count = 1
		batch.set_instance_transform(0, Transform3D.IDENTITY)
		var sample := MultiMeshInstance3D.new()
		sample.multimesh = batch
		probe.add_child(sample)
		OuterPatrol.dab(sample, shader)
	return probe


static func body(kind: String) -> Mesh:
	if not meshes.has(kind):
		var source := (load(ART + kind + ".glb") as PackedScene).instantiate()
		meshes[kind] = (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		source.free()
	return meshes[kind]


static func material(kind: String, passable := false) -> ShaderMaterial:
	var key := kind + ("-open" if passable else "")
	if surfaces.has(key):
		return surfaces[key]
	var finish := ShaderMaterial.new()
	if kind in ["structure", "spindle", "orbit"]:
		finish.shader = preload("res://shaders/frontier_span.gdshader")
		finish.set_shader_parameter("solid", kind == "spindle")
		if kind == "orbit":
			finish.set_shader_parameter("haze_range", Vector2(3500, 32000))
			finish.set_shader_parameter("layering", 8.0)
		SurfaceKit.apply(finish)
	elif kind in ["far", "belt"]:
		finish.shader = preload("res://shaders/frontier_shards.gdshader")
		finish.set_shader_parameter("mineral", Color("393a3b"))
		if kind == "belt":
			finish.set_shader_parameter("haze_range", Vector2(2200, 12000))
			finish.set_shader_parameter("vanish", 1200.0)
			finish.set_shader_parameter("grain_size", 250.0)
	else:
		finish.shader = preload("res://shaders/frontier_passable.gdshader") if passable else preload("res://shaders/frontier_glass.gdshader")
		finish.set_shader_parameter("wear", load(ART + kind + "-wear.webp"))
		finish.set_shader_parameter("relief", load(ART + kind + "-relief.webp"))
		finish.set_shader_parameter("stone_normal", load(HuntingLane.ART + "basalt-normal.webp"))
		finish.set_shader_parameter("stone_mask", load(HuntingLane.ART + "basalt-mask.webp"))
		if passable:
			RockSolid.fit(finish, body(kind))
	finish.set_shader_parameter("stone", load(HuntingLane.ART + "basalt-albedo.webp"))
	finish.set_shader_parameter("sun_direction", Basis.from_euler(SectorBackdrop.sun_rotation(3) * PI / 180.0).z)
	finish.set_shader_parameter("haze_color", HAZE)
	surfaces[key] = finish
	return finish


## Replace the distant deck and saddle with the same hull and roots seen up close.
static func orbit(parent: Node3D, radius: float) -> void:
	var ring := Node3D.new()
	ring.name = "CapturedHumanRing"
	ring.rotation = Vector3(-0.18, 0.12, -0.30)
	parent.add_child(ring)
	var deck := SectorVisuals.mesh(ring, body("orbit"), Vector3.ZERO, material("orbit"))
	deck.scale = Vector3.ONE * radius / 1755.0
	deck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var saddle := Node3D.new()
	var mount := 19.0 * TAU / 40.0
	saddle.name = "OccupationClamp"
	saddle.position = Vector3(cos(mount), sin(mount), 0) * radius
	saddle.rotation.z = mount - PI / 2
	ring.add_child(saddle)
	var grip := SectorVisuals.mesh(saddle, body("grip"), Vector3.ZERO, material("orbit"))
	grip.scale = Vector3.ONE * 2.1
	grip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func dress_collectors(parent: Node3D) -> void:
	OuterPatrol.dress_collectors(parent)
	var finish: ShaderMaterial
	for child in parent.get_children():
		if not child.has_meta("collector_radius"):
			continue
		var claws := child.get_node("Claws") as MeshInstance3D
		if not finish:
			finish = claws.material_override.duplicate()
			finish.set_shader_parameter("sun_direction", Basis.from_euler(SectorBackdrop.sun_rotation(3) * PI / 180.0).z)
			finish.set_shader_parameter("haze_color", HAZE)
			finish.set_shader_parameter("channel", Color("379084"))
			finish.set_shader_parameter("pulse", 0.0)
		claws.material_override = finish


## One solid, double-ended growth fits each physical reed and resonator.
## Fit the imported bounds instead of stretching the collision geometry.
static func spindles(parent: Node3D, bounds: Array[AABB]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = body("spindle")
	batch.instance_count = bounds.size()
	var source := batch.mesh.get_aabb()
	for i in bounds.size():
		var box := bounds[i]
		var axes := Basis.from_scale(box.size / source.size)
		if i % 2:
			axes = axes.rotated(Vector3.UP, PI)
		batch.set_instance_transform(i, Transform3D(axes, box.get_center() - axes * source.get_center()))
	var stalks := MultiMeshInstance3D.new()
	stalks.name = "Spindles"
	stalks.multimesh = batch
	stalks.material_override = material("spindle")
	parent.add_child(stalks)


static func physical_rock(index: int) -> MeshInstance3D:
	var rock := MeshInstance3D.new()
	var kind: String = COMPACT[index % COMPACT.size()]
	rock.mesh = body(kind)
	rock.material_override = material(kind)
	return rock


func add_piece(kind: String, at: Vector3, degrees: Vector3, size: float) -> void:
	var part := MeshInstance3D.new()
	part.name = kind.capitalize()
	part.mesh = body(kind)
	part.position = at
	part.rotation_degrees = degrees
	part.scale = Vector3.ONE * size
	if kind in ROCKS:
		rocks.append(part)
		part.set_meta("rock", kind)
		part.material_override = material(kind)
	else:
		part.material_override = material("structure")
	# Keep the shadows cast by the near break and its roots. The distant
	# shelves rely on their baked occlusion, including in the sun shadow pass.
	if kind in ROCKS or kind == "reed":
		part.lod_bias = 0.62
	if at.length() > 545.0 or (kind in ROCKS and size < 56.0):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part, true)


func populate() -> void:
	add_piece("span", SPAN, TILT, 1.16)
	add_piece("grip", SPAN, TILT, 1.16)
	for piece: Array in SET_PIECE:
		add_piece(piece[0], piece[1], piece[2], piece[3])
	var rng := RandomNumberGenerator.new()
	rng.seed = 70244
	var lines := OuterPatrol.routes(3)
	var loose: Dictionary[String, Array] = {}
	for bank: Array in BANKS:
		var center: Vector3 = bank[0]
		var extent: Vector3 = bank[1]
		for i in int(bank[3]):
			var size := float(bank[2]) * (1.0 if i == 0 else rng.randf_range(0.09, 0.49))
			var at := OuterPatrol.within(center, extent, rng)
			if OuterPatrol.route_distance(at, lines) < 46.0 + size * 1.7:
				continue
			var turn := Vector3(rng.randf_range(-24, 24), rng.randf_range(0, 360), rng.randf_range(6, 34))
			add_piece(ROCKS[i % ROCKS.size()], at, turn, size)
			if i == 0 and size > 110.0 and OuterPatrol.route_distance(at, lines) > size * 2.4 + 50.0:
				add_piece("reed", at, turn, size / 100.0)
		for i in 43:
			var at := OuterPatrol.within(center, extent * 1.08, rng)
			var size := float(bank[2]) * pow(rng.randf(), 2.2) * 0.16 + 0.3
			if OuterPatrol.route_distance(at, lines) < 44.0 + size * 1.7:
				continue
			var kind: String = ROCKS[i % ROCKS.size()]
			var key := "%s %d" % [kind, roundi(atan2(center.x, center.z) * 2.0 / PI)]
			if not loose.has(key):
				loose[key] = []
			var angles := Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU
			loose[key].append(Transform3D(Basis.from_euler(angles).scaled(Vector3.ONE * size), at))
	for key: String in loose:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = body(key.get_slice(" ", 0) + "-far")
		batch.instance_count = loose[key].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i, loose[key][i])
		var layer := MultiMeshInstance3D.new()
		layer.multimesh = batch
		layer.material_override = material("far")
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(layer)
		fine.append(layer)
	dust(rng)
	for kind: String in ROCKS:
		material(kind, true)


func dust(rng: RandomNumberGenerator) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = BANKS.size()
	for i in BANKS.size():
		var bank: Array = BANKS[i]
		var size := float(bank[2])
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(11, 5, 0) * size + Vector3.BACK), bank[0]))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), 0.92))
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://shaders/lane_dust.gdshader")
	finish.set_shader_parameter("vapour", load(HuntingLane.ART + "vapour.webp"))
	finish.set_shader_parameter("tint", Color("676767"))
	sheets = MultiMeshInstance3D.new()
	sheets.name = "Ash"
	sheets.multimesh = batch
	sheets.material_override = finish
	sheets.extra_cull_margin = 1600.0
	sheets.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sheets)


func apply(preferences: GameSettings) -> void:
	var low := preferences.effects_quality < 2
	for layer in fine:
		layer.multimesh.visible_instance_count = layer.multimesh.instance_count / 2 if low else -1
	(sheets.material_override as ShaderMaterial).set_shader_parameter("soften", not low)
	for finish: ShaderMaterial in surfaces.values():
		finish.set_shader_parameter("close_grain", not low)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return
	var aim := Vector4.ZERO
	if flight and is_instance_valid(flight.target):
		var point := flight.target.global_position
		aim = Vector4(point.x, point.y, point.z, 1.0)
	if aim != focus:
		focus = aim
		for finish: ShaderMaterial in surfaces.values():
			finish.set_shader_parameter("sightline", aim)
	open_up(camera.global_position)
	var finishes: Array[ShaderMaterial] = []
	finishes.assign(surfaces.values())
	passage.follow(rocks, camera.global_transform, delta, finishes)


func open_up(eye: Vector3) -> void:
	var target := Vector3(focus.x, focus.y, focus.z)
	for rock in rocks:
		var at := rock.global_position
		var reach := rock.scale.x * 1.7
		var distance := eye.distance_to(at)
		var near := distance < reach + 52.0 or passage.open.has(rock)
		if not near and focus.w > 0.0:
			near = at.distance_to(Geometry3D.get_closest_point_to_segment(at, eye, target)) < reach + 20.0
		var finish := material("far") if distance > reach + 2150.0 and not near else material(rock.get_meta("rock"), near)
		if rock.material_override != finish:
			rock.material_override = finish
