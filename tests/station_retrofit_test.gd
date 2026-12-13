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
	print("Station retrofit passed with %d triangles across four sectors." % triangles)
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
