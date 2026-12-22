extends SceneTree
## Source and packed client must both carry the real geometry and portable shader.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

# One point on each exposed eave in source coordinates. The first is the
# ray through the reported flickering pixel. Both wall and skin used to hit.
const EAVES := [
	Vector3(-88.87, 21, 480.946), Vector3(-98, 17, 418.1),
	Vector3(-136, 11, 360.1), Vector3(-118, 14, 272.1),
	Vector3(-134, 11, 209.1), Vector3(-164, 6, 128.1), Vector3(-131, 9, 58.1),
	# Partition heads below the adjoining high workshop roofs.
	Vector3(-45.72, 48, 688.36), Vector3(-55, 48.96, 648.18), Vector3(-64, 48.96, 588.18),
]

# Probe inside the covers on either side of the handoff and across the
# tower floor. The old plinth was only 0.025 units below the metal strips.
const DECK := [
	Vector3(-34.8, 0.11, 754.3), Vector3(35.4, 0.11, 776.5),
	Vector3(-7.3, 0.025, -46.1), Vector3(12.4, 0.025, 2.2), Vector3(4.5, 0.025, 43.8),
]

# Source-space probes on the three workshop steps and three suspended
# module faces. A flush wall here would hide the service equipment.
const SERVICE_FACES := [
	Vector3(-78.5, 23, 589), Vector3(-69.5, 32, 654), Vector3(-60.5, 21, 702),
	Vector3(-134.5, -34, 431), Vector3(-118, -64, 451), Vector3(-103, -89, 480),
]


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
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
	if not check_surfaces(station, docks):
		return
	var totals := [0, 0, 0, 0, 0]
	var sleds := 0
	var left := 0.0
	var right := 0.0
	var guides := {}
	var bounds := AABB()
	var backs := {}
	var hits := PackedInt32Array()
	hits.resize(EAVES.size() + DECK.size())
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
		if not check_skins(vertices, indices, arrays[Mesh.ARRAY_TEX_UV], band, hits):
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
			if hi.x == lo.x and hi.y - lo.y > 20 and lo.z >= 414 and hi.z <= 747:
				for p: Vector3 in SERVICE_FACES:
					var depth := lo.x - p.x
					if depth < 0 or depth >= 8 or p.z <= lo.z or p.z >= hi.z or p.y <= lo.y or p.y >= hi.y:
						continue
					if depth < 3 or arrays[Mesh.ARRAY_TEX_UV][indices[i]].x < 4.0:
						fail("Service backing is flush or missing its finish at %s" % p)
						return
					backs[p] = true
			if lo.z < 65 and hi.y > 15 and hi.x > -25 and lo.x < 25:
				fail("Distant structure crosses the amber approach.")
				return
	if backs.size() != SERVICE_FACES.size():
		fail("Missing a permanent backing behind the service equipment.")
		return
	var samples := EAVES + DECK
	for i in samples.size():
		if hits[i] != 1:
			fail("Expected one permanent skin at %s, got %d" % [samples[i], hits[i]])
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


## The surface kit, the floor's reflection and the painted identity.
func check_surfaces(station: Node3D, docks: Node3D) -> bool:
	for part: GeometryInstance3D in docks.get_children():
		var finish := part.material_override as ShaderMaterial
		for parameter in ["kit_normals", "kit_masks", "kit_weather", "dust", "mirror"]:
			if finish == null or not finish.get_shader_parameter(parameter) is Texture:
				fail("Dock finish is missing its %s texture." % parameter)
				return false
		if (finish.get_shader_parameter("structural") == true) != (part.get_meta("band") == 0):
			fail("Only the structural frame takes joints on untagged faces.")
			return false
	# This also runs against the exported client, which leaves out the browser's plates.
	var sample := ShaderMaterial.new()
	SurfaceKit.apply(sample, false)
	var plates := sample.get_shader_parameter("kit_normals") as TextureLayered
	if plates == null or plates.get_layers() != 3 or plates.get_width() != 2048:
		fail("The kit needs three full-size plate sheets.")
		return false
	var paint := station.get_node_or_null("StationFittings/Markings") as MeshInstance3D
	if paint == null or not (paint.get_parent() as Node3D).transform.is_equal_approx(docks.transform):
		fail("Painted markings must share the docks' coordinates.")
		return false
	if paint.mesh.get_surface_count() != 1 or paint.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
			or not paint.find_children("*", "CollisionObject3D", true, false).is_empty():
		fail("Markings are one shadowless draw without collision.")
		return false
	var sheet := Rect2(Vector2.ZERO, StationMarkings.SHEET.get_size())
	for mark: Array in StationMarkings.MARKS:
		if not sheet.encloses(StationMarkings.REGIONS[mark[0]]) or not (mark[2] as Vector3).is_normalized():
			fail("Marking %s leaves its sheet or its face." % mark[0])
			return false
	return true


func check_skins(vertices: PackedVector3Array, indices: PackedInt32Array,
		finish: PackedVector2Array, band: int, hits: PackedInt32Array) -> bool:
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var deck := a.y > -0.3 and a.y < 0.2 and (a.z < 65 or a.z > 740)
		if not deck and (a.x > -40 or a.y < 5 or a.y > 49 or a.z > 750):
			continue
		var b := vertices[indices[i + 1]]
		var c := vertices[indices[i + 2]]
		if absf(b.y - a.y) > 0.001 or absf(c.y - a.y) > 0.001:
			continue
		var samples := DECK if deck else EAVES
		for j in samples.size():
			var p: Vector3 = samples[j]
			var clearance := 0.25 if deck and p.z < 65 else 0.001
			if absf(p.y - a.y) < clearance and Geometry2D.point_is_inside_triangle(
					Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)):
				var tag := 10.0 if deck and p.z > 740 else 4.0
				var surface := finish[indices[i]]
				if deck and p.z < 65 and surface.y < 0.6:
					fail("Tower floor at %s lost its satin finish." % p)
					return false
				if band != 0 or surface.x < tag or absf(p.y - a.y) > 0.001:
					fail("Missing finish or competing surface at %s (height %s)" % [p, a.y])
					return false
				hits[j + (EAVES.size() if deck else 0)] += 1
	return true


func fail(message: String) -> void:
	push_error(message)
	quit(1)
