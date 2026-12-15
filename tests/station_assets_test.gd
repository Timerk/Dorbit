extends SceneTree
## Source/pack smoke check for the portable station finish and shared physics data.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	# Material inspection can discard the entire station before _ready.
	var preview := StationOperations.new()
	var traffic := preview.lighter
	preview.free()
	if is_instance_valid(traffic):
		fail("An unmounted station left a freight craft behind.")
		return
	var room := Node3D.new()
	root.add_child(room)
	var station := SectorVisuals.station(room, Vector3.ZERO)
	var parts := station.find_children("*", "MeshInstance3D", true, false)
	parts.erase((station.get_node("StationOperations") as StationOperations).lighter)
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
	var supported_corners := {}
	var approach_light_ends := {}
	for surface in shape.get_surface_count():
		var mat := shape.surface_get_material(surface) as BaseMaterial3D
		if mat == null or not has_mipmaps(mat.ao_texture):
			fail("Station surface is missing its material or mipmapped portable occlusion map.")
			return
		var arrays := shape.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		triangles += indices.size() / 3
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var finish := mat.resource_name.get_slice(".", 0)
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i+1]]
			var c := vertices[indices[i+2]]
			var lo := a.min(b).min(c)
			var hi := a.max(b).max(c)
			# Test triangle bounds so even a span with both ends on solid
			# hulls cannot bridge a flyable slot in the exported mesh.
			if lo.y < 17.65 and hi.y > 11.35 and lo.x < 15.5 and hi.x > -15.5:
				fail("Station mesh obstructs the passage above the launch bay.")
				return
			if lo.y < 35.7 and hi.y > 20.3 and lo.x < 12.7 and hi.x > -12.7 and hi.z > -10.7:
				fail("Freight fittings must keep the upper bay open to the rear shutter.")
				return
			# The shelf and lift share a right-angle recess above the opening.
			if hi.z > 15.8 and lo.x < 2.5 and hi.y > 42.9 and ( \
					(hi.x > -14.4 and lo.y < 54.4) or (hi.x > -4.3 and lo.y < 114.3)):
				fail("The station skin intersects the loading rack or hoist at %s to %s." % [lo, hi])
				return
			if lo.y < 37.5 and hi.y > -10.7 and ((lo.x < 20.0 and hi.x > 15.6)
					or (lo.x < -15.6 and hi.x > -20.0)):
				fail("Station mesh obstructs a passage beside the launch bay.")
				return
			if lo.y < -12.0 and hi.y > -12.0 and lo.x < 15.5 and hi.x > -15.5:
				if lo.x < -15.24 or hi.x > 15.24 or lo.z < -14.24 or hi.z > 14.24:
					fail("Cradle extends outside the protected overlap of the hub and deck.")
					return
				# Ties deep under the deck disappear behind the sill on departure.
				var center := (lo + hi) * 0.5
				if lo.y < -12.7 and hi.y > -11.3 and absf(center.x) > 6 and absf(center.z) > 12.5:
					supported_corners[Vector2(signf(center.x), signf(center.z))] = true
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
			if (finish == "Amber navigation" and mat.emission_enabled and vertex.z > 14.5
					and absf(vertex.x) >= 13 and absf(vertex.x) <= 15 and 2 < absf(vertex.y) and absf(vertex.y) < 5):
				approach_light_ends[Vector2(signf(vertex.x), signf(vertex.y))] = true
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
	if supported_corners.size() != 4:
		fail("All four launch deck corners need ties to the power hub.")
		return
	if approach_light_ends.size() != 4:
		fail("The numbered service bay needs an amber approach light on each jamb.")
		return
	if not has_enamel or textured_surfaces != 9 or bay_surfaces != 2 or triangles > 150000:
		fail("Station material or triangle budget changed (%d opaque surfaces, %d triangles)." %
			[textured_surfaces, triangles])
		return
	if drum_half_width < 45.9 or station.find_children("*", "CollisionShape3D", true, false).size() != 47:
		fail("The wide habitat drum and its collision layout must survive export.")
		return
	if not check_service_traffic(station):
		return
	room.free()
	print("Station assets: %d triangles, fifteen portable finishes, mipmapped lenses and 47 collision boxes." % triangles)
	quit()


func check_service_traffic(station: Node3D) -> bool:
	var ops := station.get_node("StationOperations") as StationOperations
	var top := StationOperations.lift_height(6.0)
	var bottom := StationOperations.lift_height(16.0)
	if top - bottom < 55.0 or top != StationOperations.lift_height(6.8) \
			or bottom != StationOperations.lift_height(15.2) \
			or StationOperations.lift_height(0.0) != StationOperations.lift_height(20.0):
		fail("The freight lift must dwell at both landings and loop without jumping.")
		return false
	var inner := StationOperations.sled_position(0.0)
	var outer := StationOperations.sled_position(5.0)
	if outer - inner < 15.0 or ops.parts[ops.starboard].basis.x.length() < 3.9:
		fail("The radiator sled must cross the cooling bank and the wide pod must face the launch turn.")
		return false
	var staged := StationOperations.transfer_position(6.0)
	var feeding := StationOperations.transfer_position(9.0)
	var locked := StationOperations.transfer_position(16.0)
	if not check_freight_exchange(ops):
		return false
	if ops.cross_slide - ops.feeder < 2 or ops.sled - ops.cross_slide < 2:
		fail("The side feed and rear traverse each need a load and a locking shoe.")
		return false
	if staged.y - locked.y < 17.0 or locked.x - staged.x < 5.9 \
			or feeding.y > staged.y - 3.0 or feeding.x != staged.x \
			or locked != StationOperations.transfer_position(15.3) \
			or locked != StationOperations.transfer_position(16.7) \
			or StationOperations.transfer_position(0.0) != StationOperations.transfer_position(20.0):
		fail("Feed the upper bay before traversing, lock at the low stop and loop with the hoist.")
		return false

	# Check the entire swept box of each moving part against one existing
	# collider, with the same trim allowance as build_station.py.
	var boxes: Array[AABB] = []
	for collider: CollisionShape3D in station.find_children("*", "CollisionShape3D", true, false):
		var size := (collider.shape as BoxShape3D).size
		boxes.append(AABB(collider.global_position - size * 0.5, size).grow(0.28))
	if not check_pumps(ops, boxes) or not check_tender(ops) or not check_crew_tram(ops) \
			or not check_coolant_shuttle(ops) or not check_lighter(ops, boxes):
		return false
	var control_decks := 0
	for i in ops.lift:
		if ops.finishes[i].a != StationOperations.CONTROL_ROOM:
			continue
		var glass := ops.parts[i] * ops.multimesh.mesh.get_aabb()
		if glass.position.y < 36.0 or glass.size.y < 1.5 or glass.size.x < 7.0:
			fail("A control deck must stay within the freight roof or hoist housing.")
			return false
		control_decks += 1
	if control_decks != 3:
		fail("The freight roof and the two hoist decks need their watch windows.")
		return false
	var panes: Array[AABB] = []
	for i in range(ops.facade_end, ops.shoes):
		var start := Vector3.ZERO
		var finish := Vector3.ZERO
		if i >= ops.starboard:
			start = Vector3.UP * StationOperations.inspection_height(0.0)
			finish = Vector3.UP * StationOperations.inspection_height(5.0)
		elif i >= ops.tender:
			var axis := 1 if i >= ops.consignment else 0
			start = Vector3.UP * StationOperations.tender_position(StationOperations.ARM_TIME)[axis]
			finish = Vector3.UP * StationOperations.tender_position(StationOperations.PIER_TIME)[axis]
		elif i >= ops.shuttle:
			var axis := 1 if i >= ops.shuttle_load else 0
			start = Vector3.RIGHT * StationOperations.shuttle_position(5.0)[axis]
			finish = Vector3.RIGHT * StationOperations.shuttle_position(0.0)[axis]
		elif i >= ops.sled:
			start = Vector3.RIGHT * inner
			finish = Vector3.RIGHT * outer
		elif i >= ops.cross_slide:
			start = Vector3.RIGHT * staged.x
			finish = Vector3.RIGHT * locked.x
		elif i >= ops.feeder:
			start = Vector3.BACK * staged.y
			finish = Vector3.BACK * locked.y
		elif i >= ops.freight:
			start = StationOperations.freight_offset(16.0)
			finish = StationOperations.freight_offset(6.0)
		elif i >= ops.lift:
			start = Vector3.UP * bottom
			finish = Vector3.UP * top
		elif i >= ops.tram and i < ops.tram_end:
			finish = Vector3.RIGHT * (StationOperations.TRAM_OUT - StationOperations.TRAM_IN)
		var mesh_bounds := ops.multimesh.mesh.get_aabb()
		var first := ops.parts[i].translated(start) * mesh_bounds
		var last := ops.parts[i].translated(finish) * mesh_bounds
		var swept := first.merge(last)
		if not ops.multimesh.custom_aabb.encloses(swept) or not boxes.any(func(box: AABB): return box.encloses(swept)):
			fail("Station hardware %d travels outside its collision or rendering envelope." % i)
			return false
		if ops.finishes[i].a == StationOperations.SORTING_LINE:
			panes.append(swept)
		if i >= ops.feeder and i < ops.sled:
			if swept.end.x > -12.7 and swept.end.z > -10.7:
				fail("A transfer carrier enters the flyable upper bay.")
				return false
			# One fixed rail must support the whole stroke, including both stops.
			var supported := false
			for j in range(ops.facade_end, ops.lift):
				var rail := ops.parts[j] * mesh_bounds
				if rail.intersects(first) and rail.intersects(last):
					supported = true
					break
			if not supported:
				fail("A transfer carrier runs off its rail.")
				return false
	return check_gantry(ops, panes)


func check_gantry(ops: StationOperations, panes: Array[AABB]) -> bool:
	if panes.size() != 2 or panes[0].end.z > -10.7 or panes[1].end.z > -10.7 \
			or not panes[0].end.is_equal_approx(Vector3(panes[1].position.x, panes[1].end.y, panes[1].end.z)) \
			or panes[0].size.x + panes[1].size.x < 25.0 or panes[1].size.y < 15.0:
		fail("The gantry needs a continuous span over the door and a full-height unloading area.")
		return false
	for i in range(ops.cross_slide, ops.sled):
		var carrier := ops.parts[i] * ops.multimesh.mesh.get_aabb()
		var travel := Vector3.RIGHT * (StationOperations.CROSS_RIGHT - StationOperations.CROSS_LEFT)
		carrier.position.x += StationOperations.CROSS_LEFT
		carrier.size += travel
		if panes[0].intersects(carrier) or panes[1].intersects(carrier):
			fail("The traverse must clear both panes of the sorting line.")
			return false
	var last := StationOperations.gantry_position(0.0)
	var drop := StationOperations.gantry_position(4.8)
	if last.x > -18.0 or drop.x < 3.9 or last.y - drop.y < 6.0 \
			or not is_equal_approx(drop.y - 2.1, StationOperations.PALLET_CENTER) \
			or drop.w > 0.001 or StationOperations.gantry_position(5.15).w < 0.999:
		fail("Carry the pallet across the gallery and release it at the trailer bed.")
		return false
	for tick in range(1, 601):
		var pose := StationOperations.gantry_position(tick / 60.0)
		if pose.y < StationOperations.GANTRY_HIGH and pose.x != drop.x:
			fail("Raise the spreader before travelling across the door.")
			return false
		if pose.w > 0.0 and pose.w < 1.0 and pose.y != drop.y:
			fail("The locks may open only when the load is supported.")
			return false
		if pose.y < 1.0 and pose.z != drop.x:
			fail("The tug must wait for the crane to clear the pallet.")
			return false
		if Vector2(pose.x, pose.y).distance_to(Vector2(last.x, last.y)) > 0.21 \
				or (absf(pose.z - last.z) > 0.25 and absf(pose.z) < 18.0):
			fail("The gantry and trailer must stay continuous in view.")
			return false
		last = pose
	if not last.is_equal_approx(StationOperations.gantry_position(0.0)):
		fail("The gantry must pick up the next load offscreen.")
		return false
	return true


func check_lighter(ops: StationOperations, boxes: Array[AABB]) -> bool:
	var craft := ops.lighter
	var lamp := craft.spill
	if not lamp.distance_fade_enabled or lamp.distance_fade_begin < 350.0 \
			or lamp.distance_fade_length <= 0.0 \
			or lamp.distance_fade_begin + lamp.distance_fade_length > StationOperations.RANGE:
		fail("Keep the full work light on approach and fade it out with the pier machinery.")
		return false
	var hull := craft.mesh.get_aabb()
	if hull.size.x < 29.0 or hull.size.y < 15.0 or craft.mesh.get_surface_count() != 1 \
			or craft.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		fail("The port lighter needs a full silhouette in one shadowless draw.")
		return false
	var arrays := craft.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var finishes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var cargo := Rect2()
	var roof_lamps := {}
	for i in vertices.size():
		if finishes[i].x == craft.Finish.LAMP and vertices[i].y > 8.0:
			roof_lamps[signf(vertices[i].x - 9.6)] = true
			if absf(vertices[i].x - 9.6) < 1.0:
				fail("Keep the ventilation trunk between the lighter's roof lamps clear.")
				return false
		if finishes[i].x == craft.Finish.BOX and normals[i].z > 0.99 and vertices[i].z > 0.0:
			var point := Vector2(vertices[i].x, vertices[i].y)
			cargo = cargo.expand(point) if cargo != Rect2() else Rect2(point, Vector2.ZERO)
	if roof_lamps.size() != 2:
		fail("Both sides of the lighter's roof need work lamps.")
		return false
	if cargo.size.x < 16 or cargo.size.y < 7 or cargo.end.y > 0:
		fail("The slung cargo must present a broad face to inbound pilots.")
		return false
	var start := craft.transform
	var previous := start
	var span := AABB(start.origin, Vector3.ZERO)
	var pier_lit := false
	var wing_lit := false
	for tick in range(1, 1201):
		craft.travel(tick / 1200.0)
		var bounds := craft.transform * hull
		if bounds.end.x > -32.0 or boxes.any(func(box: AABB): return box.intersects(bounds)):
			fail("The lighter must fly clear of the port pier, tower and wing at tick %d." % tick)
			return false
		if previous.origin.distance_to(craft.position) > 0.21:
			fail("The laden lighter must move smoothly through the turn.")
			return false
		previous = craft.transform
		span = span.expand(craft.position)
		if craft.spill.light_energy > 5.0:
			var source := craft.spill.global_position
			pier_lit = pier_lit or source.distance_to(Vector3(-40, 43, 1)) < 4.0
			wing_lit = wing_lit or source.distance_to(Vector3(-66, -23.5, 5)) < 4.0
	if not start.is_equal_approx(craft.transform) or span.size.y < 45 or span.size.z < 10 \
			or not pier_lit or not wing_lit:
		fail("The service run must close and carry light onto both the pier and the wing.")
		return false
	return true


func check_crew_tram(ops: StationOperations) -> bool:
	var inner := StationOperations.tram_position(9.0)
	var outer := StationOperations.tram_position(4.0)
	if inner - outer < 20.0 or inner != StationOperations.tram_position(9.3) \
			or outer != StationOperations.tram_position(4.3):
		fail("The crew tram must cross the arm and dwell at both stops.")
		return false
	var last := StationOperations.tram_position(0.0)
	for tick in range(1, 1201):
		var x := StationOperations.tram_position(tick / 60.0)
		if x < outer or x > inner or absf(x - last) > 0.14:
			fail("The crew tram jumps or travels past the end stops.")
			return false
		last = x
	if not is_equal_approx(last, StationOperations.tram_position(0.0)):
		fail("The crew tram must loop continuously when the station clock wraps.")
		return false
	var cars := 0
	var mesh_bounds := ops.multimesh.mesh.get_aabb()
	for i in range(ops.tram, ops.tram_end):
		if ops.finishes[i].a != StationOperations.TRAM:
			continue
		cars += 1
		var car := ops.parts[i] * mesh_bounds
		var rails := 0
		for j in range(ops.facade_end, ops.tram):
			var rail := ops.parts[j] * mesh_bounds
			if ops.finishes[j].a == StationOperations.GUIDE and rail.intersects(car) \
					and rail.position.x <= car.position.x + outer - inner and rail.end.x >= car.end.x:
				rails += 1
		if rails != 2 or car.size.y < 2.4:
			fail("Every occupied car must ride both guides for the entire crossing.")
			return false
	if cars < 2:
		fail("A coupled pair must cross the arm together.")
		return false
	return true


func check_coolant_shuttle(ops: StationOperations) -> bool:
	var inner := StationOperations.shuttle_position(5.0)
	var outer := StationOperations.shuttle_position(0.0)
	var mesh_bounds := ops.multimesh.mesh.get_aabb()
	var drum := ops.parts[ops.shuttle_load] * mesh_bounds
	if outer.x - inner.x < 15.0 or outer.y - inner.y < 20.0 \
			or drum.size.x < 8.5 or drum.size.y < 7 or drum.end.x + outer.y < 49.5 \
			or ops.finishes[ops.shuttle_load].a != StationOperations.CANISTER:
		fail("The shuttle must carry the pressure drum to the outer cooling bank.")
		return false
	var closed := AABB(drum.position + Vector3.RIGHT * (inner.y - inner.x), drum.size)
	var extended := AABB(drum.position + Vector3.RIGHT * (outer.y - outer.x), drum.size)
	var rams := 0
	for i in range(ops.shuttle, ops.shuttle_load):
		var part := ops.parts[i] * mesh_bounds
		if ops.finishes[i].a == StationOperations.GUIDE:
			if part.intersects(closed) and part.intersects(extended) and part.end.z < drum.end.z:
				rams += 1
		elif ops.finishes[i].a == StationOperations.CREW_DECK and part.intersects(closed):
			fail("The retracted drum obstructs the cab.")
			return false
	if rams != 2:
		fail("Both rams must stay engaged behind the drum through the full stroke.")
		return false
	var last := outer
	for tick in range(1, 601):
		var pose := StationOperations.shuttle_position(tick / 60.0)
		if pose.x < inner.x or pose.x > outer.x or pose.y < inner.y or pose.y > outer.y \
				or pose.distance_to(last) > 0.18 \
				or (pose.x != outer.x and not is_equal_approx(pose.y - pose.x, inner.y - inner.x)):
			fail("Brake at the end of the guideway before extending the coolant drum.")
			return false
		last = pose
	if not last.is_equal_approx(outer):
		fail("The cooling cycle must wrap without a jump.")
		return false
	return true


func check_tender(ops: StationOperations) -> bool:
	var arm := StationOperations.tender_position(StationOperations.ARM_TIME)
	var pier := StationOperations.tender_position(StationOperations.PIER_TIME)
	if pier.x - arm.x < 40.0 or arm.x - arm.y < 5.0 or pier.y - pier.x < 5.0 \
			or arm != StationOperations.tender_position(StationOperations.ARM_TIME + 0.4) \
			or pier != StationOperations.tender_position(StationOperations.PIER_TIME + 0.4):
		fail("The tender must dwell with its cargo extended at the wing and the pier.")
		return false
	var mesh_bounds := ops.multimesh.mesh.get_aabb()
	var load_box := ops.parts[ops.consignment] * mesh_bounds
	if load_box.size.x < 4.9 or load_box.size.y < 12.0 or load_box.size.z < 1.5 \
			or ops.parts[ops.tender].basis.y.length() < 21.0:
		fail("The tender needs a full pressure drum between long outboard bogies.")
		return false
	for i in range(ops.tender, ops.consignment):
		var part := ops.parts[i] * mesh_bounds
		var supported := false
		for j in range(ops.tender_track, ops.shelf):
			var rail := ops.parts[j] * mesh_bounds
			if rail.size.y > 55.0 and rail.position.x < part.get_center().x \
					and rail.end.x > part.get_center().x and rail.position.y <= arm.x + part.position.y \
					and rail.end.y >= pier.x + part.end.y:
				supported = true
				break
		if not supported or part.intersects(load_box):
			fail("The tender must straddle the load and stay on its track through both stops.")
			return false
	var last := StationOperations.tender_position(0.0)
	for tick in range(1, 1201):
		var pose := StationOperations.tender_position(tick / 60.0)
		if pose.x < arm.x or pose.x > pier.x or pose.y < arm.y or pose.y > pier.y \
				or (pose.x != pose.y and pose.x != arm.x and pose.x != pier.x) \
				or pose.distance_to(last) > 0.27:
			fail("The tender must stop before unloading and reverse without a jump.")
			return false
		last = pose
	if not last.is_equal_approx(StationOperations.tender_position(0.0)):
		fail("The service run must loop with the hoist.")
		return false
	return true


func check_pumps(ops: StationOperations, boxes: Array[AABB]) -> bool:
	if ops.wheels.size() != StationOperations.PUMP_TURNS.size():
		fail("Each pump needs a drive ratio.")
		return false
	var mesh_bounds := ops.multimesh.mesh.get_aabb()
	for index in ops.wheels.size():
		var first := ops.wheels[index]
		var mount := ops.parts[first]
		var axis := mount.basis.z.normalized()
		var hub := ops.parts[first + 4] * mesh_bounds
		var cycle := StationOperations.pump_angle(index, StationOperations.HOIST_PERIOD)
		if not hub.intersects(mount * mesh_bounds) or absf(cycle) < 6.0 \
				or not Basis(axis, cycle).is_equal_approx(Basis.IDENTITY):
			fail("The pump needs a seated hub and a whole number of turns per cycle.")
			return false
		for i in range(first + 1, first + 4):
			var blade := ops.parts[i]
			# The half diagonal sweeps a circle in the plane of the bearing.
			var diameter := (blade.basis.x + blade.basis.y).length()
			var size := (Vector3.ONE - axis.abs()) * diameter + blade.basis.z.abs()
			var swept := AABB(blade.origin - size * 0.5, size)
			if not hub.has_point(blade.origin) or diameter >= mount.basis.x.length() \
					or not ops.multimesh.custom_aabb.encloses(swept) \
					or not boxes.any(func(box: AABB): return box.encloses(swept)):
				fail("A pump vane leaves its hub, bearing or collision envelope.")
				return false
	return true


func check_freight_exchange(ops: StationOperations) -> bool:
	var dock := StationOperations.freight_offset(16.0)
	var lifted := StationOperations.freight_offset(6.0)
	var shell := ops.parts[ops.freight] * ops.multimesh.mesh.get_aabb()
	if shell.size.z < 2.5 or shell.size.x < 5.0 or shell.size.y < 7.5 \
			or lifted.x - dock.x < 9.0 or lifted.y - dock.y < 55.0:
		fail("Carry a full-depth freight module from the loading rack up the station.")
		return false
	var module := shell
	for i in range(ops.freight + 1, ops.feeder):
		module = module.merge(ops.parts[i] * ops.multimesh.mesh.get_aabb())
	var platform := ops.parts[ops.lift + 1] * ops.multimesh.mesh.get_aabb()
	var shelf := ops.parts[ops.shelf] * ops.multimesh.mesh.get_aabb()
	var jaw := ops.parts[ops.clamp_jaw] * ops.multimesh.mesh.get_aabb()
	if not is_equal_approx(module.position.y, platform.end.y) \
			or not is_equal_approx(shelf.end.x, platform.position.x) \
			or not is_equal_approx(shelf.end.y, dock.y + platform.end.y) \
			or dock.x + module.position.x < shelf.position.x \
			or lifted.x + module.end.x > platform.end.x \
			or not is_equal_approx(module.end.y, jaw.position.y) \
			or StationOperations.jaw_lift(16.0) < 0.6:
		fail("The container needs a supporting deck, a closing jaw and clearance during loading.")
		return false
	var last := dock
	for tick in range(1, 1201):
		var time := 16.0 + tick / 60.0
		var offset := StationOperations.freight_offset(time)
		var height := StationOperations.lift_height(time)
		var opening := StationOperations.jaw_lift(time)
		if (height > dock.y and opening > 0.0) or (offset.x < lifted.x and opening < 0.6):
			fail("Clamps must clear the load before traversing and close before the carriage moves.")
			return false
		if absf(offset.y - height) > 0.001 or offset.distance_to(last) > 0.25 \
				or (height > dock.y and offset.x != lifted.x):
			fail("The load must lock into the cradle before lifting and stay attached through reversal.")
			return false
		last = offset
	if not last.is_equal_approx(dock):
		fail("The cargo handoff must close without a visible reset.")
		return false
	return true


func has_mipmaps(texture: Texture2D) -> bool:
	return texture != null and texture.get_image().has_mipmaps()


func fail(message: String) -> void:
	push_error(message)
	quit(1)
