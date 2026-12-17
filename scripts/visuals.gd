class_name SectorVisuals
extends RefCounted
## Presentation kept outside flight and combat simulation.

const EFFECT_LIMIT: int = 64
const HULL_FLASH_OFFSET: float = 0.08
# Local centres for the damage effect on asymmetric hulls. The full bounds
# include wings and fins, and their centre can be in empty space.
const PILOT_HIT_CENTERS := {
	"goliath": Vector3(0, -0.32, 0.9),
	"leonov": Vector3(0, -0.2, 0.7),
	"spearhead": Vector3(0, -0.79, 0),
	"aegis": Vector3(0, 0, 1.15),
	"nostromo": Vector3(0, -0.16, 0),
	"phoenix": Vector3(0, 0.51, 0),
}
const DESTRUCTION_LIMIT: int = 80
const EXPLOSION_DURATION: float = 1.2
const EFFECT_LIGHT_LIMIT: int = 12 # Laser, rocket and blast lights stay within the renderer's light budget.
const COMPATIBILITY_ROCK_METALLIC: float = 0.2 # See asteroid_surface().
const COMPATIBILITY_ROCK_SPECULAR: float = 0.3
const COMPATIBILITY_ROCK_WARMTH := Color(1.18, 1.0, 0.8)
const GLOW_SHADER := preload("res://shaders/combat_glow.gdshader")
const SHIELD_SHADER := preload("res://shaders/shield_hit.gdshader")
const STREAK_SHADER := preload("res://shaders/combat_streak.gdshader")
const SPARK_HOT := Color("ffe2ac")
const SPARK_COOL := Color(1.0, 0.25, 0.03, 0.0)
const SUN_ROTATION := Vector3(-30, -35, 0)
const OUTPOST_SUN_ROTATION := Vector3(-30, -45, 0)
const FIREBALL_SHADER := preload("res://shaders/explosion_fireball.gdshader")
const DEBRIS_SHADER := preload("res://shaders/explosion_debris.gdshader")
const LASER_SHADER := preload("res://shaders/laser_beam.gdshader")
const SHOCKWAVE_SHADER := preload("res://shaders/shockwave.gdshader")
const SCORCH_SHADER := preload("res://shaders/hull_scorch.gdshader")
const SHARDS_SHADER := preload("res://shaders/shield_shards.gdshader")

# Effects share unit meshes and materials; nodes scale them and set instance uniforms.
static var _effect_resources: Dictionary[String, Resource] = {}
static var _asteroids: Dictionary[int, PackedScene] = {}


static func material(color: Color, glow: bool = false) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = 0.55 if not glow else 0.0
	result.roughness = 0.55
	result.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if glow:
		result.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		result.emission_enabled = true
		result.emission = color
	return result


static func mesh(parent: Node3D, shape: Mesh, position: Vector3, surface: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	instance.material_override = surface
	if surface is BaseMaterial3D and surface.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.position = position
	parent.add_child(instance)
	return instance


static func box(parent: Node3D, position: Vector3, size: Vector3, surface: Material) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return mesh(parent, shape, position, surface)


static func ship_model(hostile: bool) -> Node3D:
	var root := Node3D.new()
	var armor := material(Color("753a51") if hostile else Color("a6bbc9"))
	var dark := material(Color("172c43"))
	var light := material(Color("ff655d") if hostile else Color("58e2f1"), true)
	box(root, Vector3.ZERO, Vector3(1.6, 0.8, 4.7), armor)
	box(root, Vector3(0, 0.55, -0.3), Vector3(1.0, 0.45, 1.6), dark)
	box(root, Vector3(0, 0.8, -0.65), Vector3(0.72, 0.08, 0.95), light)
	for side in [-1.0, 1.0]:
		var wing := box(root, Vector3(side * 1.8, -0.15, 0.65), Vector3(2.6, 0.2, 1.7), armor)
		wing.rotation.y = side * -0.35
		box(root, Vector3(side * 2.5, 0, 0.3), Vector3(0.35, 0.4, 3.2), dark)
		box(root, Vector3(side * 2.5, 0, -1.35), Vector3(0.18, 0.2, 0.2), light)
		var engine := CylinderMesh.new()
		engine.top_radius = 0.42
		engine.bottom_radius = 0.32
		engine.height = 1.4
		mesh(root, engine, Vector3(side * 1.0, -0.05, 2.0), dark).rotation.x = PI / 2.0
		box(root, Vector3(side * 1.0, -0.05, 2.75), Vector3(0.48, 0.4, 0.06), light)
	var nose := CylinderMesh.new()
	nose.top_radius = 0.0
	nose.bottom_radius = 0.82
	nose.height = 2.1
	nose.radial_segments = 4
	mesh(root, nose, Vector3(0, 0, -3.0), armor).rotation.x = -PI / 2.0
	return root


static func station(parent: Node3D, location: Vector3, render: bool = true) -> Node3D:
	var root := Node3D.new()
	root.name = "Outpost01"
	root.position = location
	parent.add_child(root)
	if render:
		var model := (load("res://assets/sector/outpost-01.glb") as PackedScene).instantiate()
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			for index in part.mesh.get_surface_count():
				var surface := part.mesh.surface_get_material(index) as BaseMaterial3D
				# Keep geometric recess shading without suppressing the sun highlights.
				surface.ao_light_affect = 0.7 if surface.resource_name.begins_with("Bay ") else 0.2
				if surface.resource_name.begins_with("Amber navigation"):
					var beacon := surface.duplicate() as BaseMaterial3D
					part.set_surface_override_material(index, beacon)
					var blink := root.create_tween().set_loops()
					blink.tween_property(beacon, "emission_energy_multiplier", 0.65, 0.16)
					blink.tween_interval(1.7)
					blink.tween_property(beacon, "emission_energy_multiplier", 3.2, 0.09)
					blink.tween_interval(0.13)
		configure_texture_filtering(model)
		root.add_child(model)
		root.add_child(StationOperations.new())
		var approach_light := OmniLight3D.new()
		approach_light.position = Vector3(0, 7.8, 13.2)
		approach_light.omni_range = 19.0
		approach_light.omni_attenuation = 1.0
		approach_light.light_color = Color("7edaff")
		approach_light.light_energy = 4.0
		approach_light.light_specular = 0.15
		root.add_child(approach_light)
		var work_light := OmniLight3D.new()
		work_light.name = "BayHatchWorkLight"
		work_light.position = Vector3(0, 5.0, -7.5)
		work_light.omni_range = 16.0
		work_light.omni_attenuation = 1.0
		work_light.light_color = Color("ffae62")
		work_light.light_energy = 10.0
		work_light.light_specular = 0.2
		root.add_child(work_light)
		for side in [-1, 1]:
			var wall_light := OmniLight3D.new()
			wall_light.name = "BayGuideSpill"
			wall_light.position = Vector3(side * 10.4, -1.0, 5.5)
			wall_light.omni_range = 11.5
			wall_light.omni_attenuation = 1.1
			wall_light.light_color = Color("67ddff")
			wall_light.light_energy = 5.4
			wall_light.light_specular = 0.1
			root.add_child(wall_light)
		var pad_light := SpotLight3D.new()
		pad_light.name = "BayPadDownlight"
		pad_light.position = Vector3(0, 7.3, 5.0)
		pad_light.rotation.x = -PI / 2.0
		pad_light.spot_range = 24.0
		pad_light.spot_attenuation = 0.85
		pad_light.spot_angle = 33.0
		pad_light.spot_angle_attenuation = 2.1
		pad_light.light_color = Color("c2d7e3")
		pad_light.light_energy = 5.0
		pad_light.light_specular = 0.13
		root.add_child(pad_light)
		# Aim work light into the cargo recess so the shutter and container
		# ribs stay legible in the launch shot, including on Compatibility.
		var transfer_light := SpotLight3D.new()
		transfer_light.name = "TransferDeckWorkLight"
		transfer_light.position = Vector3(-3.0, 34.3, 0.0)
		transfer_light.rotation.x = deg_to_rad(-37.0)
		transfer_light.spot_range = 25.0
		transfer_light.spot_angle = 51.0
		transfer_light.spot_attenuation = 0.7
		transfer_light.spot_angle_attenuation = 1.8
		transfer_light.light_color = Color("ffc19a")
		transfer_light.light_energy = 24.0
		transfer_light.light_specular = 0.15
		transfer_light.light_volumetric_fog_energy = 0.0
		root.add_child(transfer_light)
	# Blender exports simple physics envelopes separately from the render mesh.
	# The same manifest is loaded by clients and servers; hangar throats stay open.
	var boxes: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sector/outpost-01-collision.json"))
	for entry: Dictionary in boxes:
		var p: Array = entry["position"]
		var s: Array = entry["size"]
		add_box_collider(root, Vector3(p[0], p[1], p[2]), Vector3(s[0], s[1], s[2]))
	return root


static func add_box_collider(parent: Node3D, location: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = location
	body.collision_layer = 1
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	parent.add_child(body)


static func environment(parent: Node3D, render: bool = true) -> void:
	if render:
		environment_lighting(parent)
		# Distant scenery sits beyond the safe sector and has no colliders.
		distant_scenery(parent)
	environment_rocks(parent, render)


## The sky, sun and fill lights and the camera effects. A staged sector setup
## builds the environment in these three parts, one per frame.
static func environment_lighting(parent: Node3D) -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	var settings := Environment.new()
	settings.background_mode = Environment.BG_SKY
	settings.sky = Sky.new()
	settings.sky.process_mode = Sky.PROCESS_MODE_QUALITY
	settings.sky.radiance_size = Sky.RADIANCE_SIZE_512
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/space.gdshader")
	sky_material.set_shader_parameter("nebula_panorama", preload("res://assets/sector/nebula-panorama.png"))
	settings.sky.sky_material = sky_material
	# A dim cool ambient keeps unlit sides readable while the sun shapes hulls and rock.
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("7f97b8")
	settings.ambient_light_energy = 0.3
	# Filmic rolls off sun highlights and effect cores instead of clipping them flat.
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	settings.tonemap_exposure = 1.25
	settings.tonemap_white = 6.0
	settings.glow_hdr_threshold = 0.9
	settings.glow_intensity = 0.45
	settings.glow_bloom = 0.04
	settings.ssao_radius = 3.0
	settings.ssao_intensity = 1.2
	RenderPipeline.configure_environment(settings)
	world.environment = settings
	parent.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = OUTPOST_SUN_ROTATION
	sun.light_color = Color("ffdfbd")
	sun.light_energy = 2.1
	sun.light_specular = 0.8
	RenderPipeline.configure_sun(sun)
	parent.add_child(sun)
	sky_material.set_shader_parameter("sun_direction", sun.basis.z)
	sky_material.set_shader_parameter("sun_color", sun.light_color)
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.rotation_degrees = Vector3(25, 145, 0)
	fill.light_color = Color("6e9edb")
	fill.light_energy = 0.3
	fill.light_specular = 0.15
	parent.add_child(fill)
	SpaceDust.attach(parent)
	SunFlare.attach(parent)
	if not Sector.browser:
		FilmPost.attach(parent)


## An instance retains its meshes but not the PackedScene. Keep the three
## templates after Outpost 01 so first visits don't reopen 24 scenes.
static func asteroid_model(variant: int) -> Node3D:
	if not _asteroids.has(variant):
		_asteroids[variant] = load("res://assets/sector/asteroid-%d.glb" % variant)
	return _asteroids[variant].instantiate() as Node3D


## The near asteroids and their colliders; servers build the colliders only.
static func environment_rocks(parent: Node3D, render: bool = true) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7301
	var rock_surfaces: Array[StandardMaterial3D] = []
	if render:
		rock_surfaces = asteroid_surfaces(0)
	for index in range(24):
		var body := StaticBody3D.new()
		body.name = "Asteroid%d" % index
		var side := -1.0 if index % 2 == 0 else 1.0
		body.position = Vector3(side * rng.randf_range(80, 280), rng.randf_range(-90, 90), rng.randf_range(-400, -70))
		var radius := rng.randf_range(4.0, 16.0)
		# Consume the same random values on clients and servers to preserve collision geometry.
		var angles := Vector3(rng.randf(), rng.randf(), rng.randf())
		if render:
			var rock := asteroid_model(index % 3)
			rock.scale = Vector3.ONE * radius
			rock.rotation = angles
			apply_surface(rock, rock_surfaces[index % 3])
			body.add_child(rock)
		var collider := CollisionShape3D.new()
		var shape := SphereShape3D.new()
		shape.radius = radius
		collider.shape = shape
		body.add_child(collider)
		parent.add_child(body)


static func apply_surface(node: Node, surface: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = surface
	for child in node.get_children():
		apply_surface(child, surface)


static func texture_filtering_enabled(parent: Node) -> bool:
	while parent != null:
		if parent is Sector:
			return parent.settings.anisotropic_filtering > 0
		parent = parent.get_parent()
	return false


static func configure_texture_filtering(node: Node, enabled: bool = true) -> void:
	var filter_mode := BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC if enabled else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if node is GeometryInstance3D and node.material_override is BaseMaterial3D:
		(node.material_override as BaseMaterial3D).texture_filter = filter_mode
	if node is MeshInstance3D and node.mesh != null:
		for index in range(node.mesh.get_surface_count()):
			var surface := node.get_active_material(index) as BaseMaterial3D
			if surface != null:
				surface.texture_filter = filter_mode
	for child in node.get_children():
		configure_texture_filtering(child, enabled)


static func apply_graphics(parent: Node3D, preferences: GameSettings) -> void:
	var world := parent.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world == null:
		return # Dedicated servers have no environment or presentation settings.
	# GLES3 ignores runtime Viewport strengths; the saved startup override
	# sets the maximum. Material samplers still switch filtering on/off live.
	configure_texture_filtering(parent, preferences.anisotropic_filtering > 0)
	for preview: ShipHangarPreview in parent.get_tree().get_nodes_in_group("graphics_previews"):
		if parent.is_ancestor_of(preview):
			preview.apply_graphics()
	RenderPipeline.apply(world, parent.get_node("Sun") as DirectionalLight3D, preferences)
	if parent.get_meta("effects_quality", 2) != preferences.effects_quality:
		CombatVfx.reset(parent)
	parent.set_meta("effects_quality", preferences.effects_quality)
	CombatVfx.rewarm(parent)


static func effects_quality(parent: Node) -> int:
	while parent != null:
		if parent is Sector:
			return parent.settings.effects_quality
		parent = parent.get_parent()
	return 2


static func sector_of(node: Node) -> Sector:
	while node != null:
		if node is Sector:
			return node
		node = node.get_parent()
	return null


## A short flash of light from an effect, within the shared dynamic-light cap.
static func effect_light(parent: Node3D, location: Vector3, color: Color, reach: float, energy: float, duration: float) -> OmniLight3D:
	if parent.get_tree().get_node_count_in_group("effect_lights") >= EFFECT_LIGHT_LIMIT:
		return null
	var light := OmniLight3D.new()
	light.add_to_group("effect_lights")
	light.position = location
	light.light_color = color
	light.omni_range = reach
	light.light_energy = energy
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 0.0 # Flashes never pay for volumetric fog.
	parent.add_child(light)
	light.create_tween().tween_property(light, "light_energy", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return light


static func asteroid_surfaces(map: int) -> Array[StandardMaterial3D]:
	var result: Array[StandardMaterial3D] = []
	for variant in range(3):
		result.append(asteroid_surface(map, variant))
	return result


static func asteroid_surface(map: int, variant: int) -> StandardMaterial3D:
	var tint: Color = SectorBackdrop.ROCK_TINTS[map]
	var cool := map in [0, 3, 4, 6]
	var hues := [tint,
		tint.lerp(Color("587eaa") if cool else Color("8f5043"), 0.65),
		tint.lerp(Color("c3e3ed") if cool else Color("e6c6a0"), 0.64)]
	var surface := material(hues[variant])
	# Ice in Sylith Hollow keeps sharp glints from roughness without metal tinting.
	surface.metallic = 0.0 if map == 6 else (0.72 if variant == 1 else 0.32)
	surface.roughness = [0.98, 0.73, 0.89][variant]
	surface.metallic_specular = 0.57
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		# Without SSAO, SSIL or specular occlusion, the cool ambient and the bright blue sky
		# reflections reach every crevice, which turned brown rock blue-grey. Less metal and
		# specular plus a warmer albedo hold the Forward+ colour.
		surface.metallic *= COMPATIBILITY_ROCK_METALLIC
		surface.metallic_specular = COMPATIBILITY_ROCK_SPECULAR
		if map != 6:
			surface.albedo_color *= COMPATIBILITY_ROCK_WARMTH
	surface.albedo_texture = load("res://assets/sector/rock-albedo.png")
	surface.normal_enabled = true
	surface.normal_texture = load("res://assets/sector/rock-normal.png")
	surface.normal_scale = 1.55
	var packed := load("res://assets/sector/rock-orm.png") as Texture2D
	surface.ao_enabled = true
	surface.ao_texture = packed
	surface.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	surface.roughness_texture = packed
	surface.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	surface.metallic_texture = packed
	surface.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	surface.uv1_triplanar = true
	surface.uv1_scale = Vector3.ONE * 0.93
	return surface


static func distant_scenery(parent: Node3D) -> void:
	SectorBackdrop.build(parent, 0)


static func effect_resource(key: String) -> Resource:
	var resource: Resource = _effect_resources.get(key)
	if resource == null:
		resource = _create_effect_resource(key)
		_effect_resources[key] = resource
	return resource


static func _create_effect_resource(key: String) -> Resource:
	if key.begins_with("fragment_"):
		return CombatVfx.hull_fragment(key.trim_prefix("fragment_"))
	match key:
		"pilot_crest_material":
			var crest := ShaderMaterial.new()
			crest.shader = preload("res://shaders/pilot_crest.gdshader")
			crest.render_priority = 1
			return crest
		"wake_material":
			var wake := ShaderMaterial.new()
			wake.shader = preload("res://shaders/wreck_wake.gdshader")
			return wake
		"surge_material":
			var surge := ShaderMaterial.new()
			surge.shader = preload("res://shaders/shield_surge.gdshader")
			surge.render_priority = 1
			return surge
		"fracture_material":
			var fracture := ShaderMaterial.new()
			fracture.shader = preload("res://shaders/scout_fracture.gdshader")
			return fracture
		"spall":
			return CombatVfx.spall_mesh()
		"spall_material":
			var spall := ShaderMaterial.new()
			spall.shader = preload("res://shaders/hull_spall.gdshader")
			spall.render_priority = 1
			return spall
		"beam_low", "beam_high":
			var beam := CylinderMesh.new()
			beam.top_radius = 0.055
			beam.bottom_radius = 0.055
			beam.height = 1.0
			beam.radial_segments = 4 if key == "beam_low" else 8
			return beam
		"spark":
			var spark := CylinderMesh.new()
			spark.top_radius = 0.015
			spark.bottom_radius = 0.045
			spark.height = 1.0
			spark.radial_segments = 4
			return spark
		"glow":
			var quad := QuadMesh.new()
			quad.size = Vector2.ONE
			return quad
		"shell_low", "shell_high":
			var shell := SphereMesh.new()
			shell.radius = 1.0
			shell.height = 2.0
			shell.radial_segments = 16 if key == "shell_low" else 32
			shell.rings = 8 if key == "shell_low" else 16
			return shell
		"shield_shards":
			return CombatVfx.shield_shards()
	var surface := ShaderMaterial.new()
	surface.shader = {"streak_material": STREAK_SHADER, "glow_material": GLOW_SHADER, "shield_material": SHIELD_SHADER, "fireball_material": FIREBALL_SHADER, "debris_material": DEBRIS_SHADER, "laser_material": LASER_SHADER, "shockwave_material": SHOCKWAVE_SHADER, "scorch_material": SCORCH_SHADER, "shards_material": SHARDS_SHADER}[key]
	# Additive light draws after fire and smoke, so flashes and sparks are never buried in them.
	if key in ["glow_material", "laser_material", "streak_material", "shield_material", "scorch_material", "shards_material"]:
		surface.render_priority = 1
	CombatVfx.tune_material(key, surface)
	return surface


static func effect_mesh(parent: Node3D, shape: String, surface: String, location: Vector3, size: Vector3) -> MeshInstance3D:
	var instance := mesh(parent, effect_resource(shape), location, effect_resource(surface))
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.scale = size
	return instance


static func laser(parent: Node3D, start: Vector3, finish: Vector3, hostile: bool, ammo_type: String = "x1", local_shot: bool = false) -> void:
	CombatVfx.laser(parent, start, finish, hostile, ammo_type, local_shot)


static func explosion(parent: Node3D, location: Vector3, diameter: float = 9.7, victim: SpaceShip = null) -> void:
	CombatVfx.explosion(parent, location, diameter, victim)


static func destruction_size(ship: SpaceShip) -> float:
	# Exported visual diameters are also available without loading server meshes.
	if ship is Pilot:
		return float(ShipCatalog.info(ship.ship_model).get("visual_diameter", 7.0))
	if ship is Alien:
		return alien_diameter(ship.kind)
	return Vector3(6.6253, 1.895, 6.83).length()


static func alien_diameter(kind: String) -> float:
	var diameter := float(Alien.VISUAL_DIAMETERS.get(kind, 7.0 * Alien.TYPES[kind]["scale"].length() / sqrt(3.0)))
	return diameter * float(Alien.VISUAL_SCALE[kind])


static func explosion_active(parent: Node3D, location: Vector3) -> bool:
	for effect: Node3D in parent.get_tree().get_nodes_in_group("destruction_feedback"):
		if effect.get_parent() == parent and effect.global_position.distance_squared_to(location) < 0.01:
			return true
	return false


static func sound(parent: Node, cue: String, location: Vector3, context: Dictionary = {}) -> void:
	var sector := sector_of(parent)
	if sector != null and sector.audio != null:
		sector.audio.play(cue, location, context)


static func impact(parent: Node3D, location: Vector3, shield_hit: bool, hull_hit: bool, shield_broke: bool = false) -> void:
	CombatVfx.impact(parent, location, shield_hit, hull_hit, shield_broke)


## `steady` runs the effect on CombatEffect's hitch-proof clock instead of a wall-clock tween.
static func feedback_root(parent: Node3D, location: Vector3, duration: float, limit: int = EFFECT_LIMIT, steady: bool = false) -> CombatEffect:
	var quality := effects_quality(parent)
	if quality == 0:
		return null
	var sector := sector_of(parent)
	if sector != null and sector.dedicated_server:
		return null # Dedicated servers never build presentation.
	if quality == 1:
		limit = mini(limit, 32)
	if parent.get_tree().get_node_count_in_group("transient_feedback") >= limit:
		return null
	var effect := CombatEffect.new()
	parent.add_child(effect)
	effect.global_transform = Transform3D(Basis.IDENTITY, location)
	effect.add_to_group("transient_feedback")
	# The root owns every visual and tween; freeing it also cancels all child animations.
	if steady:
		effect.steady = true
		effect.lifetime = duration
	else:
		effect.create_tween().tween_callback(effect.queue_free).set_delay(duration)
	return effect


static func glow(parent: Node3D, location: Vector3, size: Vector2, color: Color, duration: float) -> MeshInstance3D:
	var flash := effect_mesh(parent, "glow", "glow_material", location, Vector3(size.x, size.y, 1.0))
	flash.set_instance_shader_parameter("tint", color)
	flash.create_tween().tween_method(func(value: float): flash.set_instance_shader_parameter("opacity", value), 1.0, 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	return flash


static func sparks(parent: Node3D, location: Vector3, normal: Vector3, count: int, size: float, duration: float) -> void:
	for index in range(count):
		var direction := (normal * 0.8 + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1))).normalized()
		var travel := direction * randf_range(2.0, 5.0) * size
		var spark := effect_mesh(parent, "spark", "streak_material", location, Vector3(size, randf_range(0.35, 0.9) * size, size))
		spark.quaternion = Quaternion(Vector3.UP, direction)
		spark.set_instance_shader_parameter("tint", SPARK_HOT)
		var tween := spark.create_tween().set_parallel(true)
		tween.tween_property(spark, "position", location + travel, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(spark, "scale", spark.scale * 0.1, duration)
		tween.tween_method(func(tint: Color): spark.set_instance_shader_parameter("tint", tint), SPARK_HOT, SPARK_COOL, duration)


static func shield_radius(ship: Node3D) -> float:
	if ship is Alien:
		return (4.8 if ship.kind == "Heavy" else 3.6) * float(Alien.VISUAL_SCALE[ship.kind])
	return 3.6


## Cache the imported hull only. Runtime trails and impact marks must not
## move HUD brackets or change the next cosmetic point of contact.
static func hull_bounds(model: Node3D) -> AABB:
	if not model.has_meta("hud_bounds"):
		var bounds := AABB()
		var local := model.global_transform.affine_inverse()
		for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, true):
			var part := (local * mesh.global_transform) * mesh.get_aabb()
			bounds = bounds.merge(part) if bounds.has_volume() else part
		model.set_meta("hud_bounds", bounds)
	return model.get_meta("hud_bounds")


static func pilot_hit_center(pilot: Pilot) -> Vector3:
	var center: Vector3 = PILOT_HIT_CENTERS.get(pilot.ship_model, hull_bounds(pilot.model).get_center())
	return pilot.model.global_basis * center


## World-space offset from the rendered centre. The pilot's imported hull is
## centred on its model, which can bank and move independently of the body.
static func hull_contact(ship: Node3D, direction: Vector3) -> Vector3:
	if ship is Pilot and is_instance_valid(ship.model):
		var model: Node3D = ship.model
		var box := hull_bounds(model)
		if box.has_volume() and not direction.is_zero_approx():
			# Aim inside the fuselage. The depth test stops the ribbon at the plating.
			var radii := box.size * 0.1
			var ray := model.global_basis.inverse() * direction
			return pilot_hit_center(ship) + direction * (1.0 / (ray / radii).length() + HULL_FLASH_OFFSET)
	# Visual mesh bounds approximate the surface, so sparks are not buried in long noses.
	# This ray never touches the physics world or participates in damage validation.
	var distance := 0.0
	if ship is SpaceShip and is_instance_valid(ship.model):
		var start := ship.global_position + direction * maxf(20.0, destruction_size(ship))
		if ship.hull_visuals.is_empty():
			# Assigning a new model clears this cache; later hits skip the scene search.
			ship.hull_visuals.assign(ship.model.find_children("*", "MeshInstance3D", true, false))
		for visual in ship.hull_visuals:
			if not is_instance_valid(visual):
				continue
			var hit: Variant = visual.get_aabb().intersects_segment(visual.to_local(start), visual.to_local(ship.global_position))
			if hit is Vector3:
				distance = maxf(distance, (visual.to_global(hit) - ship.global_position).dot(direction))
	return direction * (distance + HULL_FLASH_OFFSET if distance > 0.0 else 2.4)


static func shot_target(parent: Node3D, endpoint: Vector3) -> SpaceShip:
	var closest: SpaceShip
	var distance := 36.0
	for child in parent.get_children():
		if child is SpaceShip and child.alive:
			var candidate: float = child.global_position.distance_squared_to(endpoint)
			if child is Pilot and is_instance_valid(child.model):
				if not child.model.is_visible_in_tree():
					continue
				# Network cues may already have been shifted by drawn_point().
				candidate = minf(candidate, child.model.global_position.distance_squared_to(endpoint))
			if candidate < distance:
				distance = candidate
				closest = child
	return closest
