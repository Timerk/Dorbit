extends SceneTree
## Source/pack smoke check for the portable station finish and shared physics data.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var room := Node3D.new()
	root.add_child(room)
	var station := SectorVisuals.station(room, Vector3.ZERO)
	var parts := station.find_children("*", "MeshInstance3D", true, false)
	if parts.size() != 1:
		fail("Station must export one mesh without a Blender studio.")
		return
	var shape := (parts[0] as MeshInstance3D).mesh
	var bounds := shape.get_aabb()
	if shape.get_surface_count() != 15 or not bounds.size.is_equal_approx(Vector3(172.09, 285.13, 172.09)):
		fail("Station must preserve its visual extents and fifteen material surfaces.")
		return
	var triangles := 0
	var textured_surfaces := 0
	var fixture_surfaces := 0
	var bay_surfaces := 0
	var has_stencil := false
	var has_frame := false
	var has_enamel := false
	var has_glazing := false
	var drum_half_width := 0.0
	for surface in shape.get_surface_count():
		var mat := shape.surface_get_material(surface) as BaseMaterial3D
		if mat == null or not has_mipmaps(mat.ao_texture):
			fail("Station surface is missing its material or mipmapped portable occlusion map.")
			return
		var arrays := shape.surface_get_arrays(surface)
		triangles += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		# Godot can remap AO to UV1 on plain/emissive surfaces with no other map.
		var ao_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2 if mat.ao_on_uv2 else Mesh.ARRAY_TEX_UV]
		if ao_uv.size() != vertices.size():
			fail("Station surface %s is missing occlusion data (map=%s, uv2=%s, coordinates=%d/%d)." % [mat.resource_name, mat.ao_texture, mat.ao_on_uv2, ao_uv.size(), vertices.size()])
			return
		for vertex in vertices:
			if not vertex.is_finite():
				fail("Station has invalid vertex coordinates.")
				return
			if vertex.y >= 125.0 and vertex.y <= 151.0:
				drum_half_width = maxf(drum_half_width, absf(vertex.x))
		var finish := mat.resource_name.get_slice(".", 0)
		if finish == "Habitat windows":
			has_glazing = mat.emission_enabled and has_mipmaps(mat.emission_texture) and mat.emission_texture == mat.albedo_texture
			continue
		if finish in ["Cyan guidance", "Warm diffuser"]:
			fixture_surfaces += 1
			if not mat.emission_enabled or not has_mipmaps(mat.emission_texture):
				fail("Station light fixtures need a mipmapped emissive lens.")
				return
		if finish == "Hull stencil":
			has_stencil = true
			continue
		if finish == "Bay frame enamel":
			var enamel := mat.albedo_texture
			has_frame = has_mipmaps(enamel) and enamel.get_size() == Vector2(512, 1024)
			continue
		if not mat.emission_enabled or finish == "Bay cladding":
			has_enamel = has_enamel or finish == "Cobalt enamel"
			textured_surfaces += 1
			var bay := finish in ["Bay cladding", "Bay deck"]
			if bay:
				bay_surfaces += 1
				if not mat.ao_on_uv2:
					fail("Bay finishes need separate room-scale mapping and baked recess AO.")
					return
			var limit := 1024 if bay else 512
			for texture: Texture2D in [mat.albedo_texture, mat.normal_texture,
					mat.roughness_texture, mat.metallic_texture]:
				if not has_mipmaps(texture) or texture.get_width() > limit or texture.get_height() > limit:
					fail("Station surface %s is missing a budgeted, mipmapped PBR texture." % mat.resource_name)
					return
	if fixture_surfaces != 2 or not has_stencil or not has_frame:
		fail("Station is missing its guide lenses, work lights, painted glyphs or mipmapped jamb enamel.")
		return
	if not has_glazing:
		fail("Habitat and dispatch windows need the shared mipmapped emissive glazing atlas.")
		return
	if not has_enamel or textured_surfaces != 9 or bay_surfaces != 2 or triangles > 150000:
		fail("Station material or triangle budget changed (%d opaque surfaces, %d triangles)." %
			[textured_surfaces, triangles])
		return
	if drum_half_width < 45.9 or station.find_children("*", "CollisionShape3D", true, false).size() != 47:
		fail("The wide habitat drum and its collision layout must survive export.")
		return
	room.free()
	print("Station assets: %d triangles, fifteen portable finishes, mipmapped lenses and 47 collision boxes." % triangles)
	quit()


func has_mipmaps(texture: Texture2D) -> bool:
	return texture != null and texture.get_image().has_mipmaps()


func fail(message: String) -> void:
	push_error(message)
	quit(1)
