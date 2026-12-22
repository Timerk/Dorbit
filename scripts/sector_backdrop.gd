class_name SectorBackdrop
extends RefCounted
## Client-only scenery for the reclamation campaign. No physics or mission state.

const THEMES := [
	{"planet": Vector3(-1900, 1050, -3400), "radius": 1300.0, "ocean": Color("164a70"), "land": Color("637457"), "atmosphere": Color("4789d4"), "water": 1.0, "clouds": 0.65, "mining": 0.0, "cool": Color("215d93"), "warm": Color("347c91"), "light": Color("74b7ce")},
	{"planet": Vector3(2000, 1020, -3550), "radius": 1350.0, "ocean": Color("554632"), "land": Color("b48a56"), "atmosphere": Color("b68d52"), "water": 0.0, "clouds": 0.08, "mining": 1.0, "cool": Color("80653a"), "warm": Color("c48a3c"), "light": Color("e0b46a")},
	{"planet": Vector3(-1830, 570, -4290), "radius": 865.0, "ocean": Color("382c29"), "land": Color("916957"), "atmosphere": Color("b36045"), "water": 0.0, "clouds": 0.04, "mining": 0.8, "cool": Color("68362e"), "warm": Color("bc5940"), "light": Color("d98660")},
	{"orbit_yaw": PI * 0.5, "planet": Vector3(-4450, 935, -920), "radius": 1350.0, "ocean": Color("1d263c"), "land": Color("555265"), "atmosphere": Color("557ca7"), "water": 0.2, "clouds": 0.05, "mining": 1.0, "cool": Color("454980"), "warm": Color("9161b2"), "light": Color("558fac")},
	# Vashar Rift: a black hole takes the planet's place. See ArenaScenery.
	{"planet": Vector3(-1250, 830, -3600), "radius": 0.0, "ocean": Color("1a0f24"), "land": Color("3b2346"), "atmosphere": Color("b04cff"), "water": 0.0, "clouds": 0.0, "mining": 1.0, "cool": Color("3a1752"), "warm": Color("b0367f"), "light": Color("c86bff")},
	# Korrath Bastion: a forge world the siege engineers broke open.
	{"planet": Vector3(1750, 640, -3900), "radius": 1550.0, "ocean": Color("2a1208"), "land": Color("5a2a14"), "atmosphere": Color("ff7a2e"), "water": 0.0, "clouds": 0.02, "mining": 1.0, "cool": Color("3d1a10"), "warm": Color("c2541f"), "light": Color("ff9a52")},
	# Sylith Hollow: a pulsar inside a ring of ice.
	{"planet": Vector3(-950, 640, -3950), "radius": 0.0, "ocean": Color("0d2a33"), "land": Color("3e6b70"), "atmosphere": Color("5ff0e0"), "water": 0.3, "clouds": 0.3, "mining": 0.6, "cool": Color("0f3540"), "warm": Color("2a8f8a"), "light": Color("8ff5e8")},
	# Last Light. The terminator cuts across the giant's storm belts.
	{"planet": Vector3(-2327.5, 855, -3610), "radius": 1615.0, "atmosphere": Color("7edcca"), "giant": true,
		"cool": Color("214364"), "warm": Color("377b68"), "light": Color("ffcd88")},
]


const CLOUD_COUNT: int = 40
const GRIT_SPAN := 384.0
const GRIT_GROUPS := 192
# Tilt the repeat cell away from the gate routes and cardinal flight axes.
const GRIT_TILT := Vector3(0.31, 0.47, -0.23)
# Compatibility sky tuning; see space.gdshader.
const COMPATIBILITY_SKY_SOFTNESS: float = 0.45
const COMPATIBILITY_NEBULA_GAIN: float = 0.84
const ROCK_TINTS := [
	Color("a2a3a6"), Color("b69b76"), Color("ad8374"), Color("9395b3"),
	Color("a28eac"), Color("b4876c"), Color("8caaa8"), Color("999989"),
]
# These meshes live in every belt. Reuse them after M1 releases the GLB scenes.
static var belt_meshes: Dictionary[int, Mesh] = {}

# SurfaceTool.append_from reads a mesh's surface for every placement. Keep
# these three source shapes on the CPU so a first visit never reads back
# hundreds of GPU buffers. Only the merged landmark is submitted for drawing.
class Stamp extends Mesh:
	var arrays: Array
	var format := 0

	func _init(source: Array) -> void:
		arrays = source
		for slot in arrays.size():
			if arrays[slot] != null:
				format |= 1 << slot

	func _get_surface_count() -> int:
		return 1

	func _surface_get_format(_index: int) -> int:
		return format

	func _surface_get_array_len(_index: int) -> int:
		return arrays[Mesh.ARRAY_VERTEX].size()

	func _surface_get_array_index_len(_index: int) -> int:
		return arrays[Mesh.ARRAY_INDEX].size()

	func _surface_get_arrays(_index: int) -> Array:
		return arrays

	func _surface_get_primitive_type(_index: int) -> int:
		return Mesh.PRIMITIVE_TRIANGLES


# Merge repeated model parts by material, keeping each landmark to four draw calls.
class Geometry:
	extends RefCounted
	var surfaces: Array[SurfaceTool] = []
	static var cylinder: Stamp
	static var sphere: Stamp
	static var panel: Stamp
	var frame_pipe: Stamp
	var frame_plate: Stamp

	func _init(light_frame := false) -> void:
		if panel == null:
			var pipe := CylinderMesh.new()
			pipe.top_radius = 1.0
			pipe.bottom_radius = 1.0
			pipe.height = 1.0
			pipe.radial_segments = 10
			cylinder = Stamp.new(pipe.get_mesh_arrays())
			var dome := SphereMesh.new()
			dome.radius = 1.0
			dome.height = 2.0
			dome.radial_segments = 12
			dome.rings = 6
			sphere = Stamp.new(dome.get_mesh_arrays())
			panel = Stamp.new(beveled_panel())
		if light_frame:
			# Hundreds of narrow ribs on the distant carrier. Keep the end
			# caps and section widths but omit subpixel bevels and pipe facets.
			var strut := CylinderMesh.new()
			strut.top_radius = 1.0
			strut.bottom_radius = 1.0
			strut.height = 1.0
			strut.radial_segments = 6
			frame_pipe = Stamp.new(strut.get_mesh_arrays())
			frame_plate = Stamp.new(BoxMesh.new().get_mesh_arrays())
		for index in range(4):
			var surface := SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surfaces.append(surface)

	func part(shape: Mesh, transform: Transform3D, material_index: int) -> void:
		surfaces[material_index].append_from(shape, 0, transform)

	func box(location: Vector3, size: Vector3, material_index: int, rotation: Vector3 = Vector3.ZERO) -> void:
		var shape := frame_plate if frame_plate and size.y <= 8.0 else panel
		part(shape, Transform3D(Basis.from_euler(rotation).scaled_local(size), location), material_index)

	func beveled_panel() -> Array:
		var builder := SurfaceTool.new()
		builder.begin(Mesh.PRIMITIVE_TRIANGLES)
		var outline: Array[Vector2] = [Vector2(-0.38,-0.5),Vector2(0.38,-0.5),Vector2(0.5,-0.38),Vector2(0.5,0.38),Vector2(0.38,0.5),Vector2(-0.38,0.5),Vector2(-0.5,0.38),Vector2(-0.5,-0.38)]
		for index in outline.size():
			var a := outline[index]
			var b := outline[(index+1)%outline.size()]
			var front_a := Vector3(a.x*0.88,a.y*0.88,0.5)
			var front_b := Vector3(b.x*0.88,b.y*0.88,0.5)
			var rim_a := Vector3(a.x,a.y,0.42)
			var rim_b := Vector3(b.x,b.y,0.42)
			var back_a := Vector3(a.x*0.88,a.y*0.88,-0.5)
			var back_b := Vector3(b.x*0.88,b.y*0.88,-0.5)
			var rear_a := Vector3(a.x,a.y,-0.42)
			var rear_b := Vector3(b.x,b.y,-0.42)
			for vertex: Vector3 in [Vector3(0,0,0.5),front_b,front_a,Vector3(0,0,-0.5),back_a,back_b,front_a,front_b,rim_b,front_a,rim_b,rim_a,rim_a,rim_b,rear_b,rim_a,rear_b,rear_a,rear_a,rear_b,back_b,rear_a,back_b,back_a]:
				builder.set_uv(Vector2(vertex.x+0.5,vertex.y+0.5))
				builder.add_vertex(vertex)
		builder.generate_normals()
		# Pipes and spheres are indexed. Without indices, panels sharing
		# their surface contribute vertices but no triangles to the draw.
		builder.index()
		return builder.commit_to_arrays()

	func ball(location: Vector3, radius: float, material_index: int) -> void:
		part(sphere, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*radius), location), material_index)

	func tube(start: Vector3, finish: Vector3, radius: float, material_index: int) -> void:
		var direction := finish - start
		if direction.length() < 0.01:
			return
		var basis := Basis(Quaternion(Vector3.UP, direction.normalized()))
		var shape := frame_pipe if frame_pipe and radius <= 4.0 else cylinder
		part(shape, Transform3D(basis.scaled_local(Vector3(radius, direction.length(), radius)), (start+finish)*0.5), material_index)

	func finish(parent: Node3D, label: String, location: Vector3, rotation: Vector3, materials: Array[Material]) -> Node3D:
		var node := Node3D.new()
		node.name = label
		node.position = location
		node.rotation = rotation
		parent.add_child(node)
		for index in surfaces.size():
			var shape := surfaces[index].commit()
			if shape == null or shape.get_surface_count() == 0:
				continue
			var instance := SectorVisuals.mesh(node, shape, Vector3.ZERO, materials[index])
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return node


static func sun_rotation(map: int) -> Vector3:
	if map == 3:
		# Rake light across the captured deck and the gate-facing planetary limb.
		return Vector3(-32, 38, 0)
	if map == 4:
		# The accretion disc lights the rift. Keep its key light a little off
		# the disc so hulls between the pilot and the hole show a lit flank.
		return Vector3(-24, -118, 0)
	if map == 5:
		# Half phase: daylight on the intact limb, the breach glowing at night.
		return Vector3(-22, 88, 0)
	if map == 6:
		return Vector3(-20, -142, 0)
	if map == SectorMaps.LAST_LIGHT:
		return Vector3(-29, 103, 0)
	return SectorVisuals.OUTPOST_SUN_ROTATION if map == 0 else SectorVisuals.SUN_ROTATION


# Scenery was authored for the core sphere. Scale distances and sizes together
# so the center view and the parallax at the flight boundary stay unchanged.
static func scenery_scale(map: int) -> float:
	return Sector.flight_radius(map) / Sector.CORE_RADIUS


static func camera_far(map: int) -> float:
	return 8500.0 * scenery_scale(map)


static func build(parent: Node3D, map: int) -> Node3D:
	var root := build_bodies(parent, map)
	build_structures(root, map)
	return root


## The planet, moon, belts, wreckage and clouds; build_structures then adds
## the map's stations and relays. A staged sector setup runs them a frame apart.
static func build_bodies(parent: Node3D, map: int) -> Node3D:
	var root := Node3D.new()
	root.name = "DistantScenery" if map == 0 else "Map%dBackdrop" % (map+1)
	root.position = SectorMaps.origin(map)
	root.scale = Vector3.ONE * scenery_scale(map)
	parent.add_child(root)
	var theme: Dictionary = THEMES[map]
	var planet_position: Vector3 = theme["planet"]
	var radius: float = theme["radius"]
	var sun_direction := Basis.from_euler(sun_rotation(map) * PI / 180.0).z
	if map == 4:
		ArenaScenery.vashar_rift(root, parent.settings if parent is Sector else null)
	elif not GalaxyGates.is_arena(map):
		planet(root, "ColonyPlanet", planet_position, radius, theme, float(map)*2.3, sun_direction,
			1.0 if map == 0 else 0.0)
	var moon_theme: Dictionary = theme.duplicate()
	moon_theme["water"] = 0.0
	moon_theme["clouds"] = 0.0
	moon_theme["mining"] = 0.0
	moon_theme["land"] = Color("555861")
	if map != 6: # Sylith's ring fills that part of the sky.
		var moon := Vector3(-planet_position.x*0.45, 1250, -4600)
		if map == SectorMaps.LAST_LIGHT:
			moon = Vector3(3020, 1570, -4320)
		planet(root, "DistantMoon", moon, 280.0, moon_theme,
			13.0, sun_direction)
	if map == 1:
		dust_ring(root, planet_position, radius, theme["atmosphere"], sun_direction)
	if map == 1:
		var quarry := PatrolQuarry.new()
		quarry.name = "PatrolQuarry"
		quarry.flight = parent as Sector
		root.add_child(quarry)
		quarry.build()
	asteroid_belt(root, map, parent.settings if parent is Sector else null)
	if map == 5:
		ArenaScenery.korrath_bastion(root, parent.settings if parent is Sector else null, sun_direction)
	elif map == 6:
		ArenaScenery.sylith_hollow(root, parent.settings if parent is Sector else null)
	wreckage_field(root, map)
	nebula_clouds(root, map)
	if map == 1:
		# Keep the drifting foreground veil thin over the dark working faces.
		var clouds := root.get_node("NebulaClouds") as MultiMeshInstance3D
		(clouds.material_override as ShaderMaterial).set_shader_parameter("density", 0.10)
	mineral_grit(root, map, sun_direction)
	if map == 0:
		HuntingLane.build(root, parent as Sector, parent.settings if parent is Sector else null)
	if map in [1, 2]:
		gate_debris(root, map, parent.settings if parent is Sector else null)
		var works := BrokenWorks.new()
		works.name = "BrokenWorks"
		# Gate lanes and their fade distances stay in flight metres.
		works.scale = Vector3.ONE / root.scale.x
		works.flight = parent as Sector
		root.add_child(works)
		works.populate(map)
		works.finish(map)
	return root


class PatrolQuarry extends Node3D:
	var flight: Sector
	var wheel: MeshInstance3D

	func build() -> void:
		var model := (load("res://assets/sector/patrol-quarry.glb") as PackedScene).instantiate()
		add_child(model)
		var surface := ShaderMaterial.new()
		surface.shader = preload("res://shaders/patrol_quarry.gdshader")
		surface.set_shader_parameter("stone", load("res://assets/sector/rock-albedo.png"))
		surface.set_shader_parameter("plate", load("res://assets/sector/gantry-panel-albedo.png"))
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			part.material_override = surface
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wheel = model.get_node("Buckets")
		for bench: String in ["Benches", "Tailings"]:
			add_dust(model.get_node(bench))

	func add_dust(bench: MeshInstance3D) -> void:
		# Dust kicked up along each haul road. Use the existing soft gas
		# pipeline, with smaller, warm wisps anchored to the terraces.
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		batch.mesh = QuadMesh.new()
		batch.instance_count = 40
		var rng := RandomNumberGenerator.new()
		rng.seed = 339
		var depot := bench.name == "Tailings"
		for i in batch.instance_count:
			var row := i % 5
			var pos := Vector3(rng.randf_range(-1630, -800 + row * 290), -260 - 207 * row, 680 + row * 76)
			var width := rng.randf_range(185, 415)
			var scale_factor := 0.78 if depot else 1.10
			pos *= scale_factor
			if depot:
				pos.x *= -1.0
			width *= scale_factor
			batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * width), pos))
			batch.set_instance_custom_data(i, Color(rng.randf(), 0, 0))
		var haze := ShaderMaterial.new()
		haze.shader = preload("res://shaders/nebula_cloud.gdshader")
		haze.set_shader_parameter("gas_cool", Color("9f7640"))
		haze.set_shader_parameter("gas_light", Color("f5bd74"))
		haze.set_shader_parameter("density", 0.13)
		var dust := MultiMeshInstance3D.new()
		dust.multimesh = batch
		dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dust.material_override = haze
		dust.extra_cull_margin = 210.0
		bench.add_child(dust)

	func _process(delta: float) -> void:
		if is_visible_in_tree() and flight and not flight.settings.reduce_motion:
			wheel.rotation.z = wrapf(wheel.rotation.z + delta * 0.025, -PI, PI)


static func build_structures(root: Node3D, map: int) -> void:
	var theme: Dictionary = THEMES[map]
	var planet_position: Vector3 = theme["planet"]
	var radius: float = theme["radius"]
	if map == 0:
		orbital_debris(root, planet_position, radius * 1.24)
		derelict(root, Vector3(-1450, -240, -1600), Vector3(0.2, -0.45, 0.3), 2.2)
		derelict(root, Vector3(1000, 430, 1700), Vector3(-0.3, 0.6, -0.2), 1.5)
		reconstruction(root)
	elif map == 1:
		# Bring the machinery ahead of the near dust band without changing its
		# apparent size or position on approach from Outpost 01.
		var approach := SectorMaps.arrival(map, 0, 2) - SectorMaps.origin(map)
		planet_collectors(root, planet_position, radius, 2, approach, 0.76)
		human_relay(root, Vector3(-950, 80, -2810), 1.3)
		derelict(root, Vector3(-1800, -520, -1320), Vector3(0.3, 0.7, 0.5), 2.8)
		derelict(root, Vector3(1350, 180, 1500), Vector3(0.1, -0.6, 0.25), 1.5)
	elif map == 2:
		planet_collectors(root, planet_position, radius, 1)
		var wreck := Vector3(1550, 160, -2300)
		derelict(root, wreck + Vector3(650, 285, 60), Vector3(0.2, -0.85, 0.3), 7.5)
		salvage_rig(root, wreck + Vector3(150, 80, 180))
		carrier(root, wreck, Vector3(0.15, -1.3, 0.22))
		human_relay(root, Vector3(-1450, -280, -1500), 1.5)
		human_ring(root, Vector3(-1800, 500, 2150), 330.0, Vector3(0.3, -0.7, 0.4))
	elif map == 3:
		# M3 arrivals look toward -X. Turn the open side of the complex away
		# from the M2 gate, keeping the planet shader's world axes intact.
		var orbit := Node3D.new()
		orbit.name = "FrontierOrbit"
		orbit.position = planet_position
		orbit.rotation.y = theme["orbit_yaw"]
		root.add_child(orbit)
		captured_ring(orbit, Vector3.ZERO, radius * 1.3)
		# Tighten the cluster in its own plane, clear of the two broken spans.
		planet_collectors(orbit, Vector3.ZERO, radius, 3, Vector3(360, -1110, radius + 330), 0.7)
		alien_relay(root, Vector3(-1650, 120, -2450))
		human_relay(root, Vector3(-1500, -160, -2150), 1.0)
		alien_relay(root, Vector3(1750, -250, 1800), 0.55)


static func activate(parent: Node3D, map: int) -> void:
	var world := parent.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world == null:
		return
	var surface := world.environment.sky.sky_material as ShaderMaterial
	var theme: Dictionary = THEMES[map]
	surface.set_shader_parameter("nebula_cool", theme["cool"])
	surface.set_shader_parameter("nebula_warm", theme["warm"])
	surface.set_shader_parameter("nebula_light", theme["light"])
	surface.set_shader_parameter("cloud_offset", Vector3(5+map*7, 1+map*3, 9-map*2))
	surface.set_shader_parameter("panorama_rotation", float(map)*0.73)
	surface.set_shader_parameter("nebula_panorama", load("res://assets/sector/tidal/dust.webp") if map == 0 else preload("res://assets/sector/nebula-panorama.png"))
	surface.set_shader_parameter("tidal_dust", map == 0)
	# Compatibility lacks the bloom, TAA and haze that soften the painted dust lanes.
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	surface.set_shader_parameter("edge_softness", COMPATIBILITY_SKY_SOFTNESS if compatibility else 0.0)
	# Only the visible gas changes here. The radiance cubemap ignores this gain.
	var gain := COMPATIBILITY_NEBULA_GAIN if compatibility else 1.0
	surface.set_shader_parameter("nebula_gain", gain * float({1: 0.49, 4: 0.86, 6: 0.33, 7: 0.44}.get(map, 1.0)))
	surface.set_shader_parameter("highlight_reduction", 0.0 if OS.has_feature("web") else 0.32)
	# Match the metal and rock highlights to the sector's stellar light.
	var sun := parent.get_node("Sun") as DirectionalLight3D
	var fill := parent.get_node("Fill") as DirectionalLight3D
	sun.rotation_degrees = sun_rotation(map)
	surface.set_shader_parameter("sun_direction", sun.basis.z)
	sun.light_color = Color("ffdfbd") if map == 0 else (theme["light"] as Color).lerp(Color.WHITE,0.45)
	surface.set_shader_parameter("sun_color", sun.light_color)
	ArenaScenery.configure_sky(surface, map)
	fill.light_color = Color("6e9edb") if map == 0 else (theme["cool"] as Color).lerp(Color.WHITE,0.35)
	if RenderPipeline.cinematic():
		# Cool scattered fill washes the unlit faces of the belt blue against
		# gold and red dust. Keep direct hull lighting intact on both routes.
		var warm_dust := map in [1, 2]
		world.environment.volumetric_fog_albedo = Color("a99f99") if warm_dust else RenderPipeline.COOL_HAZE
		sun.light_volumetric_fog_energy = 0.62 if warm_dust else RenderPipeline.SUN_SCATTER
		if GalaxyGates.is_arena(map):
			# Arena light comes from ahead of the pilot. Full haze would glow in
			# front of every distant rock and flatten it.
			sun.light_volumetric_fog_energy = 0.10
		fill.light_volumetric_fog_energy = 0.14 if warm_dust else 1.0


static func planet(parent: Node3D, label: String, location: Vector3, radius: float, theme: Dictionary,
		seed_value: float, sun_direction: Vector3, settlements: float = 0.0) -> void:
	# The shader divides world-space camera distance by local vertex radius
	# for cloud detail. Bake the scale into both spheres and cancel it on the nodes.
	radius *= parent.scale.x
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius*2.0
	shape.radial_segments = 96
	shape.rings = 48
	var night_exposure := 0.16 if settlements > 0.0 else 1.0
	var surface := ShaderMaterial.new()
	if label == "ColonyPlanet" and theme.get("giant", false):
		surface.shader = preload("res://shaders/last_light.gdshader")
		surface.set_shader_parameter("surface_map", load("res://assets/sector/mineral-surface.png"))
	else:
		solid_surface(surface, label, theme, seed_value, settlements, night_exposure)
	surface.set_shader_parameter("sun_direction", sun_direction)
	var instance := SectorVisuals.mesh(parent, shape, location, surface)
	instance.scale = Vector3.ONE / parent.scale.x
	instance.name = label
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A separate thin shell carries the luminous atmosphere beyond the solid limb.
	if label == "ColonyPlanet":
		var shell := SphereMesh.new()
		shell.radius = radius*1.032
		shell.height = shell.radius*2.0
		shell.radial_segments = 96
		shell.rings = 48
		var haze := ShaderMaterial.new()
		haze.shader = preload("res://shaders/atmosphere.gdshader")
		haze.set_shader_parameter("tint", theme["atmosphere"])
		haze.set_shader_parameter("sun_direction", sun_direction)
		haze.set_shader_parameter("night_exposure", night_exposure)
		var atmosphere := SectorVisuals.mesh(parent, shell, location, haze)
		atmosphere.scale = instance.scale
		atmosphere.name = "Atmosphere"
		atmosphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func solid_surface(surface: ShaderMaterial, label: String, theme: Dictionary,
		seed_value: float, settlements: float, night_exposure: float) -> void:
	surface.shader = preload("res://shaders/planet.gdshader")
	surface.set_shader_parameter("night_exposure", night_exposure)
	surface.set_shader_parameter("surface_map", load("res://assets/sector/colony-surface-war.png" if theme["water"] == 1.0 else "res://assets/sector/mineral-surface.png"))
	surface.set_shader_parameter("war_damage", 1.0 if theme["water"] == 1.0 else 0.0)
	var tint := Color.WHITE
	if theme["water"] != 1.0:
		tint = Color("d6b18a") if seed_value < 4.0 else (Color("bd8874") if seed_value < 6.0 else Color("77604e"))
	if label == "DistantMoon":
		tint = Color("a1a9b5")
	surface.set_shader_parameter("surface_tint", tint)
	surface.set_shader_parameter("surface_desaturation", 0.9 if label == "DistantMoon" else (0.6 if seed_value > 6.0 else 0.0))
	# Put the colony's bombarded continent on the visible, sunlit hemisphere.
	surface.set_shader_parameter("surface_rotation", 0.16 if theme["water"] == 1.0 else seed_value*0.17)
	surface.set_shader_parameter("atmosphere_color", theme["atmosphere"])
	surface.set_shader_parameter("mining_amount", theme["mining"])
	if label == "ColonyPlanet" and theme.has("orbit_yaw"):
		var yaw: float = theme["orbit_yaw"]
		surface.set_shader_parameter("mining_axis", Vector2(sin(yaw), cos(yaw)))
	surface.set_shader_parameter("terrain_seed", seed_value)
	surface.set_shader_parameter("settlement_amount", settlements)
	surface.set_shader_parameter("water_amount", theme["water"])
	surface.set_shader_parameter("cloud_amount", theme["clouds"])


static func dust_ring(parent: Node3D, location: Vector3, radius: float, tint: Color, sun_direction: Vector3) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * radius * 3.2
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://shaders/planet_rings.gdshader")
	surface.set_shader_parameter("tint", tint.lerp(Color("aeada7"), 0.55))
	surface.set_shader_parameter("sun_direction", sun_direction)
	var ring := SectorVisuals.mesh(parent, plane, location, surface)
	ring.name = "PlanetDustRing"
	ring.rotation = Vector3(0.27, 0.12, -0.21)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func palette(alien: bool = false) -> Array[Material]:
	var hull := SectorVisuals.material(Color("142732") if alien else Color("4c5866"))
	hull.metallic = 0.65
	hull.albedo_texture = load("res://assets/sector/station-panels.png")
	hull.uv1_triplanar = true
	hull.uv1_scale = Vector3.ONE*0.035
	hull.roughness = 0.55 if not alien else 0.32
	var frame := SectorVisuals.material(Color("38545d") if alien else Color("7c807d"))
	frame.albedo_texture = hull.albedo_texture
	frame.uv1_triplanar = true
	frame.uv1_scale = hull.uv1_scale
	var dark := SectorVisuals.material(Color("10222b") if alien else Color("222b32"))
	var light := SectorVisuals.material(Color("41cfc5") if alien else Color("ae814c"), true)
	return [hull, frame, dark, light]


static func human_ring(parent: Node3D, location: Vector3, radius: float, rotation: Vector3) -> void:
	var geometry := Geometry.new()
	for index in range(40):
		if index % 10 in [0, 1, 2]:
			continue # Broken spans expose the original defense structure.
		var angle := float(index)*TAU/40.0
		var radial := Vector3(cos(angle), sin(angle), 0)
		var tangent := Vector3(-sin(angle), cos(angle), 0)
		var center := radial*radius
		for depth: float in [-42.0, 42.0]:
			geometry.tube(center-tangent*radius*0.066+Vector3(0,0,depth), center+tangent*radius*0.066+Vector3(0,0,depth), 7.0, 1)
		geometry.box(center, Vector3(radius*0.125, 46, 84), 0, Vector3(0,0,angle+PI/2))
		for rib in range(5):
			var offset := tangent*(float(rib)-2.0)*radius*0.024
			geometry.box(center+offset, Vector3(5, 62, 96), 1, Vector3(0,0,angle+PI/2))
			geometry.box(center+offset+Vector3(0,0,50), Vector3(3, 22, 2), 3, Vector3(0,0,angle+PI/2))
		geometry.tube(center-tangent*radius*0.062+Vector3(0,0,48), center+tangent*radius*0.062+Vector3(0,0,48), 1.5, 3)
		geometry.box(center+radial*35, Vector3(32, 50, 36), 2, Vector3(0,0,angle+PI/2))
		geometry.tube(center-radial*38, center+radial*48, 5.0, 1)
		if index % 4 == 0:
			geometry.box(center+radial*75, Vector3(62, 105, 72), 0, Vector3(0,0,angle))
			geometry.tube(center+radial*85, center+radial*155, 8.0, 2)
	geometry.finish(parent, "ShatteredDefenses", location, rotation, palette())


static func captured_ring(parent: Node3D, location: Vector3, radius: float) -> void:
	# Keep the long span on the left limb and the breach behind the extractors.
	const STEP := TAU / 40.0
	var deck := Geometry.new()
	var span := 2.0 * radius * tan(STEP * 0.5)
	for index in range(11, 37):
		if index in [16, 17, 30, 31, 32]:
			continue
		var angle := index * STEP
		var radial := Vector3(cos(angle), sin(angle), 0)
		var center := radial * radius
		var rotation := Vector3(0, 0, angle)
		# Continuous edge girders show through the gaps between armored bays.
		for offset: float in [-50, 50]:
			var edge := radius + offset
			deck.tube(radial.rotated(Vector3.BACK, -STEP * 0.5) * edge + Vector3.BACK * 32,
				radial.rotated(Vector3.BACK, STEP * 0.5) * edge + Vector3.BACK * 32, 16, 1)
		deck.box(center, Vector3(102, span * 0.94, 94), 0, rotation)
		deck.box(center + Vector3.BACK * 50, Vector3(78, span * 0.84, 16), 1, rotation)
		deck.box(center + Vector3.BACK * 60, Vector3(22, span * 0.86, 8), 2, rotation)
		if index % 3 == 0:
			deck.box(center, Vector3(160, 62, 148), 0, rotation)
			deck.box(center + Vector3.BACK * 75, Vector3(86, 14, 6), 3, rotation)
	var materials := palette()
	var plating := materials[1] as StandardMaterial3D
	plating.albedo_color = Color("dbcbb2")
	plating.metallic = 0.22
	var ring := deck.finish(parent, "CapturedHumanRing", location, Vector3(-0.18, 0.12, -0.30), materials)

	# A stepped alien saddle grips the outside rail and folds over two human bays.
	var clamp_geometry := Geometry.new()
	clamp_geometry.box(Vector3(92, 0, 0), Vector3(120, 394, 172), 2)
	clamp_geometry.box(Vector3(162, -76, 12), Vector3(156, 226, 190), 0, Vector3(0, 0, -0.22))
	for jaw in range(3):
		var y := (jaw - 1) * 142.0
		var reach := 248.0 - jaw * 39.0
		var tip := Vector3(146 - reach, y, 98)
		clamp_geometry.box(Vector3(146 - reach * 0.5, y, 98), Vector3(reach, 108, 76), 0)
		clamp_geometry.box(tip, Vector3(62, 84, 104), 1, Vector3(0, -0.35, 0))
		clamp_geometry.box(tip + Vector3(-18, 0, 50), Vector3(15, 54, 8), 3, Vector3(0, -0.35, 0))
	var clamp_materials := palette(true)
	var jaws := clamp_materials[1] as StandardMaterial3D
	jaws.albedo_color = Color("74adaf")
	var mount := 19.0 * STEP
	var clamp_node := clamp_geometry.finish(ring, "OccupationClamp", Vector3(cos(mount), sin(mount), 0) * radius,
		Vector3(0, 0, mount), clamp_materials)
	clamp_node.scale = Vector3.ONE * 1.28


static func orbital_debris(parent: Node3D, location: Vector3, radius: float) -> void:
	var geometry := Geometry.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 18397
	# Each breakup specifies a center angle, angular spread and fragment count.
	for arc: Vector3 in [Vector3(-1.48, 0.57, 94), Vector3(-0.49, 0.46, 70),
			Vector3(0.57, 0.61, 110), Vector3(2.6, 0.48, 76), Vector3(3.76, 0.63, 107)]:
		for index in range(int(arc.z)):
			var drift := clampf(rng.randfn(0.0, 0.4), -1.0, 1.0)
			var angle := arc.x + arc.y * drift
			var spread := lerpf(105.0, 52.0, absf(drift))
			var orbit := radius + clampf(rng.randfn(0.0, spread * 0.55), -spread, spread)
			var height := clampf(rng.randfn(0.0, spread * 0.7), -spread * 1.8, spread * 1.8)
			var point := Vector3(cos(angle) * orbit, sin(angle) * orbit, height)
			var size := lerpf(4.0, 48.0, pow(rng.randf(), 2.8))
			var spin := Vector3(rng.randf_range(-PI, PI), rng.randf_range(-PI, PI), rng.randf_range(-PI, PI))
			if index < 3:
				# Broken deck sections retain a girder or machinery core.
				var span := rng.randf_range(48.0, 91.0)
				var basis := Basis.from_euler(spin)
				geometry.box(point, Vector3(span, 12, 31), 0, spin)
				geometry.box(point + basis * Vector3(-span * 0.18, 8, 2), Vector3(span * 0.38, 17, 26), 2, spin)
				geometry.tube(point + basis * Vector3(-span * 0.58, -7, 9),
					point + basis * Vector3(span * 0.42, -7, 9), 3.4, 1)
			else:
				var finish := 2 if size < 12.0 else rng.randi_range(0, 2)
				geometry.box(point, Vector3(size, size * rng.randf_range(0.2, 0.58),
					size * rng.randf_range(0.35, 0.92)), finish, spin)
	geometry.finish(parent, "OrbitalDebris", location, Vector3(0.18, -0.18, -0.35), palette())


static func human_relay(parent: Node3D, location: Vector3, scale_factor: float) -> void:
	var geometry := Geometry.new()
	geometry.box(Vector3.ZERO, Vector3(100, 45, 140), 0)
	for side: float in [-1, 1]:
		geometry.tube(Vector3(side*35,0,0), Vector3(side*35,270,-35), 7, 1)
		for step in range(5):
			geometry.tube(Vector3(-35,step*48,0), Vector3(35,(step+1)*48,-12), 3, 1)
		geometry.box(Vector3(side*140,90,20), Vector3(155, 8, 100), 2, Vector3(0.1,0,side*0.2))
		for panel in range(7):
			geometry.box(Vector3(side*(75+panel*20),96,20), Vector3(12, 2, 92), 0)
	geometry.tube(Vector3(0,80,0), Vector3(0,330,-30), 5, 2)
	for index in range(12):
		var angle := float(index)*TAU/12.0
		geometry.tube(Vector3(0,200,-40), Vector3(cos(angle)*65,200+sin(angle)*65,-5), 3, 1)
	geometry.box(Vector3(25,15,73), Vector3(30,18,3), 2)
	var node := geometry.finish(parent, "AbandonedReceiver", location, Vector3(0.1,0.1,-0.16), palette())
	node.scale = Vector3.ONE*scale_factor


static func alien_collar(parent: Node3D, location: Vector3, radius: float, rotation: Vector3, label: String = "AlienCollector") -> Node3D:
	var geometry := Geometry.new()
	# An open processing throat joins the articulated claws into one machine.
	for segment in range(24):
		var angle := float(segment)*TAU/24.0
		var point := Vector3(cos(angle),sin(angle),0)*radius*0.34
		geometry.box(point,Vector3(radius*0.1,radius*0.055,radius*0.22),2,Vector3(0,0,angle+PI/2))
		geometry.box(point+Vector3(0,0,radius*0.115),Vector3(radius*0.075,radius*0.012,radius*0.01),3,Vector3(0,0,angle+PI/2))
	for claw in range(3):
		var start_angle := float(claw)*TAU/3.0
		for segment in range(10):
			var angle := start_angle+float(segment)*0.115
			var next := angle+0.1
			var reach := radius*(1.0-float(segment)*0.026)
			var point := Vector3(cos(angle)*reach,sin(angle)*reach,-float(segment)*radius*0.018)
			var finish := Vector3(cos(next)*reach,sin(next)*reach,-float(segment+1)*radius*0.018)
			geometry.box(point, Vector3(radius*0.19,radius*0.14,radius*0.18), 0, Vector3(0.12,0,angle+PI/2))
			geometry.tube(point+Vector3(0,0,radius*0.085), finish+Vector3(0,0,radius*0.085), radius*0.009, 3)
			geometry.box(point*1.1, Vector3(radius*0.06,radius*0.07,radius*0.2), 1, Vector3(0,0,angle+PI/2))
			# Recessed ribs, layered armor and fine seams keep the claws legible in silhouette.
			geometry.box(point+Vector3(0,0,radius*0.11), Vector3(radius*0.15,radius*0.065,radius*0.025), 2, Vector3(0.12,0,angle+PI/2))
			geometry.box(point+Vector3(0,0,radius*0.128), Vector3(radius*0.105,radius*0.012,radius*0.008), 3, Vector3(0,0,angle+PI/2))
		var angle := start_angle
		geometry.tube(Vector3(cos(angle),sin(angle),0)*radius, Vector3(cos(angle),sin(angle),0)*radius*0.34, radius*0.045, 2)
		geometry.box(Vector3(cos(angle),sin(angle),0)*radius*1.22, Vector3(radius*0.28,radius*0.38,radius*0.4), 0, Vector3(0.15,0,angle))
	return geometry.finish(parent, label, location, rotation, palette(true))


static func planet_collectors(parent: Node3D, center: Vector3, radius: float, count: int,
		viewpoint := Vector3.ZERO, distance_scale := 1.0) -> void:
	var target := center+Vector3(-0.12,0.08,1.0).normalized()*radius
	# Stagger the claws around the extraction site. Allow three nominal radii
	# between adjacent centers for the end caps and some clearance.
	var scale_factor := 0.82 if count > 2 else 1.0
	var largest := (340 + (count - 1) * 45) * scale_factor
	var orbit := largest * 1.52 / sin(PI / count) if count > 1 else 0.0
	for index in range(count):
		var angle := 2.7 + index * TAU / count
		var location := center + Vector3(-380, -280 if count == 1 else -100, radius + 330)
		location += Vector3(cos(angle), sin(angle), 0) * orbit
		location = viewpoint.lerp(location, distance_scale)
		var size := (340 + index * 45) * scale_factor * distance_scale
		var collector := alien_collar(parent, location, size, Vector3(0.15,-0.1,index*0.45))
		collector.set_meta("extraction_target", target)
		var geometry := Geometry.new()
		geometry.tube(location, target, 4.0, 3)
		for step in range(8):
			var point := target.lerp(location, (float(step)+0.5)/8.0)
			geometry.ball(point+Vector3(sin(float(step)*1.7)*6,cos(float(step))*6,0), 4.5, 3)
		var materials := palette(true)
		var stream := ShaderMaterial.new()
		stream.shader = preload("res://shaders/mining_stream.gdshader")
		materials[3] = stream
		geometry.finish(parent, "ExtractionStream%d" % index, Vector3.ZERO, Vector3.ZERO, materials)
		cargo_pods(parent, location+Vector3(300,100,240)*distance_scale, index+3, distance_scale)


static func salvage_rig(parent: Node3D, location: Vector3) -> void:
	alien_collar(parent, location, 230, Vector3(0.4,0.6,0.3), "AlienSalvageRig")
	var geometry := Geometry.new()
	for side: float in [-1,1]:
		var base := Vector3(side*170,60,0)
		var elbow := Vector3(side*270,200,90)
		var claw := Vector3(side*110,190,240)
		geometry.tube(base,elbow,14,0)
		geometry.tube(elbow,claw,10,1)
		geometry.ball(elbow,22,2)
		geometry.tube(elbow+Vector3(0,0,14),claw+Vector3(0,0,14),2,3)
		geometry.box(claw,Vector3(90,12,140),1,Vector3(0.3,side*0.5,0.2))
		for finger: float in [-1,1]:
			geometry.tube(claw+Vector3(finger*45,0,0),claw+Vector3(finger*26,-60,15),6,0)
	geometry.finish(parent,"SalvageArms",location,Vector3.ZERO,palette(true))
	cargo_pods(parent,location+Vector3(-480,140,0),7)


static func alien_relay(parent: Node3D, location: Vector3, scale_factor: float = 1.0) -> void:
	var relay := alien_collar(parent, location, 420, Vector3(-0.1,0.3,0.15), "AlienRelay")
	relay.scale = Vector3.ONE*scale_factor
	var geometry := Geometry.new()
	for side: float in [-1,1]:
		for step in range(7):
			geometry.box(Vector3(side*(300-step*14),step*70-170,-80),Vector3(52+step*3,80,90),0,Vector3(0,0,side*0.18))
			geometry.box(Vector3(side*(300-step*14)-8,step*70-170,-32),Vector3(4,55,2),3,Vector3(0,0,side*0.18))
	geometry.finish(relay,"SensorPylons",Vector3.ZERO,Vector3.ZERO,palette(true))
	cargo_pods(parent,location+Vector3(450,-250,150),11)


static func cargo_pods(parent: Node3D, location: Vector3, seed_value: int, distance_scale := 1.0) -> void:
	var geometry := Geometry.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for index in range(6):
		var point := Vector3(index*62,rng.randf_range(-25,25),index*35)
		geometry.box(point,Vector3(18,12,32),0,Vector3(0.2,0.3,0.1))
		geometry.box(point+Vector3(0,0,17),Vector3(10,4,2),3)
	var transport := geometry.finish(parent,"OreTransport",location,Vector3.ZERO,palette(true))
	transport.scale = Vector3.ONE * distance_scale


static func derelict(parent: Node3D, location: Vector3, rotation: Vector3, scale_factor: float) -> void:
	landmark(parent, "res://assets/sector/derelict.glb", "DerelictFreighter", location, rotation, scale_factor)


static func landmark(parent: Node3D, model: String, label: String, location: Vector3,
		rotation: Vector3, scale_factor: float = 1.0) -> void:
	var instance := (load(model) as PackedScene).instantiate() as Node3D
	instance.name = label
	instance.position = location
	instance.rotation = rotation
	instance.scale = Vector3.ONE * scale_factor
	for part: MeshInstance3D in instance.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mesh := part.mesh as ArrayMesh
		for index in mesh.get_surface_count():
			if (mesh.surface_get_format(index) & Mesh.ARRAY_FORMAT_COLOR) == 0:
				continue
			var finish := part.get_active_material(index) as StandardMaterial3D
			finish.vertex_color_use_as_albedo = true
			finish.vertex_color_is_srgb = false
			if label == "DerelictFreighter":
				finish.albedo_color = Color("e0e5eb")
				finish.albedo_texture = load("res://assets/sector/freighter-panel-albedo.png")
				finish.uv1_triplanar = true
				finish.uv1_scale = Vector3.ONE * 0.054
				finish.metallic = 0.30
				finish.roughness = 0.74
			elif label == "SupplyStaging":
				finish.albedo_texture = load("res://assets/sector/gantry-panel-albedo.png")
				finish.roughness_texture = load("res://assets/sector/gantry-roughness.png")
				finish.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				finish.uv1_triplanar = true
				finish.uv1_scale = Vector3.ONE * 0.014
				finish.metallic = 0.28
				finish.roughness = 1.0
	SectorVisuals.configure_texture_filtering(instance)
	parent.add_child(instance, true)


static func reconstruction(parent: Node3D) -> void:
	landmark(parent, "res://assets/sector/outpost-supply-stage.glb", "SupplyStaging",
		Vector3(1250, -220, -1100), Vector3(0, -0.5, 0))


## Orbit the entire batch around its map origin. Keep the instance buffers static.
class BeltLayer:
	extends MultiMeshInstance3D

	var settings: GameSettings
	var angular_speed: float

	func _process(delta: float) -> void:
		if is_visible_in_tree() and not (settings and settings.reduce_motion):
			rotation.y += angular_speed * delta


static func asteroid_belt(parent: Node3D, map: int, settings: GameSettings = null) -> void:
	const INNER_RADIUS := 1950.0
	const OUTER_RADIUS := 2600.0
	const ORBIT_SPEEDS := [0.0032, 0.0018, 0.0008]
	# Compact boulders, split slabs and long shards, in mesh-local axes.
	const PROFILES := [Vector3.ONE, Vector3(1.22, 0.54, 1.08), Vector3(1.45, 0.79, 0.62)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 4671+map*41
	var desktop := not OS.has_feature("web")
	for variant in range(3):
		var surface := SectorVisuals.asteroid_surface(map, variant)
		surface.ao_enabled = false
		# Keep the mineral colours, but soften glints on the distant low-detail meshes.
		surface.normal_scale = 0.74 if desktop else 1.12
		if desktop:
			surface.metallic_specular *= 0.70
		surface.uv1_scale = Vector3.ONE * 0.8
		surface.vertex_color_use_as_albedo = true
		if not belt_meshes.has(variant):
			var source := (load("res://assets/sector/asteroid-belt-%d.glb" % variant) as PackedScene).instantiate()
			belt_meshes[variant] = (source.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D).mesh
			source.free()
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.use_colors = true
		# Outpost 01 carries the basalt of its hunting lane out to the horizon.
		instances.use_custom_data = map == 0
		instances.mesh = HuntingLane.belt_mesh(variant) if map == 0 else belt_meshes[variant]
		instances.instance_count = 160
		for index in range(instances.instance_count):
			var angle := rng.randf_range(0,TAU)
			# Overlap neighbouring orbits so there are no hard seams between layers.
			var depth := 0.30 * variant + 0.40 * rng.randf()
			var distance := lerpf(INNER_RADIUS, OUTER_RADIUS, depth)
			var location := Vector3(cos(angle)*distance,rng.randf_range(-640,-220)+sin(angle*2.0)*140.0,sin(angle)*distance)
			var size_roll := rng.randf()
			var radius := lerpf(5.5, 65.0, size_roll * size_roll)
			if index % 23 == 0:
				radius = lerpf(90.0, 138.0, size_roll)
			# Reuse the original three orientation draws without shifting later rocks.
			var angles := Vector3(asin(rng.randf() * 2.0 - 1.0), rng.randf() * TAU, rng.randf() * TAU)
			var profile: Vector3 = PROFILES[(index + variant) % PROFILES.size()]
			var basis := Basis.from_euler(angles) * Basis.from_scale(profile * radius * lerpf(1.0, 0.72, depth))
			instances.set_instance_transform(index,Transform3D(basis,location))
			var shade := lerpf(0.39, 1.0, rng.randf())
			# Bake the radial falloff into the existing batch, with no per-frame updates.
			if desktop:
				shade *= lerpf(0.89, 0.49, depth)
			instances.set_instance_color(index, Color(shade, shade, shade))
			if map == 0:
				instances.set_instance_custom_data(index, Color(shade, 0, 0))
		var belt := BeltLayer.new()
		belt.settings = settings
		belt.angular_speed = ORBIT_SPEEDS[variant]
		belt.name = "AsteroidBelt%d" % variant
		belt.multimesh = instances
		belt.material_override = HuntingLane.rubble(true) if map == 0 else surface
		belt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(belt)


## A split ridge with two unequal fracture faces. The small dust card shares
## the surface and draws behind the rock. Only the largest pieces use it.
static func mineral_slab() -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_smooth_group(-1)
	for corner: Vector2 in [Vector2.ZERO, Vector2.DOWN, Vector2.RIGHT,
			Vector2.RIGHT, Vector2.DOWN, Vector2.ONE]:
		mesh.set_uv(corner)
		mesh.add_vertex(Vector3(corner.x - 0.5, corner.y - 0.5, 0))
	# Clockwise from the broad end, with a broken tip at the right.
	var rim := PackedVector3Array([
		Vector3(-0.49, 0.16, 0.02), Vector3(-0.26, 0.48, 0.05),
		Vector3(0.32, 0.32, 0.14), Vector3(0.51, 0.04, -0.02),
		Vector3(0.24, -0.39, 0.03), Vector3(-0.35, -0.43, -0.06),
	])
	mesh.set_uv(Vector2(-1, -1))
	for i in rim.size():
		var a := rim[i]
		var b := rim[(i + 1) % rim.size()]
		var c := a * 0.74 + Vector3(-0.05, 0.05, -0.31)
		var d := b * 0.74 + Vector3(-0.05, 0.05, -0.31)
		for point: Vector3 in [a, b, Vector3(-0.14, 0.09, 0.36),
				a, c, b, b, c, d, d, c, Vector3(0.03, -0.08, -0.46)]:
			mesh.add_vertex(point)
	mesh.generate_normals()
	return mesh.commit()


static func mineral_center(map: int, group: int) -> Vector3:
	# R3 low-discrepancy sequence keeps long traversals clear of large voids.
	const STEP := Vector3(0.8191725, 0.6710436, 0.5497005)
	return (STEP * (group + map * GRIT_GROUPS + 0.5) + Vector3.ONE * 0.5).posmod(1.0)


## Static map-local debris. Only translation through the sector reveals depth.
static func mineral_grit(parent: Node3D, map: int, sun_direction: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7381 + map * 113
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = mineral_slab()
	instances.instance_count = GRIT_GROUPS * 3
	var wrap_basis := Basis.from_euler(GRIT_TILT)
	for group in GRIT_GROUPS:
		var center := mineral_center(map, group)
		var tilt := Vector3(rng.randf_range(-0.9, 0.9), rng.randf() * TAU, rng.randf_range(-0.8, 0.8))
		var direction := Basis.from_euler(tilt)
		var trail := wrap_basis.transposed() * direction
		var width := rng.randf_range(4.6, 7.8) * (1.0 if map in [1, 2] else 0.74)
		for member in 3:
			var spread := Vector3(rng.randf_range(1.3, 2.0), rng.randfn() * 0.44, rng.randfn() * 0.7)
			var offset := trail * spread * width * member
			var anchor := (center + offset / GRIT_SPAN).posmod(1.0)
			var size := width * pow(0.48, member)
			var axes := direction.rotated(Vector3.UP, rng.randfn() * 0.45 * member)
			var shape := Vector3(1, rng.randf_range(0.39, 0.78), rng.randf_range(0.32, 0.64))
			var index := group * 3 + member
			instances.set_instance_transform(index, Transform3D(axes.scaled_local(shape * size), Vector3.ZERO))
			instances.set_instance_custom_data(index, Color(anchor.x, anchor.y, anchor.z, rng.randf()))
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://shaders/mineral_grit.gdshader")
	surface.set_shader_parameter("span", GRIT_SPAN)
	surface.set_shader_parameter("wrap_basis", wrap_basis)
	surface.set_shader_parameter("stone", load(HuntingLane.ART + "basalt-albedo.webp") if map == 0 else load("res://assets/sector/rock-albedo.png"))
	surface.set_shader_parameter("sun_direction", sun_direction)
	surface.set_shader_parameter("mineral", HuntingLane.GRIT if map == 0 else ROCK_TINTS[map])
	surface.set_shader_parameter("close_chips", map in [1, 2])
	if ArenaScenery.SCATTER.has(map):
		surface.set_shader_parameter("scatter", ArenaScenery.SCATTER[map])
	surface.set_shader_parameter("station_radius", Sector.PROTECTION_RADIUS if map == 0 else 0.0)
	surface.set_shader_parameter("station_position", Sector.STATION_POSITION)
	var grit := MultiMeshInstance3D.new()
	grit.name = "MineralGrit"
	# The shader wraps fragments in world space, independently of the distant belt.
	grit.scale = Vector3.ONE / parent.scale.x
	grit.multimesh = instances
	grit.material_override = surface
	grit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var extent := Vector3.ONE * (Sector.MAP_RADIUS + GRIT_SPAN)
	grit.custom_aabb = AABB(-extent, extent * 2.0)
	parent.add_child(grit)


## Loose material along the traffic lanes. Anchors are fixed in the sector,
## so closing speed, braking, reverse and sideways passes all come from flight.
class GateDebris extends MultiMeshInstance3D:
	var settings: GameSettings
	var turn := 0.0

	func _process(delta: float) -> void:
		if is_visible_in_tree() and not (settings and settings.reduce_motion):
			turn += delta
			(material_override as ShaderMaterial).set_shader_parameter("turn", turn)


static func lane_fragments(map: int, close: bool) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 1113 * map + int(close)
	for gate: Vector3 in SectorMaps.GATES[map].values():
		var inward := -gate.normalized()
		var right := inward.cross(Vector3.UP).normalized()
		var up := right.cross(inward)
		var along := 40.0 if close else 110.0
		while along < gate.length() + 60.0:
			# Stagger the fragments above and below the horizon, keeping
			# the receiver, torn drive and central gate approach in view.
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var lift := rng.randf_range(0.26, 0.76) * (-1.0 if rng.randf() < 0.5 else 1.0)
			var offset := rng.randf_range(19, 34) if close else rng.randf_range(62, 107)
			var point := gate + inward * along + (right * side + up * lift) * offset
			var size := rng.randf_range(3.0, 5.2) if close else rng.randf_range(9.0, 16.0)
			var profile := Vector3(1.0, rng.randf_range(0.5, 1.1), rng.randf_range(0.65, 1.4))
			var tilt := Vector3(rng.randf_range(-1, 1), rng.randf() * TAU, rng.randf() * TAU)
			result.append(Transform3D(Basis.from_euler(tilt).scaled_local(profile * size), point))
			along += rng.randf_range(14, 32) if close else rng.randf_range(40, 77)
	return result


## Each piece has a raised spine and a plane of freshly exposed material.
## UV.y carries the mix of bare metal/mineral and weathered outer skin.
static func splinter(mesh: SurfaceTool, center: Vector3, size: Vector3, cut: float, color: float) -> void:
	var rim := PackedVector3Array([
		Vector3(-0.5, 0.5, 0), Vector3(0.5 - cut, 0.42, 0.1),
		Vector3(0.5, -0.5, 0), Vector3(-0.5 + cut * 0.4, -0.36, -0.08),
	])
	for i in rim.size():
		var a := rim[i]
		var b := rim[(i + 1) % rim.size()]
		mesh.set_uv(Vector2(-1, 1.0 if i == 0 else color))
		for p: Vector3 in [a, b, Vector3(-0.18, 0.16, 0.5), b, a, Vector3(0.22, -0.11, -0.5)]:
			mesh.add_vertex(center + p * size)


static func broken_cluster(map: int, close: bool) -> ArrayMesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_smooth_group(-1)
	if close:
		# A dark central crag and the bright stratum flaking away from it.
		splinter(mesh, Vector3.ZERO, Vector3(1, 0.73, 0.92), 0.23, 0.08)
		splinter(mesh, Vector3(-0.18, 0.3, 0.14), Vector3(0.68, 0.29, 0.57), 0.31, 0.42)
		splinter(mesh, Vector3(0.16, -0.46, 0), Vector3(0.77, 0.19, 0.41), 0.18, 0.62)
		splinter(mesh, Vector3(0.32, -0.62, 0.01), Vector3(0.42, 0.07, 0.18), 0.42, 0.88)
	elif map == 1:
		# The desert planet's ring sheds thin, delaminated mineral sheets.
		splinter(mesh, Vector3(-0.2, 0.22, 0.04), Vector3(0.82, 0.15, 0.48), 0.39, 0.74)
		splinter(mesh, Vector3.ZERO, Vector3(1.34, 0.22, 0.56), 0.21, 0.52)
		splinter(mesh, Vector3(-0.06, -0.15, 0.04), Vector3(1.12, 0.11, 0.47), 0.33, 0.13)
		splinter(mesh, Vector3(-0.15, -0.27, -0.03), Vector3(0.81, 0.19, 0.4), 0.12, 0.61)
	else:
		# Two rails protrude from a sheared, ribbed carrier panel.
		splinter(mesh, Vector3(-0.12, 0, 0), Vector3(0.65, 0.51, 0.15), 0.32, 0.08)
		splinter(mesh, Vector3(0.08, 0.2, 0), Vector3(1.1, 0.09, 0.14), 0.07, 0.72)
		splinter(mesh, Vector3(-0.04, -0.19, 0), Vector3(0.95, 0.1, 0.11), 0.02, 0.48)
		for rib in 3:
			splinter(mesh, Vector3(-0.33 + rib * 0.13, 0, 0), Vector3(0.065, 0.5, 0.24), 0.15, 0.76)
	splinter(mesh, Vector3(0.76, -0.32, 0.21), Vector3(0.23, 0.12, 0.16), 0.22, 0.57)
	splinter(mesh, Vector3(1.07, -0.38, 0.28), Vector3(0.11, 0.14, 0.07), 0.37, 0.38)
	mesh.generate_normals()
	return mesh.commit()


static func gate_debris(parent: Node3D, map: int, settings: GameSettings) -> void:
	var grit := parent.get_node("MineralGrit") as MultiMeshInstance3D
	for close: bool in [true, false]:
		var parts := lane_fragments(map, close)
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.use_custom_data = true
		instances.mesh = broken_cluster(map, close)
		instances.instance_count = parts.size()
		for i in parts.size():
			instances.set_instance_transform(i, parts[i])
			instances.set_instance_custom_data(i, Color(0, 0, 0, fposmod(i * 0.618, 1.0)))
		var layer := GateDebris.new()
		layer.scale = grit.scale
		layer.settings = settings
		layer.name = "SplitCrags" if close else "StrippedDebris"
		layer.multimesh = instances
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Use the grit pipeline already drawn at Outpost 01.
		var surface := grit.material_override.duplicate() as ShaderMaterial
		surface.set_shader_parameter("pass_band", Vector4(12, 21, 54, 80) if close else Vector4(38, 66, 157, 241))
		surface.set_shader_parameter("close_chips", close)
		layer.material_override = surface
		layer.extra_cull_margin = 24.0
		parent.add_child(layer)


## Warm the same solid MultiMesh surfaces behind the menu. The probe's
## pivot is on the sightline so the vertex shader collapses it.
static func works_probe() -> Node3D:
	var probe := BrokenWorks.new()
	probe.part(BrokenWorks.STONE, Vector3.ZERO, Vector3.ONE, BrokenWorks.ORE)
	probe.part(BrokenWorks.PANEL, Vector3.ZERO, Vector3.ONE, BrokenWorks.ARMOR)
	probe.pipe(Vector3.DOWN, Vector3.UP, 0.1, BrokenWorks.STEEL)
	probe.finish(1)
	# Patrol and Salvage now compile different pipelines. Reuse one
	# of the three probe batches for the translucent salvage finish.
	probe.get_node("Conduit").material_override = BrokenWorks.make_material(2)
	return probe


## Fixed sites along the cut. Local +X points away from the flight lane,
## +Y follows the cutting face and +Z leads back towards the gate.
class BrokenWorks extends Node3D:
	enum { STONE, PANEL, PIPE }
	enum { ORE, VEIN, SILICA, FRAME, STEEL, ARMOR, OCHRE, LAMP }
	var flight: Sector
	var material: ShaderMaterial
	var frame := Transform3D.IDENTITY
	var poses := [[], [], []]
	var details := [[], [], []]
	var focus := Vector4.ZERO

	func _process(_delta: float) -> void:
		if not flight or not is_visible_in_tree():
			return
		var aim := Vector4.ZERO
		if is_instance_valid(flight.target):
			var p := flight.target.global_position
			aim = Vector4(p.x, p.y, p.z, 1)
		if aim != focus:
			focus = aim
			material.set_shader_parameter("target", aim)

	func part(shape: int, point: Vector3, size: Vector3, finish_id: int, tilt := Basis.IDENTITY) -> void:
		var delta := frame.basis * point
		poses[shape].append(Transform3D(frame.basis * tilt.scaled_local(size), frame.origin + delta))
		details[shape].append(Color(-delta.x, -delta.y, -delta.z, finish_id))

	func pipe(start: Vector3, end: Vector3, radius: float, finish_id: int) -> void:
		var axis := end - start
		part(PIPE, (start + end) * 0.5, Vector3(radius, axis.length(), radius), finish_id,
			Basis(Quaternion(Vector3.UP, axis.normalized())))

	static func make_material(map: int) -> ShaderMaterial:
		var surface := ShaderMaterial.new()
		if map == 1:
			surface.shader = preload("res://shaders/patrol_cut.gdshader")
			surface.set_shader_parameter("stone_normal", load("res://assets/sector/rock-normal.png"))
			surface.set_shader_parameter("stone_orm", load("res://assets/sector/rock-orm.png"))
		else:
			surface.shader = preload("res://shaders/broken_works.gdshader")
			surface.set_shader_parameter("sun_direction", Basis.from_euler(SectorBackdrop.sun_rotation(map) * PI / 180.0).z)
		surface.set_shader_parameter("stone", load("res://assets/sector/rock-albedo.png"))
		surface.set_shader_parameter("plate", load("res://assets/sector/gantry-panel-albedo.png"))
		surface.set_shader_parameter("mineral", Color("6c6260") if map == 1 else SectorBackdrop.ROCK_TINTS[map])
		surface.set_shader_parameter("running_light", Color("50e2de") if map == 1 else Color("ffa14c"))
		return surface

	func finish(map: int) -> void:
		material = make_material(map)
		for shape in 3:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_custom_data = true
			if shape == STONE and map == 1:
				var cut := (load("res://assets/sector/patrol-strata.glb") as PackedScene).instantiate()
				batch.mesh = (cut.get_child(0) as MeshInstance3D).mesh
				cut.free()
			elif shape == STONE:
				batch.mesh = SectorBackdrop.belt_meshes[0]
			else:
				var source := Geometry.panel if shape == PANEL else Geometry.cylinder
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source.arrays)
				batch.mesh = mesh
			batch.instance_count = poses[shape].size()
			for i in batch.instance_count:
				batch.set_instance_transform(i, poses[shape][i])
				batch.set_instance_custom_data(i, details[shape][i])
			var layer := MultiMeshInstance3D.new()
			layer.name = ["Ore", "Plating", "Conduit"][shape]
			layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			layer.multimesh = batch
			layer.material_override = material
			add_child(layer)
		poses.clear()
		details.clear()

	func populate(map: int) -> void:
		var gate := SectorMaps.gate_point(map, map - 1)
		var lane := Basis.looking_at(-gate)
		# The works change banks across the broken seam. Leave sightlines to
		# the receiver, drive bells and planets between the cuts.
		var sites := [
			Vector3(49, -30, -101), Vector3(-78, 35, -209),
			Vector3(-37, -23, -248), Vector3(61, -12, -363),
			Vector3(-49, 17, -446), Vector3(40, -26, -502),
			Vector3(-80, -23, -636), Vector3(43, 13, -664),
			Vector3(-49, -26, -750), Vector3(69, -11, -860),
		]
		if map == 1:
			# Split the near silhouettes from the working wheel and keep the
			# return gate visible below the long upper splinter on the bank.
			sites[1] = Vector3(-67, 35, -209)
			sites[4] = Vector3(-42, 43, -446)
			sites[6] = Vector3(-80, -38, -636)
		if map == 2:
			# The carrier's drive has travelled further downrange than its
			# broken cooling vanes. Pass beneath the first, above the second.
			sites[2] = Vector3(43, 19, -265)
			sites[4] = Vector3(-56, -13, -464)
			sites[5] = Vector3(53, 26, -532)
			sites[6] = Vector3(-73, 21, -613)
			sites[8] = Vector3(-54, -22, -771)
		for i in sites.size():
			var site: Vector3 = sites[i]
			var roll := atan2(site.y, site.x)
			var tilt := Basis.from_euler(Vector3(0.42 * sin(i * 2.2), 0.16 * cos(i * 1.7), 0.0))
			if map == 2 and i in [2, 6, 8]:
				tilt = Basis.from_euler(Vector3(0.3, 0.5 if i != 6 else -0.64, 0.0))
			frame = Transform3D(lane * Basis(Vector3.BACK, roll) * tilt, gate + lane * site)
			if map == 1:
				quarry(i)
			else:
				wreck(i)

	# Basalt ridges split at a lighter seam. Tilt the individual strata,
	# leaving shelves for the cutter and the teeth biting into the vein.
	func quarry(i: int) -> void:
		var tilt := Basis(Vector3.RIGHT, i * 0.73)
		if i in [1, 4, 7]:
			# Two split needles, leaning away from an exposed quartz face.
			var lean := -0.22 if i == 4 else 0.21
			var ridge := Basis(Vector3.BACK, lean)
			var height := 20.0 if i == 7 else 34.0
			part(STONE, Vector3(6, 0, -6), Vector3(10, height, 12), ORE, ridge)
			part(STONE, Vector3(0, 4, -2), Vector3(3, height * 0.85, 9), SILICA, ridge)
			part(STONE, Vector3(1, -9, 12), Vector3(7, height * 0.65, 9), VEIN, Basis(Vector3.BACK, -lean))
			for j in 3:
				part(STONE, Vector3(3, -18 - 6 * j, 16 + 4 * j), Vector3(6, 3, 4) * (1.0 - j * 0.3), ORE, tilt)
			return
		if i in [2, 5, 9]:
			# Spalled shelves peel back along the seam, edge-on to the lane.
			for j in 5:
				var size := Vector3(10 + 3 * sin(j), 3 + j, 26 - j * 3)
				var shelf := Basis(Vector3.RIGHT, (j - 2) * 0.16 + (0.6 if i == 9 else -0.24))
				part(STONE, Vector3(j * 2, 12 - j * 7, j * 5), size, SILICA if j == 1 else ORE, shelf)
			return
		part(STONE, Vector3(7, 0, -4), Vector3(19, 26 + 7 * cos(i), 22), ORE, tilt)
		part(STONE, Vector3(-2, -11, 6), Vector3(14, 14, 24), VEIN, Basis(Vector3.UP, -0.22))
		part(STONE, Vector3(-3, -6, 5), Vector3(15, 3, 25), SILICA, Basis(Vector3.BACK, 0.24))
		for j in 4:
			var flake := Vector3(6 * sin(i + j), 16 + j * 6, 12 * cos(j + i))
			part(STONE, flake, Vector3(10, 9, 15) * (1.0 - j * 0.23), j % 3, tilt)
		if i == 6:
			# A stranded bucket wheel. Empty sockets leave the lower arc open.
			var axle := Vector3(-22, 6, 11)
			pipe(axle + Vector3.FORWARD * 23, axle + Vector3.BACK * 4, 3.5, FRAME)
			for anchor: Vector3 in [Vector3(4, -9, 2), Vector3(2, 15, 1)]:
				pipe(axle, anchor, 2.4, OCHRE)
				pipe(axle.lerp(anchor, 0.46), axle.lerp(anchor, 0.58), 2.95, FRAME)
			for j in 12:
				var spoke := Basis(Vector3.BACK, j * TAU / 12)
				var tip := axle + spoke.x * 17
				pipe(axle, tip, 0.84, STEEL)
				part(PANEL, tip, Vector3(2, 10, 4), FRAME, spoke)
				if j < 8:
					part(PANEL, tip + spoke.x * 3, Vector3(5, 6, 9), ARMOR if j % 3 else OCHRE, spoke)
			return
		if i == 8:
			# Suspended hoppers on the last span of the conveyor.
			var start := Vector3(-9, -26, 13)
			var step := Vector3(1, 11, -6)
			for side: int in [-1, 1]:
				var rail := start + Vector3(side * 4, 0, 0)
				pipe(rail, rail + step * 6, 1.1, STEEL)
			for j in 5:
				var hook := start + step * j
				part(PANEL, hook, Vector3(11, 3, 3), OCHRE)
				if j != 2:
					pipe(hook, hook + Vector3.LEFT * 7, 0.64, ARMOR)
					part(PANEL, hook + Vector3.LEFT * 8, Vector3(6, 8, 8), FRAME)
					part(PANEL, hook + Vector3.LEFT * 11, Vector3(1, 5, 6), STEEL)
					part(PANEL, hook + Vector3.LEFT * 11.6, Vector3(0.4, 1, 4), LAMP)
			return
		var count := 4 + i % 4
		# Seat the clamp teeth on a common spine pinned through the cut.
		var spine := Vector3(-11, -11, 10)
		var end := spine + Vector3(0, 5, -3) * count
		pipe(spine, end, 3.2, FRAME)
		for foot: Vector3 in [spine, end]:
			pipe(foot, foot + Vector3(17, 0, -4), 2.4, OCHRE)
			pipe(foot, foot + Vector3.LEFT * 5, 1.65, STEEL)
		# Two exposed feed lines return over the cut to a buried manifold.
		for offset: float in [0.0, 2.0]:
			var elbow := end + Vector3(2, 4 + offset, 6)
			var bend := elbow + Vector3(8, 1, 7)
			pipe(end, elbow, 0.84, FRAME)
			pipe(elbow, bend, 0.84, FRAME)
			pipe(bend, bend + Vector3(12, -9, -4), 0.84, FRAME)
			pipe(elbow.lerp(bend, 0.4), elbow.lerp(bend, 0.55), 1.1, OCHRE)
		for j in count:
			var clamp_base := Vector3(-14, -10 + 5 * j, 9 - j * 3)
			part(PANEL, clamp_base, Vector3(10, 4.3, 9), STEEL if j % 3 else OCHRE)
			part(PANEL, clamp_base + Vector3.LEFT * 5, Vector3(1.7, 3.4, 6), FRAME)
			part(PANEL, clamp_base + Vector3.LEFT * 6, Vector3(0.28, 0.7, 4.8), LAMP)
			if j > 0:
				pipe(clamp_base + Vector3(0, -5, 9), clamp_base + Vector3(0, 0, 6), 1.1, ARMOR)
		if i == 3:
			# Stripped transfer boom left above the teeth.
			var foot := Vector3(-14, 5, 4)
			for side: int in [-1, 1]:
				var rail := foot + Vector3(0, 0, side * 4)
				pipe(rail, rail + Vector3(-3, 26, 0), 0.85, OCHRE)
			for j in 4:
				var step := Vector3(-0.75, 6.5, 0)
				var far := Vector3(0, 0, 4 if j % 2 else -4)
				pipe(foot + step * j + far, foot + step * (j + 1) - far, 0.46, STEEL)
			part(PANEL, foot + Vector3(-3, 26, 0), Vector3(6, 5, 12), ARMOR)

	# Torn transverse pressure rings and longitudinal sections of the same
	# hull. Gaps expose the inner conduits against the sky as the eye passes.
	func wreck(i: int) -> void:
		if i in [2, 6, 8]:
			# Folded radiator banks still attached to a twisted coolant line.
			var reach := 22.0 if i == 2 else 32.0
			pipe(Vector3.DOWN * reach, Vector3.UP * reach, 1.9, ARMOR)
			for j in 8:
				var root := Vector3.UP * reach * (j - 3.5) * 0.25
				var fold := Basis(Vector3.UP, 0.65 * sin(i + j * 0.51))
				var span := 10.0 if j == 3 else 23.0 + 5.0 * cos(i + j)
				var tip := root + fold.z * span
				part(PANEL, root + fold.z * span * 0.5, Vector3(1.5, reach * 0.21, span), FRAME, fold)
				pipe(root + Vector3.LEFT, tip + Vector3.LEFT, 0.49, STEEL)
				part(PANEL, tip, Vector3(2, reach * 0.21, 2), OCHRE if j < 3 else ARMOR, fold)
				if j == 0 or j == 7:
					part(PANEL, tip + fold.z, Vector3(1, 3, 0.5), LAMP, fold)
			return
		if i in [4, 9]:
			# The drive throat faces the gate. Flared petals have torn away
			# on one side, exposing the feed lines and the dark inner liner.
			var throat := Vector3(2, 0, 5)
			pipe(throat, throat + Vector3.FORWARD * 27, 8.5, FRAME)
			pipe(throat, throat + Vector3.BACK * 3, 9.5, OCHRE)
			pipe(throat, throat + Vector3.BACK * 4, 7.5, FRAME)
			for j in 12:
				var radial := Basis(Vector3.BACK, j * TAU / 12 + i)
				var joint := throat + radial.x * 10
				pipe(joint, joint + Vector3.FORWARD * (15 + j), 1.25, STEEL)
				if j < 9:
					part(PANEL, joint + radial * Vector3(4, 0, 9), Vector3(2, 7, 21),
						ARMOR if j % 3 else STEEL, radial * Basis(Vector3.UP, 0.38))
					part(PANEL, joint + radial * Vector3(8, 0, 18), Vector3(3, 8, 2), FRAME, radial)
			return
		if i in [1, 3]:
			var count := 6 + i % 5
			for j in count:
				var angle := (j - count * 0.5) * 0.29
				var bend := Basis(Vector3.BACK, angle)
				var hub := Vector3.LEFT * 23 + bend.x * 26
				for side: int in [-1, 1]:
					var spar := hub + Vector3(0, 0, side * 6)
					part(PANEL, spar, Vector3(3, 8.6, 3), ARMOR if side == 1 else FRAME, bend)
				part(PANEL, hub, Vector3(2.5, 1.8, 14), STEEL, bend)
				if j > count / 2 or j == 0:
					part(PANEL, hub + bend.x * 4, Vector3(5, 7.7, 19), STEEL, bend)
					part(PANEL, hub + bend * Vector3(4, 0, 9.6), Vector3(2, 7.4, 1), OCHRE, bend)
				if j % 3 == 2:
					part(PANEL, hub + Vector3.BACK * 7.6, Vector3(0.7, 4, 0.3), LAMP, bend)
			part(STONE, Vector3(16, 23, -13), Vector3(12, 9, 11), ORE, Basis(Vector3.RIGHT, i))
			return
		var sections := 3 + i % 4
		for side: int in [-1, 1]:
			var foot := Vector3(3, side * 8, 22)
			pipe(foot, foot + Vector3(0, 0, -50), 2.3, FRAME)
			for j in sections:
				var joint := foot + Vector3.FORWARD * j * 8
				pipe(joint, joint + Vector3.FORWARD * 2.7, 2.8, ARMOR)
				pipe(joint, joint + Vector3(-10, side * 8, -3), 0.9, STEEL)
				if j != 1 and (side < 0 or i % 3 == 2):
					part(PANEL, joint + Vector3(-10, side * 4, -3), Vector3(3, 14, 7.4), STEEL)
		for j in sections:
			var keel := Vector3(3, 0, 18 - 8 * j)
			part(PANEL, keel, Vector3(12, 15, 7.6), FRAME)
			part(PANEL, keel + Vector3.LEFT * 6, Vector3(2, 10, 6.2), OCHRE if j == 0 else ARMOR)
			part(PANEL, keel + Vector3.LEFT * 7, Vector3(1, 6, 4), FRAME)
			for side: int in [-1, 1]:
				part(PANEL, keel + Vector3(-7.6, side * 1.6, 0), Vector3(0.3, 0.7, 3), LAMP)
		var end := Vector3(3, 0, -28)
		pipe(end + Vector3.DOWN * 8, end + Vector3(-8, -16, -11), 1.6, OCHRE)
		pipe(end + Vector3.UP * 8, end + Vector3(3, 12, -7), 1.4, STEEL)


static func nebula_clouds(parent: Node3D, map: int) -> void:
	# Gas wisps inside and around the flight sphere give the painted sky parallax.
	var rng := RandomNumberGenerator.new()
	rng.seed = 9203+map*67
	var theme: Dictionary = THEMES[map]
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://shaders/nebula_cloud.gdshader")
	surface.set_shader_parameter("gas_cool", theme["cool"])
	surface.set_shader_parameter("gas_light", theme["light"])
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_custom_data = true
	instances.mesh = card
	instances.instance_count = CLOUD_COUNT
	var largest := 0.0
	for index in range(CLOUD_COUNT):
		var direction := Vector3(rng.randf_range(-1,1),rng.randf_range(-0.35,0.35),rng.randf_range(-1,1)).normalized()
		var size := rng.randf_range(260,560)
		largest = maxf(largest, size)
		instances.set_instance_transform(index,Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),direction*rng.randf_range(350,1500)))
		instances.set_instance_custom_data(index,Color(rng.randf(),0,0,0))
	if map > 3:
		# A magnified card would wash over the landmark. Clear it earlier.
		surface.set_shader_parameter("clearing", Vector2(0.4, 1.1))
	var clouds := MultiMeshInstance3D.new()
	clouds.name = "NebulaClouds"
	clouds.multimesh = instances
	clouds.material_override = surface
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader billboards each card, so culling uses its full rotated extent.
	clouds.extra_cull_margin = largest
	parent.add_child(clouds)


static func wreckage_field(parent: Node3D, map: int) -> void:
	# Clustered salvage frames flank the forward view; no scenery crosses the flight sphere.
	var rng := RandomNumberGenerator.new()
	rng.seed = 8130+map*53
	for side: float in [-1.0, 1.0]:
		var geometry := Geometry.new()
		for piece in range(55):
			var point := Vector3(rng.randf_range(-260,260),rng.randf_range(-240,180),rng.randf_range(-350,350))
			var size := rng.randf_range(12,70)
			var rotation := Vector3(rng.randf()*PI,rng.randf()*PI,rng.randf()*PI)
			geometry.box(point,Vector3(size,size*0.14,size*0.45),0,rotation)
			if piece % 4 == 0:
				geometry.tube(point,point+Vector3(size*0.4,size*1.5,size*0.3),2.5,1)
				geometry.box(point+Vector3(0,size*0.2,0),Vector3(size*0.5,2,2),3,rotation)
		geometry.finish(parent,"BattlefieldDebris",Vector3(side*1800,-300,-2100),Vector3.ZERO,palette())
	if map == 0 or map > 3:
		# The colony's broken defenses are visible in orbit, and humans never
		# built anything beyond the galaxy gates.
		return
	if map == 2:
		severed_drive(parent)
		return
	# A large snapped patrol-defense frame supplies a foreground scale reference.
	var frame := Geometry.new()
	for level in range(9):
		var y := float(level)*55-220
		for side: float in [-1,1]:
			frame.tube(Vector3(side*70,y,-40),Vector3(side*70,y+55,-40),5,1)
			frame.tube(Vector3(-70,y,-40),Vector3(70,y+55,-40),3,1)
			frame.box(Vector3(side*100,y,0),Vector3(70,48,100),0,Vector3(0.1,0,side*0.1))
			frame.box(Vector3(side*100,y,52),Vector3(54,32,4),2)
			for rib in range(3):
				frame.box(Vector3(side*100,y-12+rib*12,56),Vector3(54,2,4),1)
			if level % 3 == 0:
				frame.box(Vector3(side*102,y,52),Vector3(4,24,2),3)
	frame.tube(Vector3(-350,45,0),Vector3(340,45,0),14,0)
	frame.box(Vector3(175,-150,0),Vector3(210,105,110),0,Vector3(0.04,0,-0.12))
	frame.box(Vector3(175,-147,58),Vector3(155,60,4),2,Vector3(0,0,-0.12))
	for index in range(13):
		var x := float(index)*52-310
		frame.tube(Vector3(x,15,-30),Vector3(x+50,65,-30),3,1)
		frame.tube(Vector3(x,15,30),Vector3(x+50,65,30),3,1)
	var position := Vector3(2230, -615, -1490) if map == 1 else Vector3(-1600, 30, -1900)
	frame.finish(parent,"LostDefensePlatform",position,Vector3(0.1,0.15,-0.25),palette())


## The M2 gate looks across the port side of a severed stern. Keep the break
## against the bright gas left of the onward gate, with the drives in shadow.
static func severed_drive(parent: Node3D) -> void:
	var hull := Geometry.new()
	# Staggered engine bells, compression bands and an exposed lower turbine.
	hull.box(Vector3(-175, 0, 0), Vector3(380, 292, 224), 2)
	for side: float in [-1, 1]:
		var mount := Vector3(-250, side * 89, 0)
		var bell := mount + Vector3.LEFT * (255 if side > 0 else 189)
		hull.tube(mount, bell, 74, 2)
		hull.tube(bell, bell + Vector3.RIGHT * 21, 86, 1)
		hull.tube(bell, bell + Vector3.LEFT * 5, 65, 2)
		for offset: int in [45, 70, 95]:
			var band := bell + Vector3.RIGHT * offset
			hull.tube(band, band + Vector3.RIGHT * 9, 79, 0)
		# The upper collar still carries a row of hot segments. The lower
		# turbine has shed its shroud and hangs from a pair of torn spars.
		if side > 0:
			for index in range(3, 10):
				var a := PI * index / 12
				var b := a + 0.19
				var axis := bell + Vector3.RIGHT * 28
				hull.tube(axis + Vector3(0, cos(a), sin(a)) * 77, axis + Vector3(0, cos(b), sin(b)) * 77, 5, 3)
		else:
			var core := bell + Vector3(120, -154, 38)
			var end := core + Vector3(-181, -77, 18)
			hull.tube(core, end, 43, 2)
			for t: float in [0.1, 0.23, 0.36, 0.9]:
				hull.tube(core.lerp(end, t), core.lerp(end, t + 0.065), 54, 1)
			for z: float in [-28, 28]:
				hull.tube(core + Vector3(0, 0, z), mount + Vector3(65, -38, z), 12, 1)
		hull.box(mount, Vector3(239, 157, 250), 0)
		hull.box(mount + Vector3(8, 0, 127), Vector3(168, 102, 14), 1)
		for vent in range(5):
			hull.box(mount + Vector3(vent * 27 - 49, 0, 136), Vector3(12, 72, 8), 2, Vector3(0, 0, -0.24))
	# A stepped dorsal fairing and a recessed strip of surviving service lights.
	hull.box(Vector3(-110, 169, 0), Vector3(256, 57, 134), 1)
	hull.box(Vector3(-127, 207, 0), Vector3(128, 28, 91), 0)
	hull.tube(Vector3(-159, 218, 0), Vector3(-182, 308, 0), 5, 1)
	hull.ball(Vector3(-182, 308, 0), 6, 3)
	for deck in range(3):
		var x := -86 + deck * 95
		hull.box(Vector3(x, 87, 0), Vector3(90, 119, 239), 0)
		hull.box(Vector3(x, 29, 122), Vector3(88, 31, 12), 2)
		if deck != 2:
			for port in range(3):
				hull.box(Vector3(x - 26 + port * 26, 29, 130), Vector3(17, 7, 4), 3)
	hull.box(Vector3(-47, -69, 0), Vector3(174, 123, 241), 1, Vector3(0, 0, -0.12))
	# Missing skin exposes two open trusses with different fracture lengths.
	for side: float in [-1, 1]:
		var start := Vector3(0, -81, side * 88)
		var bays := 3 if side > 0 else 5
		for edge: float in [-1, 1]:
			var rail := start + Vector3.UP * edge * 49
			var tip := rail + Vector3.RIGHT * bays * 78
			hull.tube(rail, tip, 9, 1)
			hull.tube(tip, tip + Vector3(68 + edge * 36, 27 * edge, side * 29), 7, 1)
		for bay in range(bays):
			var rise := 49 if bay % 2 == 0 else -49
			var joint := start + Vector3.RIGHT * bay * 78
			hull.tube(joint + Vector3.DOWN * rise, joint + Vector3(78, rise, 0), 6, 0)
	hull.box(Vector3(212, 115, -34), Vector3(185, 26, 146), 1, Vector3(0.1, 0, 0.32))
	hull.box(Vector3(199, 61, 93), Vector3(144, 45, 39), 0, Vector3(-0.2, -0.4, -0.23))
	# A detached bulkhead rolls away from the sheared rails.
	var split := Vector3(520, -225, 75)
	var tilt := Vector3(0.32, -0.28, 0.68)
	var basis := Basis.from_euler(tilt)
	hull.box(split, Vector3(156, 66, 197), 0, tilt)
	for side: float in [-1, 1]:
		var base := split + basis * Vector3(0, 0, side * 72)
		hull.tube(base, base + basis * Vector3(-159, 21 * side, 0), 9, 1)
		hull.box(base + basis * Vector3(0, 35, 0), Vector3(122, 8, 23), 1, tilt)
	var materials := palette()
	# Keep the existing triplanar pipeline. An emissive texture here flattens
	# the seams and requires another material variant on the first jump.
	(materials[0] as StandardMaterial3D).albedo_color = Color("73849d")
	(materials[1] as StandardMaterial3D).albedo_color = Color("c2b9a2")
	materials[3] = SectorVisuals.material(Color("ffb454"), true)
	# Below the arrival transcript. Keep the drive bells in view as the
	# pilot travels into M3 and the trusses sweep past the gate.
	var drive := hull.finish(parent, "SeveredDrive", Vector3(-2190, -135, 350), Vector3(0.22, 1.48, -0.36), materials)
	# Rake a cool reflection across the broken trusses and turbine, without
	# tinting the adjacent rocks, gates or flight path.
	var bounce := OmniLight3D.new()
	bounce.name = "DriveReflection"
	bounce.position = drive.transform * Vector3(40, -365, 470)
	bounce.light_color = Color("85beff")
	bounce.light_energy = 3.8
	bounce.light_specular = .45
	bounce.light_volumetric_fog_energy = 0.0
	bounce.omni_range = 1230.0 * parent.scale.x
	bounce.omni_attenuation = .14
	bounce.light_cull_mask = 4
	for part: MeshInstance3D in drive.get_children():
		part.layers = bounce.light_cull_mask
	parent.add_child(bounce)


static func carrier(parent: Node3D, location: Vector3, rotation: Vector3) -> void:
	var geometry := Geometry.new(true)
	# Exposed transverse ribs, interrupted armored decks and torn longitudinal spars.
	for bay in range(22):
		var z := float(bay)*52-570
		for rib in range(12):
			var angle := float(rib)*TAU/12.0
			var next := angle+TAU/12.0
			var a := Vector3(cos(angle)*125,sin(angle)*100,z)
			var b := Vector3(cos(next)*125,sin(next)*100,z)
			if (bay+rib*3)%11 == 0:
				continue
			geometry.tube(a,b,4,1)
			geometry.tube(a,a+Vector3(0,0,48),3,2)
			if (bay*3+rib)%7 < 4:
				geometry.box(a,Vector3(54,8,46),0,Vector3(0,0,angle-PI/2))
			if rib in [0,5] and bay%3 == 0:
				geometry.box(a+Vector3(0,0,18),Vector3(2,2,16),3)
		geometry.box(Vector3(0,-65,z),Vector3(180,6,44),2)
	for side: float in [-1,1]:
		geometry.box(Vector3(side*175,-10,370),Vector3(120,90,260),0,Vector3(0,side*0.2,0))
		geometry.tube(Vector3(side*160,-20,420),Vector3(side*160,-20,590),45,2)
		geometry.tube(Vector3(side*160,-20,540),Vector3(side*160,-20,570),51,1)
	geometry.box(Vector3(0,120,230),Vector3(150,50,200),0)
	geometry.box(Vector3(0,120,333),Vector3(100,14,2),2)
	geometry.finish(parent,"BrokenCarrier",location,rotation,palette()).scale = Vector3.ONE*1.5
