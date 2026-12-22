@tool
extends EditorScenePostImport
## Finishes the Sylith hulls: shared maps, clearcoat over the nacre and distance LODs.
## The red vertex color marks machinery (0.5) and small fittings (1.0) that distant
## levels leave out before the rest is simplified. Simplifying alone cannot remove
## thousands of separate blocks.

# keep: highest red value drawn. share: part of the full triangle count to aim for.
# error: how far the outline may move, relative to the hull's bounding diagonal.
const LEVELS := [
	{"keep": 1.0, "share": 0.55, "error": 0.0022},
	{"keep": 0.6, "share": 0.30, "error": 0.0080},
	{"keep": 0.2, "share": 0.13, "error": 0.0240},
	{"keep": 0.2, "share": 0.045, "error": 0.0600},
]


func _post_import(scene: Node) -> Object:
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var source := part.mesh as ArrayMesh
		var span := source.get_aabb().size.length()
		var result := ArrayMesh.new()
		result.resource_name = source.resource_name
		var first := source.surface_get_material(0) as BaseMaterial3D
		var glow: Texture2D
		for surface in source.get_surface_count():
			var arrays := source.surface_get_arrays(surface)
			var material := source.surface_get_material(surface) as BaseMaterial3D
			var lods := levels(arrays, material, span)
			arrays[Mesh.ARRAY_COLOR] = null
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
			result.surface_set_material(surface, material)
			material.vertex_color_use_as_albedo = false
			for channel in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
				material.set_texture(channel, first.get_texture(channel))
			var packed := first.get_texture(BaseMaterial3D.TEXTURE_ROUGHNESS)
			material.set_texture(BaseMaterial3D.TEXTURE_METALLIC, packed)
			material.ao_enabled = true
			material.set_texture(BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION, packed)
			material.ao_light_affect = 0.45
			material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			if material.emission_enabled:
				if glow == null:
					glow = material.emission_texture
				material.emission_texture = glow
			if material.resource_name == "Nacre ceramic":
				# M7's sun is several times brighter than the studio. A darker, warmer
				# tint keeps lit scales ivory instead of clipping them to white.
				material.albedo_color = Color(0.90, 0.775, 0.80)
				material.clearcoat_enabled = true
				material.clearcoat = 0.35
				material.clearcoat_roughness = 0.3
				# The blades are thin ceramic. Light from behind bleeds through, so a
				# backlit wing keeps its scales without any glow of its own.
				material.backlight_enabled = true
				material.backlight = Color(0.70, 0.74, 0.72)
		part.mesh = result
	return scene


func levels(arrays: Array, material: Material, span: float) -> Dictionary:
	var lods := {}
	var full: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var last := full.size()
	for level: Dictionary in LEVELS:
		var kept := PackedInt32Array()
		for corner in range(0, full.size(), 3):
			if colors[full[corner]].r <= level["keep"]:
				kept.append_array(full.slice(corner, corner + 3))
		if kept.is_empty():
			continue
		# Drives and gun bores are what a pilot sees longest. They are cheap, and
		# simplifying their nested discs opens holes through the hull.
		var reduced := kept
		if material.resource_name != "Resonance light":
			reduced = simplified(arrays, kept, material, int(full.size() * level["share"]))
		if reduced.size() < last * 0.85 and not reduced.is_empty():
			lods[span * float(level["error"])] = reduced
			last = reduced.size()
	return lods


func simplified(arrays: Array, kept: PackedInt32Array, material: Material, target: int) -> PackedInt32Array:
	var trimmed := arrays.duplicate()
	trimmed[Mesh.ARRAY_INDEX] = kept
	trimmed[Mesh.ARRAY_COLOR] = null
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, trimmed, [], {}, material)
	importer.generate_lods(60.0, 60.0, [])
	var best := kept
	for index in importer.get_surface_lod_count(0):
		var candidate := importer.get_surface_lod_indices(0, index)
		if absi(candidate.size() - target) < absi(best.size() - target):
			best = candidate
	return best
