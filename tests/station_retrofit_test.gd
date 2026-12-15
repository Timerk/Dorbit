extends SceneTree
## Check each sector independently against the actual Outpost 01 physics boxes.

var envelope: Array[AABB] = []


func _initialize() -> void:
	var room := Node3D.new()
	var station := SectorVisuals.station(room, Vector3.ZERO, false)
	for body: StaticBody3D in station.get_children():
		var size := (body.get_child(0).shape as BoxShape3D).size
		# Match the station's existing 25 cm trim allowance.
		envelope.append(AABB(body.position - size / 2, size).grow(.251))
	room.free()

	var parent := Node3D.new()
	StationRetrofit.decorate(parent, PackedByteArray([0, 0, 0, 0]))
	if parent.get_child_count():
		fail("Unstarted sectors changed the original station.")
		return
	parent.free()
	var triangles := 0
	for sector in 4:
		var stages := PackedByteArray([0, 0, 0, 0])
		var meshes: Array[Mesh] = []
		for stage in [1, 2, 3]:
			stages[sector] = stage
			var holder := Node3D.new()
			StationRetrofit.decorate(holder, stages)
			if holder.get_child_count() != 1 or not holder.get_child(0) is MeshInstance3D:
				fail("Expected one visual addition.")
				return
			var mesh := (holder.get_child(0) as MeshInstance3D).mesh
			holder.free()
			if mesh.get_surface_count() != 2 or not enclosed(mesh.get_faces()):
				fail("Sector %d stage %d has invalid retrofit geometry." % [sector, stage])
				return
			meshes.append(mesh)
		if meshes[0].get_faces().size() >= meshes[1].get_faces().size():
			fail("Construction must leave room for finished equipment.")
			return
		if meshes[1].get_faces() != meshes[2].get_faces() or lamps(meshes[1]) == lamps(meshes[2]):
			fail("Disruption should change illumination and preserve installed hardware.")
			return
		triangles += meshes[1].get_faces().size() / 3
	var complete := StationRetrofit.new().build(PackedByteArray([2, 2, 2, 2]))
	if complete.get_surface_count() != 2 or complete.get_faces().size() != triangles * 3:
		fail("The four additions must share the same two surfaces.")
		return
	var paint := complete.surface_get_material(0) as StandardMaterial3D
	var light := complete.surface_get_material(1) as StandardMaterial3D
	if not paint.normal_enabled or not paint.normal_texture or not paint.roughness_texture \
			or not paint.metallic_texture or not light.emission_enabled:
		fail("Missing hull relief, material finish or illuminated lenses.")
		return
	print("Station retrofit passed with %d triangles across four sectors." % triangles)
	if DisplayServer.get_name() == "headless":
		quit()
	else:
		inspect_station.call_deferred()


func inspect_station() -> void:
	root.msaa_3d = Viewport.MSAA_4X
	var room := Node3D.new()
	root.add_child(room)
	SectorVisuals.environment_lighting(room)
	SectorVisuals.station(room, Vector3.ZERO)
	StationRetrofit.decorate(room, PackedByteArray([2, 2, 2, 2]))
	var camera := Camera3D.new()
	room.add_child(camera)
	camera.fov = 52
	var output := "res://build/validation/retrofit"
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		output += "-gl"
	DirAccess.make_dir_recursive_absolute(output)
	for view in [
		["upper", Vector3(30, 176, 75), Vector3(0, 157, 2)],
		["lower", Vector3(-53, 14, 89), Vector3(0, 1, 0)],
		["sensor", Vector3(18, 149, 40), Vector3(11.5, 146.6, 27)],
		["rack", Vector3(-34, 5, 32), Vector3(-23.5, -2, 8)],
		["jacket", Vector3(42, -24, 26), Vector3(33, -29.5, 7)],
		["dish", Vector3(1, 181, 26), Vector3(-8.5, 170, 7)]
	]:
		camera.look_at_from_position(view[1], view[2])
		for i in 6:
			await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(output.path_join(view[0] + ".png")) != OK:
			fail("Cannot save " + view[0])
			return
	quit()


func enclosed(vertices: PackedVector3Array) -> bool:
	for i in range(0, vertices.size(), 3):
		var bounds := AABB(vertices[i], Vector3.ZERO).expand(vertices[i + 1]).expand(vertices[i + 2])
		var inside := false
		for box in envelope:
			if box.encloses(bounds):
				inside = true
				break
		if not inside:
			push_error("Outside Outpost 01 collision envelope: %s" % bounds)
			return false
	return not vertices.is_empty()


func lamps(mesh: Mesh) -> PackedColorArray:
	return mesh.surface_get_arrays(1)[Mesh.ARRAY_COLOR]


func fail(message: String) -> void:
	push_error(message)
	quit(1)
