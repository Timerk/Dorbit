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
	if shape.get_surface_count() != 8 or not bounds.size.is_equal_approx(Vector3(170.32, 293.625, 170.32)):
		fail("Station must preserve its visual extents and eight material surfaces.")
		return
	var triangles := 0
	var textured_surfaces := 0
	for surface in shape.get_surface_count():
		var mat := shape.surface_get_material(surface) as BaseMaterial3D
		if mat == null or mat.ao_texture == null:
			fail("Station surface is missing its material or portable occlusion map.")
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
		if not mat.emission_enabled:
			textured_surfaces += 1
			for texture: Texture2D in [mat.albedo_texture, mat.normal_texture,
					mat.roughness_texture, mat.metallic_texture]:
				if texture == null or texture.get_width() > 512 or texture.get_height() > 512:
					fail("Station surface %s is missing a budgeted PBR texture." % mat.resource_name)
					return
	if textured_surfaces != 5 or triangles > 150000:
		fail("Station material or triangle budget changed (%d opaque surfaces, %d triangles)." %
			[textured_surfaces, triangles])
		return
	if station.find_children("*", "CollisionShape3D", true, false).size() != 53:
		fail("Station collision manifest is missing from the pack.")
		return
	room.free()
	print("Station assets: %d triangles, eight portable finishes, PBR and AO maps, and 53 collision boxes." % triangles)
	quit()


func fail(message: String) -> void:
	push_error(message)
	quit(1)
