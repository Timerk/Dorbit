class_name ArenaScenery
extends RefCounted
## The landmark beyond each galaxy gate. Client-only, outside the flight volume.

enum { PLATE, COPPER, RECESS, FURNACE }

const VASHAR := 4
const KORRATH := 5
const SYLITH := 6

# From the broken world's centre through the breach. The mesh is built around
# this direction; see tools/build_broken_world.py.
const BREACH := Vector3(-0.62, 0.30, 0.725)

# Glow each arena's gas throws onto nearby debris.
const SCATTER := {4: Vector3(0.44, 0.20, 0.74), 5: Vector3(0.92, 0.30, 0.09), 6: Vector3(0.20, 0.62, 0.60)}

# Angular size of the hole's Schwarzschild radius, and the disc's attitude.
const HOLE_SCALE := 0.046
const DISC_TILT := 0.17
const DISC_ROLL := 0.36

static var _shards: Dictionary[int, ArrayMesh] = {}


## Vashar Rift opens onto a black hole. Its disc replaces the sector's star.
static func configure_sky(surface: ShaderMaterial, map: int) -> void:
	var open := map == VASHAR
	surface.set_shader_parameter("hole_scale", HOLE_SCALE if open else 0.0)
	surface.set_shader_parameter("sun_disc", 0.0 if map in [VASHAR, SYLITH] else 1.0)
	if not open:
		return
	var axis := (SectorBackdrop.THEMES[map]["planet"] as Vector3).normalized()
	var side := axis.cross(Vector3.UP).normalized()
	var up := side.cross(axis)
	# Tip the disc towards the pilot, then roll it across the view.
	surface.set_shader_parameter("hole_axis", axis)
	surface.set_shader_parameter("disc_normal", up.rotated(side, DISC_TILT).rotated(axis, DISC_ROLL))
	surface.set_shader_parameter("orbit_map", Singularity.orbit_map())


static func vashar_rift(parent: Node3D, settings: GameSettings) -> void:
	var drift := Drift.new()
	drift.name = "RiftDrift"
	drift.settings = settings
	parent.add_child(drift)
	siphon(drift, Vector3(1450, 330, -2500), 560.0, 21)
	siphon(drift, Vector3(-1900, -330, 1750), 400.0, 5)
	siphon(drift, Vector3(1950, 380, 1500), 300.0, 14)


## Moves the arena's sky and landmarks while they are in view.
class Drift extends Node3D:
	var settings: GameSettings
	var clock := 0.0

	func _process(delta: float) -> void:
		if not is_visible_in_tree() or settings and settings.reduce_motion:
			return
		clock += delta
		RenderingServer.global_shader_parameter_set("sky_clock", clock)
		for part: Node3D in get_children():
			part.rotate_object_local(Vector3.BACK, delta * float(part.get_meta("spin", 0.0)))


## A Vashar siphon: obsidian shards held in a broken iris that faces the hole.
static func siphon(parent: Node3D, location: Vector3, radius: float, seed_value: int) -> void:
	var axis := (SectorBackdrop.THEMES[VASHAR]["planet"] as Vector3).normalized()
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://shaders/vashar_crystal.gdshader")
	var iris := SectorVisuals.mesh(parent, shard_iris(seed_value), location, surface)
	iris.name = "VasharSiphon%d" % seed_value
	iris.basis = Basis.looking_at(axis, Vector3.UP).scaled_local(Vector3.ONE * radius)
	iris.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	iris.set_meta("spin", 0.006)
	var glow := QuadMesh.new()
	glow.size = Vector2.ONE * 1.5
	var core := ShaderMaterial.new()
	core.shader = preload("res://shaders/siphon_core.gdshader")
	var heart := SectorVisuals.mesh(iris, glow, Vector3.ZERO, core)
	heart.name = "Core"
	heart.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func shard_iris(seed_value: int) -> ArrayMesh:
	if _shards.has(seed_value):
		return _shards[seed_value]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_smooth_group(-1)
	var gap := rng.randf() * TAU
	const BLADES := 13
	for blade in BLADES:
		if blade in [0, 1, 5]:
			continue # The broken side of the iris.
		var angle := gap + blade * TAU / BLADES + rng.randf_range(-0.07, 0.07)
		var out := Vector3(cos(angle), sin(angle), 0)
		var around := Vector3(-sin(angle), cos(angle), 0)
		var length := rng.randf_range(0.62, 1.15)
		# Blades lean forward around the core like the claws of a setting.
		var lean := (out * 0.86 + Vector3.BACK * rng.randf_range(0.25, 0.55)).normalized()
		var basis := Basis(around, lean, around.cross(lean))
		var root := out * rng.randf_range(0.40, 0.48)
		shard(mesh, rng, Transform3D(basis, root), length, rng.randf_range(0.085, 0.13))
		for splinter in 3:
			var reach := rng.randf_range(0.2, 0.85) * length
			var tilt := basis.rotated(out, rng.randf_range(-0.35, 0.35)).rotated(around, rng.randf_range(-0.3, 0.3))
			var point := root + lean * reach + around * rng.randf_range(-0.16, 0.16) + Vector3.BACK * rng.randf_range(-0.1, 0.1)
			shard(mesh, rng, Transform3D(tilt, point), length * rng.randf_range(0.16, 0.4), rng.randf_range(0.02, 0.05))
	for fragment in 46:
		var angle := rng.randf() * TAU
		var reach := rng.randf_range(0.5, 1.75)
		var point := Vector3(cos(angle) * reach, sin(angle) * reach, rng.randf_range(-0.45, 0.45))
		var tilt := Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
		shard(mesh, rng, Transform3D(tilt, point), rng.randf_range(0.03, 0.13), rng.randf_range(0.007, 0.028))
	mesh.generate_normals()
	_shards[seed_value] = mesh.commit()
	return _shards[seed_value]


## One faceted crystal along +Y from its root. UV.x runs across a facet and
## UV.y along the crystal; the vertex colour varies the cut of each facet.
static func shard(mesh: SurfaceTool, rng: RandomNumberGenerator, pose: Transform3D, length: float, width: float) -> void:
	const SIDES := 6
	var rings: Array[PackedVector3Array] = []
	var heights := [-0.10, rng.randf_range(0.06, 0.16), rng.randf_range(0.52, 0.72), 1.0]
	var widths := [0.0, 1.0, rng.randf_range(0.60, 0.82), 0.0]
	var skew := Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)) * width
	var phase := rng.randf() * TAU
	var cuts := PackedFloat32Array()
	for side in SIDES:
		cuts.append(rng.randf_range(0.72, 1.18))
	for ring in 4:
		var points := PackedVector3Array()
		for side in SIDES:
			var turn := phase + side * TAU / SIDES
			var slope := 1.0 + 0.16 * sin(turn * 2.0 + phase) if ring == 2 else 1.0
			points.append(Vector3(cos(turn) * width * widths[ring] * cuts[side], heights[ring] * length * slope,
				sin(turn) * width * widths[ring] * cuts[side] * 0.62) + skew * float(heights[ring]))
		rings.append(points)
	for ring in 3:
		for side in SIDES:
			var next := (side + 1) % SIDES
			mesh.set_color(Color(rng.randf(), rng.randf(), 0))
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0)]:
				mesh.set_uv(Vector2(corner.x, heights[ring + corner.y]))
				mesh.add_vertex(pose * rings[ring + corner.y][next if corner.x else side])


## Korrath Bastion: the siege engineers' proof of work. The mesh is an unbroken
## crust (tools/build_broken_world.py) and its shader throws the plates clear.
static func korrath_bastion(parent: Node3D, settings: GameSettings, sun: Vector3) -> void:
	var theme: Dictionary = SectorBackdrop.THEMES[KORRATH]
	var center: Vector3 = theme["planet"]
	var radius: float = theme["radius"]
	var starlight := (theme["light"] as Color).lerp(Color.WHITE, 0.45)
	var drift := Drift.new()
	drift.name = "BastionDrift"
	drift.settings = settings
	parent.add_child(drift)
	var world := Node3D.new()
	world.name = "BrokenWorld"
	world.position = center
	world.scale = Vector3.ONE * radius
	drift.add_child(world)

	var crust := (load("res://assets/sector/broken-world.glb") as PackedScene).instantiate() as Node3D
	var plates := crust.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var rock := ShaderMaterial.new()
	rock.shader = preload("res://shaders/broken_world.gdshader")
	rock.set_shader_parameter("surface_map", load("res://assets/sector/mineral-surface.png"))
	rock.set_shader_parameter("stone", load("res://assets/sector/rock-albedo.png"))
	rock.set_shader_parameter("breach", BREACH.normalized())
	rock.set_shader_parameter("sun_direction", sun)
	rock.set_shader_parameter("sunlight", starlight)
	plates.material_override = rock
	plates.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plates.extra_cull_margin = radius
	world.add_child(crust)

	var ball := SphereMesh.new()
	ball.radius = 0.70
	ball.height = 1.40
	ball.radial_segments = 96
	ball.rings = 48
	var melt := ShaderMaterial.new()
	melt.shader = preload("res://shaders/molten_core.gdshader")
	var core := SectorVisuals.mesh(world, ball, Vector3.ZERO, melt)
	core.name = "MoltenCore"
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Heat escaping through the breach. The crust in front of each card hides it.
	for haze: Vector3 in [Vector3(0.0, 4.0, 0.55), Vector3(0.72, 2.3, 0.30)]:
		var card := QuadMesh.new()
		var glow := ShaderMaterial.new()
		glow.shader = preload("res://shaders/ember_glow.gdshader")
		glow.set_shader_parameter("energy", haze.z)
		var bloom := SectorVisuals.mesh(world, card, BREACH.normalized() * haze.x, glow)
		bloom.name = "BreachGlow"
		bloom.scale = Vector3.ONE * haze.y
		bloom.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ejecta(drift, center, radius, sun, starlight)
	var target := center + BREACH.normalized() * radius * 0.5
	siege_lance(parent, Vector3(-1500, 120, -2500), target, 1.0, 0.35)
	siege_lance(parent, Vector3(1650, -460, -1750), target, 0.62, -0.5)
	siege_lance(parent, Vector3(-1750, 330, 1500), target, 0.75, 0.8)
	siege_lance(parent, Vector3(1250, -240, 2250), target, 0.9, -0.25)


## Rubble blown out of the breach, bending round into an orbit behind it.
static func ejecta(parent: Node3D, center: Vector3, radius: float, sun: Vector3, starlight: Color) -> void:
	var axis := BREACH.normalized()
	var side := axis.cross(Vector3.UP).normalized()
	var up := side.cross(axis)
	var rng := RandomNumberGenerator.new()
	rng.seed = 60451
	for variant in 3:
		var rocks := MultiMesh.new()
		rocks.transform_format = MultiMesh.TRANSFORM_3D
		rocks.use_custom_data = true
		rocks.mesh = SectorBackdrop.belt_meshes[variant]
		rocks.instance_count = 330
		for index in rocks.instance_count:
			var along := pow(rng.randf(), 0.75)
			var turn := rng.randf() * TAU
			var distance := lerpf(0.86, 2.05, along)
			var spread := lerpf(0.20, 0.62, along) * sqrt(rng.randf())
			var direction := (axis + (side * cos(turn) + up * sin(turn)) * spread).normalized()
			# Older rubble trails off around the planet.
			direction = direction.rotated(up, along * along * 0.85 * rng.randf())
			var size := radius * lerpf(0.0035, 0.034, pow(rng.randf(), 5.0)) * lerpf(1.0, 0.65, along)
			var shape := Vector3(1.0, rng.randf_range(0.5, 1.0), rng.randf_range(0.6, 1.2)) * size
			var tilt := Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
			rocks.set_instance_transform(index, Transform3D(tilt.scaled_local(shape), center + direction * distance * radius))
			rocks.set_instance_custom_data(index, Color(clampf(1.15 - along * 1.1 + rng.randfn() * 0.16, 0.0, 1.0),
				rng.randf(), rng.randf(), rng.randf()))
		var surface := ShaderMaterial.new()
		surface.shader = preload("res://shaders/molten_debris.gdshader")
		surface.set_shader_parameter("stone", load("res://assets/sector/rock-albedo.png"))
		surface.set_shader_parameter("center", SectorMaps.origin(KORRATH) + center)
		surface.set_shader_parameter("reach", radius)
		surface.set_shader_parameter("sun_direction", sun)
		surface.set_shader_parameter("sunlight", starlight)
		var layer := MultiMeshInstance3D.new()
		layer.name = "Ejecta%d" % variant
		layer.multimesh = rocks
		layer.material_override = surface
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(layer)


static func korrath_palette() -> Array[Material]:
	var plate := SectorVisuals.material(Color("8d8781"))
	plate.albedo_texture = load("res://assets/sector/station-panels.png")
	plate.uv1_triplanar = true
	plate.uv1_scale = Vector3.ONE * 0.021
	plate.metallic = 0.38
	plate.roughness = 0.52
	var copper := plate.duplicate() as StandardMaterial3D
	copper.albedo_color = Color("d08455")
	copper.metallic = 0.55
	copper.roughness = 0.42
	var recess := SectorVisuals.material(Color("14100f"))
	recess.roughness = 0.8
	var furnace := SectorVisuals.material(Color("ff6a1c"), true)
	furnace.emission_energy_multiplier = 4.5
	return [plate, copper, recess, furnace]


## The Korrath weapon that opened the planet: a split barrel ringed with coils,
## fed by a furnace block and braced by recoil spades. It fires along -Z.
static func siege_lance(parent: Node3D, location: Vector3, target: Vector3, size: float, roll: float) -> void:
	var gun := SectorBackdrop.Geometry.new()
	const MUZZLE := -760.0
	for side: float in [-1.0, 1.0]:
		# Two armoured jaws taper towards the muzzle and leave the bore open.
		for step in 7:
			var z := -90.0 - step * 98.0
			var taper := 1.0 - step * 0.075
			gun.box(Vector3(side * 47 * taper, 0, z), Vector3(38 * taper, 118 * taper, 94), PLATE)
			gun.box(Vector3(side * 69 * taper, 0, z), Vector3(12, 78 * taper, 74), COPPER if step % 3 == 1 else PLATE)
			gun.box(Vector3(side * 27 * taper, 0, z), Vector3(3, 26 * taper, 80), FURNACE)
			for edge: float in [-1.0, 1.0]:
				gun.tube(Vector3(side * 50 * taper, edge * 66 * taper, z + 50), Vector3(side * 47 * taper, edge * 64 * taper, z - 50), 6.5, COPPER)
		# Muzzle claws.
		gun.box(Vector3(side * 42, 0, MUZZLE), Vector3(26, 96, 74), COPPER, Vector3(0, side * 0.24, 0))
		gun.box(Vector3(side * 62, 0, MUZZLE - 62), Vector3(16, 60, 110), PLATE, Vector3(0, side * 0.34, 0))
	for coil in 5:
		# Coil rings step down in diameter; each has a hot gap at its throat.
		var z := -120.0 - coil * 128.0
		var ring := 128.0 - coil * 11.0
		for segment in 20:
			if (segment + coil * 3) % 20 == 7 and coil > 1:
				continue # A plate lost to recoil.
			var turn := segment * TAU / 20.0
			var out := Vector3(cos(turn), sin(turn), 0)
			gun.box(out * ring + Vector3(0, 0, z), Vector3(ring * 0.34, 26, 44), PLATE if segment % 5 else COPPER, Vector3(0, 0, turn + PI * 0.5))
			gun.box(out * (ring - 14) + Vector3(0, 0, z), Vector3(ring * 0.24, 3, 15), FURNACE, Vector3(0, 0, turn + PI * 0.5))
		for spoke in 4:
			var turn := PI * 0.25 + spoke * PI * 0.5
			var out := Vector3(cos(turn), sin(turn), 0)
			gun.tube(out * 58 + Vector3(0, 0, z), out * (ring - 10) + Vector3(0, 0, z), 8, RECESS)
	# Furnace block, with an open grate on each flank.
	gun.box(Vector3(0, 0, 80), Vector3(230, 190, 250), PLATE)
	gun.box(Vector3(0, 0, 80), Vector3(262, 120, 190), RECESS)
	gun.box(Vector3(0, 112, 70), Vector3(130, 48, 190), PLATE)
	gun.box(Vector3(0, -112, 90), Vector3(150, 44, 170), COPPER)
	for side: float in [-1.0, 1.0]:
		for bar in 7:
			gun.box(Vector3(side * 134, 0, 2 + bar * 26), Vector3(6, 96, 9), FURNACE)
			gun.box(Vector3(side * 139, 0, 15 + bar * 26), Vector3(12, 116, 11), PLATE)
		# Radiator vanes swept back from the block.
		for vane in 5:
			var z := 110.0 + vane * 46.0
			gun.box(Vector3(side * (205 + vane * 9), 40 - vane * 20, z), Vector3(170, 7, 34), PLATE if vane % 2 else COPPER, Vector3(0, side * -0.32, side * 0.16))
			gun.box(Vector3(side * (205 + vane * 9), 45 - vane * 20, z), Vector3(118, 2, 5), FURNACE, Vector3(0, side * -0.32, side * 0.16))
		# Recoil spades.
		gun.tube(Vector3(side * 84, -80, 140), Vector3(side * 190, -240, 270), 13, COPPER)
		gun.tube(Vector3(side * 84, 80, 140), Vector3(side * 170, 215, 290), 11, COPPER)
		gun.box(Vector3(side * 200, -258, 285), Vector3(86, 26, 130), PLATE, Vector3(0.4, side * 0.3, 0))
		gun.box(Vector3(side * 180, 232, 304), Vector3(70, 22, 110), PLATE, Vector3(-0.4, side * 0.3, 0))
	for exhaust in 3:
		var x := (exhaust - 1) * 68.0
		gun.tube(Vector3(x, 0, 190), Vector3(x, 0, 262), 30, RECESS)
		gun.tube(Vector3(x, 0, 250), Vector3(x, 0, 264), 21, FURNACE)
	var lance := gun.finish(parent, "SiegeLance", location, Vector3.ZERO, korrath_palette())
	lance.basis = (Basis.looking_at(target - location, Vector3.UP) * Basis(Vector3.BACK, roll)).scaled(Vector3.ONE * size)
	var flare := ShaderMaterial.new()
	flare.shader = preload("res://shaders/ember_glow.gdshader")
	flare.set_shader_parameter("energy", 1.1)
	var card := SectorVisuals.mesh(lance, QuadMesh.new(), Vector3(0, 0, MUZZLE - 150), flare)
	card.name = "MuzzleGlow"
	card.scale = Vector3.ONE * 330.0
	card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Sylith Hollow: the choir gathers round a pulsar. Its beams sweep a ring of
## ice that keeps glowing after each pass, and pylons answer from the dark.
static func sylith_hollow(parent: Node3D, settings: GameSettings) -> void:
	const RING := 2050.0
	var center: Vector3 = SectorBackdrop.THEMES[SYLITH]["planet"]
	var toward := -center.normalized()
	var side := toward.cross(Vector3.UP).normalized()
	# Tip the ring towards the pilot and roll it across the view.
	var spin := side.cross(toward).rotated(side, 0.42).rotated(toward, 0.34).normalized()
	var beam := spin.rotated(spin.cross(toward).normalized(), 0.66)
	var drift := Drift.new()
	drift.name = "HollowDrift"
	drift.settings = settings
	parent.add_child(drift)
	var star := SectorMaps.origin(SYLITH) + center

	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * RING * 2.0
	var powder := pulsar_surface(preload("res://shaders/choir_ring.gdshader"), star, spin, beam)
	var ring := SectorVisuals.mesh(drift, plane, center, powder)
	ring.name = "ChoirRing"
	ring.basis = Basis(Quaternion(Vector3.UP, spin))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ice_shards(drift, center, RING, star, spin, beam)

	var card := QuadMesh.new()
	var heart := SectorVisuals.mesh(drift, card, center,
		pulsar_surface(preload("res://shaders/pulsar_star.gdshader"), star, spin, beam))
	heart.name = "Pulsar"
	heart.scale = Vector3.ONE * 2100.0
	heart.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var strip := PlaneMesh.new()
	strip.size = Vector2.ONE
	strip.subdivide_depth = 24
	choir(drift, center, star, spin, beam)
	for pole: float in [1.0, -1.0]:
		var light := pulsar_surface(preload("res://shaders/pulsar_beam.gdshader"), star, spin, beam)
		light.set_shader_parameter("pole", pole)
		var ray := SectorVisuals.mesh(drift, strip, center, light)
		ray.name = "BeamNorth" if pole > 0.0 else "BeamSouth"
		ray.extra_cull_margin = 5200.0
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func pulsar_surface(shader: Shader, star: Vector3, spin: Vector3, beam: Vector3) -> ShaderMaterial:
	var surface := ShaderMaterial.new()
	surface.shader = shader
	surface.set_shader_parameter("star", star)
	surface.set_shader_parameter("spin_axis", spin)
	surface.set_shader_parameter("beam_rest", beam)
	return surface


static func ice_shards(parent: Node3D, center: Vector3, ring: float, star: Vector3, spin: Vector3, beam: Vector3) -> void:
	var across := spin.cross(Vector3.FORWARD).normalized()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77003
	for variant in 3:
		var shards := MultiMesh.new()
		shards.transform_format = MultiMesh.TRANSFORM_3D
		shards.use_custom_data = true
		shards.mesh = SectorBackdrop.belt_meshes[variant]
		shards.instance_count = 620
		for index in shards.instance_count:
			var turn := rng.randf() * TAU
			var span := pow(rng.randf(), 0.8)
			# Leave the ring's two cleared orbits open.
			for gap: float in [0.36, 0.72]:
				if absf(span - gap) < 0.035:
					span += 0.07
			var distance := lerpf(0.31, 1.0, minf(span, 1.0)) * ring
			var size := lerpf(4.0, 46.0, pow(rng.randf(), 5.0)) * lerpf(0.6, 1.25, span)
			var lift := rng.randfn() * lerpf(5.0, 26.0, span)
			var shape := Vector3(1.0, rng.randf_range(0.45, 0.9), rng.randf_range(0.5, 1.7)) * size
			var tilt := Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
			shards.set_instance_transform(index, Transform3D(tilt.scaled_local(shape),
				center + across.rotated(spin, turn) * distance + spin * lift))
			shards.set_instance_custom_data(index, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
		var surface := pulsar_surface(preload("res://shaders/choir_ice.gdshader"), star, spin, beam)
		surface.set_shader_parameter("stone", load("res://assets/sector/rock-albedo.png"))
		surface.set_shader_parameter("reach", ring)
		var layer := MultiMeshInstance3D.new()
		layer.name = "ChoirIce%d" % variant
		layer.multimesh = shards
		layer.material_override = surface
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(layer)


## Tuning forks taller than any station. Each hums as a beam goes by: rings of
## light climb its tines (see choir_pylon.gdshader).
static func choir(parent: Node3D, center: Vector3, star: Vector3, spin: Vector3, beam: Vector3) -> void:
	var forks := MultiMesh.new()
	forks.transform_format = MultiMesh.TRANSFORM_3D
	forks.use_custom_data = true
	forks.mesh = pylon()
	# Position, height and lean. They stand in a loose arc facing the star.
	var stands := [
		[Vector3(1050, -260, -2250), 760.0, -0.10], [Vector3(1560, -330, -2000), 980.0, 0.07],
		[Vector3(2050, -250, -1480), 700.0, 0.16], [Vector3(-1980, -420, -1750), 900.0, -0.12],
		[Vector3(-2300, -300, -950), 640.0, 0.10], [Vector3(-1250, -300, 2050), 820.0, 0.08],
		[Vector3(-1850, -380, 1650), 620.0, -0.14], [Vector3(950, -360, 2300), 940.0, -0.06],
	]
	forks.instance_count = stands.size()
	for index in stands.size():
		var place: Vector3 = stands[index][0]
		var height: float = stands[index][1]
		var facing := Basis.looking_at((center - place) * Vector3(1, 0, 1), Vector3.UP)
		var pose := facing * Basis(Vector3.BACK, float(stands[index][2])) * Basis(Vector3.RIGHT, 0.08)
		forks.set_instance_transform(index, Transform3D(pose.scaled_local(Vector3.ONE * height), place))
		forks.set_instance_custom_data(index, Color(index * 0.618 - floorf(index * 0.618), 0, 0))
	var surface := pulsar_surface(preload("res://shaders/choir_pylon.gdshader"), star, spin, beam)
	var stand := MultiMeshInstance3D.new()
	stand.name = "ChoirPylons"
	stand.multimesh = forks
	stand.material_override = surface
	stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(stand)


## A fork one unit tall, swept as smooth tubes. UV.y is the height along a tine
## and UV.x its bend around the surface; UV2.x marks collars.
static func pylon() -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		var spine: Array[Vector4] = []
		for step in 29:
			# Tines part from a shared root, bow outwards and close at the tips.
			var t := step / 28.0
			var bow := sin(pow(t, 0.62) * PI * 0.94) * 0.150 + 0.012
			var girth := 0.034 * pow(1.0 - t, 0.55) * smoothstep(-0.10, 0.12, t) + 0.0015
			spine.append(Vector4(side * bow, t, 0.05 * sin(t * PI) * side, girth))
		sweep(mesh, spine, 0.52, 0.0)
	# The root tapers into a long needle below.
	var root: Array[Vector4] = []
	for step in 13:
		var t := step / 12.0
		root.append(Vector4(0, lerpf(-0.55, 0.05, t), 0, 0.036 * pow(t, 1.4) + 0.0008))
	sweep(mesh, root, 0.75, 0.0)
	# Collars float free around the fork without touching it.
	for collar: Vector3 in [Vector3(0.40, 0.250, 0.0042), Vector3(0.53, 0.205, 0.0030), Vector3(-0.10, 0.085, 0.0045)]:
		var hoop: Array[Vector4] = []
		for step in 57:
			var turn := step * TAU / 56.0
			hoop.append(Vector4(cos(turn) * collar.y, collar.x, sin(turn) * collar.y, collar.z))
		sweep(mesh, hoop, 1.0, 1.0)
	mesh.generate_normals()
	mesh.index()
	return mesh.commit()


static func sweep(mesh: SurfaceTool, spine: Array[Vector4], flatten: float, collar: float) -> void:
	const SIDES := 10
	mesh.set_smooth_group(0)
	var rings: Array[PackedVector3Array] = []
	for index in spine.size():
		var here := spine[index]
		var before := spine[maxi(index - 1, 0)]
		var after := spine[mini(index + 1, spine.size() - 1)]
		var along := Vector3(after.x - before.x, after.y - before.y, after.z - before.z).normalized()
		var side := along.cross(Vector3.BACK if absf(along.y) > 0.5 else Vector3.UP).normalized()
		var up := side.cross(along)
		var points := PackedVector3Array()
		for corner in SIDES:
			var turn := corner * TAU / SIDES
			points.append(Vector3(here.x, here.y, here.z) + (side * cos(turn) * flatten + up * sin(turn)) * here.w)
		rings.append(points)
	mesh.set_uv2(Vector2(collar, 0))
	for index in spine.size() - 1:
		for corner in SIDES:
			var next := (corner + 1) % SIDES
			for cut: Vector2i in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(1, 0)]:
				mesh.set_uv(Vector2(float(corner + cut.x) / SIDES, spine[index + cut.y].y))
				mesh.add_vertex(rings[index + cut.y][next if cut.x else corner])
