extends SceneTree
## Source and packed client must both carry the real geometry and portable shader.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var room := Node3D.new()
	root.add_child(room)
	var station := SectorVisuals.station(room, Vector3.ZERO)
	var docks := station.get_node_or_null("TidalDocks") as Node3D
	if docks == null or not docks.position.is_equal_approx(Vector3(0, -6, -282)) \
			or not docks.scale.is_equal_approx(Vector3.ONE * 0.4):
		fail("Dock coordinates must match the metre-scale collision manifest.")
		return
	var totals := [0, 0, 0, 0, 0]
	var sleds := 0
	var left := 0.0
	var right := 0.0
	var guides := {}
	var bounds := AABB()
	for part: GeometryInstance3D in docks.get_children():
		var material := part.material_override as ShaderMaterial
		if not material or not material.shader:
			fail("Dock batch lost its portable finish.")
			return
		if part is MultiMeshInstance3D:
			sleds += part.multimesh.instance_count
			for i in part.multimesh.instance_count:
				var p: Vector3 = part.multimesh.get_instance_transform(i).origin
				# The dummy renderer does not retain instance buffers.
				if DisplayServer.get_name() != "headless" and (p.z < 60 or p.z > 730 or (p.x > -32 and p.x < -19)):
					fail("Cargo sled outside the apron or on the departure lane.")
					return
			continue
		var mesh: Mesh = part.mesh
		var band: int = part.get_meta("band")
		if mesh.get_surface_count() != 1 or part.visibility_range_end != StationOperations.DISTANCES[band]:
			fail("Each group must draw once and keep its culling range.")
			return
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		totals[band] += indices.size() / 3
		if vertices.size() != colors.size() or vertices.size() != arrays[Mesh.ARRAY_TEX_UV].size() \
				or vertices.size() != arrays[Mesh.ARRAY_TEX_UV2].size():
			fail("A fitting lost reflectance, emission or metal response.")
			return
		if band != 0:
			continue
		bounds = bounds.merge(docks.transform * mesh.get_aabb())
		for i in vertices.size():
			var p := vertices[i]
			if p.z < 60:
				if p.x < 0:
					left = maxf(left, p.y)
				else:
					right = maxf(right, p.y)
			if absf(absf(p.x) - 36) < 4 and p.y > 55 and colors[i].a > 0.6 and colors[i].r > 0.9:
				guides[signf(p.x)] = true
		# Check triangles, including plates whose vertices lie outside the gap.
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i+1]]
			var c := vertices[indices[i+2]]
			var lo := a.min(b).min(c)
			var hi := a.max(b).max(c)
			if lo.z < 65 and hi.y > 15 and hi.x > -25 and lo.x < 25:
				fail("Distant structure crosses the amber approach.")
				return
	if bounds.size.x < 450 or bounds.size.z < 380 or bounds.position.y > -78 \
			or left < 200 or right < left + 100 or guides.size() != 2:
		fail("Lost tower, guide, apron or keel at distance: %s %s %s %s" % [bounds, left, right, guides])
		return
	if sleds != 22 or docks.get_child_count() > 56 or totals[0] > 125000 or totals.min() <= 0:
		fail("Unexpected station traffic or geometry budget: %s, %s" % [sleds, totals])
		return
	room.free()
	print("Twin Tidal Docks triangles by detail band: ", totals, ", hover transports: ", sleds)
	quit()


func fail(message: String) -> void:
	push_error(message)
	quit(1)
