class_name SurfaceKit
extends RefCounted
## Shared textures for materials that include surface_kit.gdshaderinc.
## See assets/sector/surfaces/README.md.

## Loaded on use: servers ship no plate arrays, and the browser build ships the
## half-size pair in web/ instead of this one. See export_presets.cfg.
const FOLDER := "res://assets/sector/surfaces/"
const PLATES := {"kit_normals": "plates_normal.png", "kit_masks": "plates_masks.png"}


static func apply(material: ShaderMaterial, browser: bool = OS.has_feature("web")) -> void:
	var folder := FOLDER + "web/" if browser else FOLDER
	for parameter: String in PLATES:
		material.set_shader_parameter(parameter, load(folder + PLATES[parameter]))
	material.set_shader_parameter("kit_weather", load(FOLDER + "weather.png"))
