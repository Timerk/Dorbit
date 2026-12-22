extends SceneTree
## Run against source or the exported main pack to catch missing ship finishes.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const PAINT := ["Blue grey armor", "Muted green grey armor", "Cobalt enamel",
	"Aegis green enamel", "Defcom green enamel", "Phoenix red enamel"]
const DRIVE_LENSES := ["Ion blue", "Green reactor lens"]
const ATLAS_CHANNELS := [
	BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL,
	BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC,
	BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION,
]


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	if ShipCatalog.MODELS.size() != 12:
		fail("Exported ship catalog must contain twelve hulls.")
		return
	var sizes := {}
	for id: String in ShipCatalog.MODELS:
		var hull := ShipCatalog.model_scene(id)
		if hull == null or StationUi.texture(id) == null:
			fail("Missing packaged ship assets for " + id)
			return
		var meshes := hull.find_children("*", "MeshInstance3D", true, false)
		if meshes.size() != 1 or not hull.find_children("*", "Camera3D", true, false).is_empty() or not hull.find_children("*", "Light3D", true, false).is_empty():
			fail("Ship export must contain one mesh and no studio: " + id)
			return
		var part := meshes[0] as MeshInstance3D
		var mesh := part.mesh
		var bounds := mesh.get_aabb()
		var diameter: float = ShipCatalog.info(id).get("visual_diameter", 7.0)
		if absf(bounds.size.length() - diameter) > 0.01 or bounds.get_center().length() > 0.01:
			fail("Ship export must preserve its centered catalog visual diameter: " + id)
			return
		sizes[id] = bounds.size
		if not check_finish(id, mesh) or not check_coatings(id, part):
			return
		hull.free()
	var phoenix_size: Vector3 = sizes["phoenix"]
	var phoenix_longest := phoenix_size[phoenix_size.max_axis_index()]
	for id: String in sizes:
		var size: Vector3 = sizes[id]
		var longest := size[size.max_axis_index()]
		if id != "phoenix" and (phoenix_size.length() >= size.length() or phoenix_longest >= longest):
			fail("Phoenix must be the smallest hull by bounding diameter and longest dimension: " + id)
			return
	print("Packaged ship assets: 12 centered hulls with finite geometry, previews and no studio; Phoenix is the smallest")
	print("Roster finish: shared PBR atlases, coated armor, emissive glazing and position lights")
	quit()


func check_coatings(id: String, part: MeshInstance3D) -> bool:
	for index in part.mesh.get_surface_count():
		var source := part.mesh.surface_get_material(index) as BaseMaterial3D
		var active := part.get_active_material(index) as BaseMaterial3D
		var label := source.resource_name
		if source.emission_enabled and active != source:
			return fail("Glazing and lights must keep their authored material: " + id)
		if active != source:
			for channel in ATLAS_CHANNELS:
				if active.get_texture(channel) != source.get_texture(channel):
					return fail("Coating replaced an authored atlas: " + id + " " + label)
		if PAINT.has(label):
			if active.ao_light_affect <= 0.0 or not active.clearcoat_enabled or active.clearcoat > 0.20:
				return fail("Paint must retain cavity shading and satin clearcoat: " + id)
		if id == "liberator" and label == "Blue grey armor":
			if active.albedo_color.b <= active.albedo_color.r or active.clearcoat <= source.clearcoat:
				return fail("Waymark must keep its blue armor and distinct top coat.")
		if id == "bigboy" and label == "Blue grey armor" and active.clearcoat <= source.clearcoat:
			return fail("Ballast needs a polished pressure shell.")
		if label == "Satin silver armor":
			if id == "goliath" and active.metallic >= source.metallic * 0.5:
				return fail("Longspan's ceramic shell must stay diffuse.")
			if id == "leonov" and (active.albedo_color.r >= active.albedo_color.b or active.metallic < source.metallic * 0.75):
				return fail("Farreach must retain blue steel in both renderers.")
		var wing_skin := (id == "nostromo" and label == "Graphite nose armor") or (
			id == "spearhead" and label == "Gunmetal")
		if wing_skin:
			if active.metallic >= source.metallic * 0.8:
				return fail("Dark wing skins need diffuse light in both renderers: " + id)
	return true


func check_finish(id: String, mesh: Mesh) -> bool:
	var textures := {}
	var glass: Array[Color] = []
	var brightest_armor := 0.0
	var triangles := 0
	var lights := {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		triangles += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		if vertices.is_empty() or material == null or uv.size() != vertices.size():
			return fail("Missing geometry, material or UVs: " + id)
		for vertex in vertices:
			if not vertex.is_finite():
				return fail("Non-finite exported geometry: " + id)
		for channel in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_NORMAL]:
			var texture := material.get_texture(channel)
			if texture == null or texture.get_size() != Vector2(2048, 2048):
				return fail("Missing full-resolution PBR atlas: " + id)
			var texture_id := texture.get_instance_id()
			if not textures.has(texture_id) and not texture.get_image().has_mipmaps():
				return fail("Ship atlas must retain mipmaps: " + id)
			textures[texture_id] = true
		if material.get_texture(BaseMaterial3D.TEXTURE_METALLIC) != material.get_texture(BaseMaterial3D.TEXTURE_ROUGHNESS):
			return fail("Metal and roughness must share the ORM map: " + id)
		if not material.ao_enabled or material.get_texture(BaseMaterial3D.TEXTURE_AMBIENT_OCCLUSION) != material.get_texture(BaseMaterial3D.TEXTURE_ROUGHNESS):
			return fail("Cavity occlusion must share the ORM map: " + id)
		var color := surface_average(mesh, surface, BaseMaterial3D.TEXTURE_ALBEDO)
		var orm := surface_average(mesh, surface, BaseMaterial3D.TEXTURE_ROUGHNESS)
		var glazing := material.resource_name.to_lower().contains("glass") or material.resource_name.to_lower().contains("glazing")
		if glazing:
			glass.append(color)
			if color.get_luminance() > .18 or orm.g > .14 or orm.b > .05:
				return fail("Cockpit glass must retain a dark, smooth dielectric finish: " + id)
			if not material.emission_enabled or material.emission_texture != material.albedo_texture:
				return fail("Cockpit glass must retain its instrument glow: " + id)
		elif PAINT.has(material.resource_name):
			brightest_armor = maxf(brightest_armor, color.get_luminance())
			if not material.clearcoat_enabled or material.clearcoat > .20:
				return fail("Colored armor must retain its protective top coat: " + id)
			if id == "liberator" and material.resource_name == "Blue grey armor":
				# The blue alloy shares its atlas region with some painted markings.
				if orm.b < .55 or orm.g < .17 or orm.g > .40:
					return fail("Waymark needs reflective blue metal with a softened highlight.")
			elif orm.b > .32 or orm.g < .35:
				return fail("Colored armor must retain a satin painted finish: " + id)
		if material.resource_name in ["Ion blue", "Green reactor lens", "Port position light", "Starboard position light", "Tail position light"]:
			if not material.emission_enabled:
				return fail("Ship lights must preserve emission: " + id)
			if DRIVE_LENSES.has(material.resource_name) and material.emission_texture != material.albedo_texture:
				return fail("Drive lens emission must use its baked atlas: " + id)
			lights[material.resource_name] = true
	if not lights.has("Port position light") or not lights.has("Starboard position light") or not lights.has("Tail position light") or lights.size() < 4:
		return fail("Missing drive or position lights: " + id)
	if triangles > 100_000:
		return fail("Ship export exceeds its 100,000 triangle budget: " + id)
	if textures.size() != 3 or glass.is_empty():
		return fail("Each hull must share three atlases and retain cockpit glass: " + id)
	for color in glass:
		if brightest_armor > 0 and color.get_luminance() >= brightest_armor * .65:
			return fail("Cockpit glazing must contrast with colored armor: " + id)
	print("FINISH ", id, ": ", mesh.get_surface_count(), " surfaces, 3 shared maps, ", glass.size(), " glass materials")
	return true


func surface_average(mesh: Mesh, surface: int, channel: int) -> Color:
	var arrays := mesh.surface_get_arrays(surface)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var material := mesh.surface_get_material(surface) as BaseMaterial3D
	var pixels := material.get_texture(channel).get_image()
	if pixels.is_compressed():
		pixels.decompress()
	# Sample across the surface so a single chip or lit window strip cannot
	# be mistaken for the underlying material.
	var total := Color(0, 0, 0, 0)
	var triangle_count := indices.size() / 3
	var count := mini(31, triangle_count)
	for sample in count:
		var offset := 3 * mini(triangle_count - 1, int((sample + .5) * triangle_count / count))
		var point := (uv[indices[offset]] + uv[indices[offset + 1]] + uv[indices[offset + 2]]) / 3.0
		total += pixels.get_pixelv(Vector2i(point * Vector2(pixels.get_size())))
	return total / count


func fail(message: String) -> bool:
	push_error(message)
	quit(1)
	return false
