class_name AlienFinish
extends RefCounted
## Client-only surfaces for the authored aliens: one shared ShaderMaterial per hull
## surface and type, laid over the imported mesh. Imported materials stay as they are;
## wreck effects borrow their atlas. `shaders/alien_hull.gdshader` explains the light.
##
## A new alien needs a GLB in `assets/aliens` with the material names below, the map
## written by `tools/bake_alien_surfaces.py`, and nozzles in AlienDrive.NOZZLES.

const SHADER := preload("res://shaders/alien_hull.gdshader")

## Settings by material name ending. Unlisted names use the first entry.
const ROLES := {
	"Dark mechanical structure": {"gain": 1.5, "rough": 0.5, "metal": 0.5},
	"coated armor": {"gain": 1.2, "rough": 0.5, "metal": 0.1, "coat": 0.35, "recall": 0.35},
	"copper armor": {"gain": 1.35, "rough": 0.5, "metal": 0.35, "coat": 0.1},
	"Graphite armor": {"gain": 1.7, "rough": 0.52, "metal": 0.35},
	"Gunmetal": {"gain": 1.0, "rough": 0.42, "metal": 0.6},
	"Brushed titanium": {"gain": 1.0, "rough": 0.36, "metal": 0.7},
	"Deep panel recess": {"gain": 0.8, "rough": 0.75, "metal": 0.2, "wear": 0.4},
	"obsidian crystal": {"gain": 0.9, "rough": 0.16, "metal": 0.0, "coat": 0.6, "wear": 0.0, "relief": 0.0},
}
## Per-type corrections on the painted plates, where the atlas is too dark or pale to
## name the type under the sector light.
const PAINT := {
	"Scout": {"gain": 1.6, "tint": Color("ffcd84")},
	"Sentinel": {"gain": 1.9},
	"Heavy": {"gain": 2.2},
	"Warden": {"gain": 1.0},
	"Overlord": {"gain": 1.05, "tint": Color("ffb4e4")},
	"Harbinger": {"gain": 1.5, "tint": Color("ff2a34")},
	"Shield Drone": {"gain": 1.5, "tint": Color("ff8a94")},
}

## Directional fill and rim at close range and at fighting range; see the shader.
const LIGHT := {"fill_near": 0.16, "fill_far": 0.95, "rim_near": 0.12, "rim_far": 1.1}
## Compatibility tonemaps each surface and has no bloom to spread the edge.
const LIGHT_COMPATIBILITY := {"fill_near": 0.12, "fill_far": 0.75, "rim_near": 0.1, "rim_far": 0.8}

static var _surfaces: Dictionary[String, ShaderMaterial] = {}


static func apply(model: Node3D, kind: String) -> void:
	var compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for index in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(index) as BaseMaterial3D
			if source.emission_enabled:
				tune_light(source, kind, compatibility)
				continue
			part.set_surface_override_material(index, surface(source, kind, compatibility))


static func surface(source: BaseMaterial3D, kind: String, compatibility: bool) -> ShaderMaterial:
	var key := kind + "/" + source.resource_name
	if _surfaces.has(key):
		return _surfaces[key]
	var settings: Dictionary = ROLES["Dark mechanical structure"].duplicate()
	for ending: String in ROLES:
		if source.resource_name.ends_with(ending):
			settings = ROLES[ending].duplicate()
	if source.resource_name.ends_with("coated armor"):
		settings.merge(PAINT.get(kind, {}), true)
	elif source.resource_name.ends_with("crystal"):
		settings["glow"] = Color("8c3cff")
	var hull := ShaderMaterial.new()
	hull.resource_name = source.resource_name
	hull.shader = SHADER
	hull.set_shader_parameter("albedo_map", source.albedo_texture)
	hull.set_shader_parameter("surface_map", load("res://assets/aliens/%s-surface.png" % Alien.model_kind(kind).to_lower()))
	settings.merge(LIGHT_COMPATIBILITY if compatibility else LIGHT)
	# A small fighter covers a few pixels at range, so it gets a stronger light there.
	var size := float(Alien.VISUAL_DIAMETERS[kind]) * float(Alien.VISUAL_SCALE[kind])
	var lift := clampf(sqrt(14.0 / size), 1.0, 1.4)
	settings["fill_far"] *= lift
	settings["rim_far"] *= lift
	settings["hull_size"] = size
	for setting: String in settings:
		hull.set_shader_parameter(setting, settings[setting])
	hull.set_shader_parameter("type_color", type_color(kind))
	AlienDrive.light_hull(hull, Alien.model_kind(kind))
	_surfaces[key] = hull
	return hull


## The interface colour is pastel. A lit edge needs its deeper version to keep the hue.
static func type_color(kind: String) -> Color:
	var color: Color = Alien.TYPES[kind]["color"]
	return Color.from_hsv(color.h, minf(color.s * 1.3, 0.92), 1.0)


## Sensor slits and nozzle emitters keep their imported, unlit-looking glow.
static func tune_light(source: BaseMaterial3D, kind: String, compatibility: bool) -> void:
	# Bright enough to bloom, not so bright that the faction colour burns to white.
	source.emission_energy_multiplier = 1.3 if compatibility else 2.0
	if kind in ["Shardling", "Spireguard", "Mothership"]:
		source.emission_energy_multiplier = 1.1
	if kind in ["Husk", "Bulwark", "Siegebreaker"]:
		# Unlit furnace apertures retain orange instead of picking up white sun specular.
		source.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		source.emission = Color("ff6508")
		source.emission_energy_multiplier = 0.4
