extends SceneTree
## Ion drive placement, local thrust feedback and remote motion inference.

const STEP: float = 1.0 / 60.0

var failures: int = 0


class FlightScene extends Sector:
	func _ready() -> void:
		pass # Only the owner and its presentation settings are needed here.


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func fly(pilot: Pilot, seconds: float, speed: Callable) -> void:
	# Drive the exhaust directly so the result does not depend on frame timing.
	var elapsed := 0.0
	while elapsed < seconds:
		elapsed += STEP
		pilot.global_position += -pilot.global_basis.z * float(speed.call(elapsed)) * STEP
		pilot.exhaust._process(STEP)


## Largest distance of a trail point from the straight line aft of its head.
func trail_bend(exhaust: ShipExhaust, line: PackedVector3Array) -> float:
	var aft := exhaust.global_basis.z.normalized()
	var widest := 0.0
	for point in line:
		var offset := point - line[0]
		widest = maxf(widest, (offset - aft * offset.dot(aft)).length())
	return widest


func check_trails(pilot: Pilot) -> void:
	var exhaust := pilot.exhaust
	var radius := exhaust.nozzles[0].w
	fly(pilot, 1.0, func(_t: float) -> float: return 0.0)
	var idle_reach := exhaust.centerlines[0][0].distance_to(exhaust.centerlines[0][-1]) if not exhaust.centerlines.is_empty() else 0.0
	check(exhaust.centerlines.size() == exhaust.nozzles.size(), "Every nozzle draws a trail")
	pilot.boosting = true
	fly(pilot, 1.0, func(_t: float) -> float: return 83.0)
	var line: PackedVector3Array = exhaust.centerlines[0]
	var reach := line[0].distance_to(line[-1])
	check(reach > idle_reach * 3.0 and reach > radius * 40.0, "Boosting stretches the trail well beyond the idle glow")
	check(reach < radius * 100.0, "The boost trail stays a short wisp, not a beam across the screen")
	check(reach < exhaust.trail_length(radius) * 1.3, "Trail length follows the plume length, not the ship's speed")
	check(line[0].distance_to(exhaust.to_global(Vector3(exhaust.nozzles[0].x, exhaust.nozzles[0].y, exhaust.nozzles[0].z))) < radius, "The trail starts at its nozzle")
	check(trail_bend(exhaust, line) < 0.05, "Straight flight leaves a straight trail")
	var widths: PackedFloat32Array = exhaust.half_widths[0]
	check(widths[0] > widths[-1] * 2.5, "The trail tapers towards its tail")
	var elapsed := 0.0
	while elapsed < 0.3:
		elapsed += STEP
		pilot.rotate_y(1.5 * STEP)
		pilot.global_position += -pilot.global_basis.z * 83.0 * STEP
		pilot.exhaust._process(STEP)
	line = exhaust.centerlines[0]
	var side := (line[-1] - line[0]).dot(exhaust.global_basis.x)
	check(side < -radius * 4.0, "Turning left bends the trail along the arc just flown")
	check(trail_bend(exhaust, line) > radius * 4.0, "A turning trail is no longer a straight beam")
	pilot.boosting = false
	# An abrupt stop never throws the trail ahead of the ship.
	fly(pilot, 0.3, func(_t: float) -> float: return 0.0)
	var ahead := false
	for trail_line in exhaust.centerlines:
		for point in trail_line:
			ahead = ahead or (point - trail_line[0]).dot(exhaust.global_basis.z) < -0.001
	check(not ahead, "A braking ship never draws its trail ahead of the nozzle")
	pilot.global_position += Vector3(0, 0, 5000)
	pilot.exhaust._process(STEP)
	check(exhaust.centerlines.is_empty(), "Rescues and jumps clear the trail instead of drawing it across the map")
	pilot.boosting = true
	fly(pilot, 0.6, func(_t: float) -> float: return 83.0)
	# A 60 Hz pilot advances once per six frames on a 360 Hz display.
	var continuous := true
	for tick in 36:
		pilot.global_position += -pilot.global_basis.z * 83.0 * STEP
		for frame in 6:
			exhaust._process(STEP / 6.0)
			continuous = continuous and not exhaust.centerlines.is_empty() \
				and exhaust.centerlines[0][0].distance_to(exhaust.centerlines[0][-1]) > radius * 40.0
	check(continuous, "Fast rendering preserves a full boost ribbon between physics ticks")
	pilot.global_position += Vector3(20, 0, 0)
	exhaust._process(STEP / 6.0)
	check(exhaust.centerlines.is_empty(), "A discontinuous correction still clears the ribbon at 360 Hz")
	pilot.boosting = false
	fly(pilot, 1.5, func(_t: float) -> float: return 0.0)


func check_reverse_boost(pilot: Pilot, fps: int) -> void:
	var exhaust := pilot.exhaust
	var nozzle := exhaust.nozzles[0]
	var delta := 1.0 / fps
	# Simulate a remote boost with only energy updates and stale reverse velocity.
	var energy := pilot.energy
	pilot.velocity = pilot.global_basis.z * 67.0
	for frame in fps:
		if frame * 20 % fps == 0:
			pilot.energy -= 0.1
		pilot.global_position -= pilot.global_basis.z * 67.0 * delta
		exhaust._process(delta)
	var full_length := exhaust.plumes[0].scale.y
	check(exhaust.throttle > 0.95 and exhaust.boost > 0.95, "Rendered forward boost ignores stale reverse velocity")
	pilot.velocity = Vector3.ZERO
	pilot.boosting = true
	var continuous := true
	for frame in fps * 2:
		# At 360 Hz only one frame in six moves. At 20 Hz each spans three ticks.
		if frame * 60 % fps == 0:
			pilot.global_position += pilot.global_basis.z * 67.0 * maxf(STEP, delta)
		var previous := exhaust.throttle
		exhaust._process(delta)
		continuous = continuous and absf(previous - exhaust.throttle) < 0.15 \
			and not exhaust.centerlines.is_empty() and exhaust.boost > 0.95
		if frame >= fps and not exhaust.centerlines.is_empty():
			var line := exhaust.centerlines[0]
			var anchor := exhaust.to_global(Vector3(nozzle.x, nozzle.y, nozzle.z))
			continuous = continuous and line[0].distance_to(anchor) < nozzle.w \
				and (line[-1] - line[0]).dot(exhaust.global_basis.z) > nozzle.w \
				and line[0].distance_to(line[-1]) < nozzle.w * 30.0
	check(continuous, "Reverse boost fades smoothly into a short attached aft ribbon at %d Hz" % fps)
	check(exhaust.plumes[0].scale.y < full_length * 0.4, "Reverse boost keeps the rear plume compact")
	check(float(exhaust.flares[0].get_instance_shader_parameter("opacity")) > 0.25, "Reverse boost keeps a bright nozzle flare")
	pilot.boosting = false
	pilot.energy = energy


## A plume can sit inside the hull bounds and still miss its nozzle.
## Compare the two exhaust anchors to the imported drive lenses.
func check_twin_lenses(mesh: Mesh, nozzles: Array, material: String, id: String) -> void:
	var lenses: Array[AABB] = []
	for surface in mesh.get_surface_count():
		if mesh.surface_get_material(surface).resource_name != material:
			continue
		var points: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		# Havenframe also uses the green lens material on the underside.
		var aft := -INF
		for point in points:
			aft = maxf(aft, point.z)
		for side in [-1, 1]:
			var bounds := AABB()
			var found := false
			for point in points:
				if point.x * side > 0.0 and point.z >= aft - 0.04:
					bounds = bounds.expand(point) if found else AABB(point, Vector3.ZERO)
					found = true
			if found:
				lenses.append(bounds)
	check(lenses.size() == 2 and nozzles.size() == 2, id + " has two distinct drive lenses and plumes")
	for lens in lenses:
		check(nozzles.any(func(n: Array) -> bool:
			return lens.get_center().distance_to(Vector3(n[0], n[1], n[2])) < 0.025
		), "Each " + id + " plume is centered on its drive lens")


func check_finish(part: MeshInstance3D, id: String) -> void:
	var coated := false
	for index in part.mesh.get_surface_count():
		var source := part.mesh.surface_get_material(index) as BaseMaterial3D
		var surface := part.get_active_material(index) as BaseMaterial3D
		if source.emission_enabled:
			check(surface == source, id + " retains the authored glass, lamps and lens emission")
		if source != surface:
			coated = coated or source.albedo_color != surface.albedo_color
			check(source.albedo_texture == surface.albedo_texture and source.normal_texture == surface.normal_texture \
				and source.roughness_texture == surface.roughness_texture, id + " reuses the imported finish maps")
	check(coated, id + " separates painted panels from the machinery")


## A correctly aligned outlet can still sit behind an opaque end cap.
func check_apertures(mesh: Mesh, exhaust: ShipExhaust, id: String) -> void:
	var eye := (Pilot.ARM_POSITION + Vector3.BACK.rotated(Vector3.RIGHT, -0.12) * Pilot.ARM_LENGTH) * exhaust.ship.chase_scale()
	var faces := mesh.get_faces()
	for flare in exhaust.flares:
		var lens := flare.position
		for i in range(0, faces.size(), 3):
			if Geometry3D.segment_intersects_triangle(eye, lens, faces[i], faces[i + 1], faces[i + 2]) != null:
				check(false, "%s obscures its drive core at %s in chase view" % [id, lens])
				break


func check_drive(hull: Node3D, mesh: Mesh, id: String) -> void:
	var pilot := Pilot.new()
	pilot.ship_model = id
	var exhaust := ShipExhaust.attach(hull, pilot)
	root.add_child(hull)
	check_apertures(mesh, exhaust, id)
	var aperture := exhaust.flares[0].transform
	exhaust.tracking = true
	exhaust.throttle = 1.0
	exhaust.boost = 1.0
	exhaust.record_trail(0.1)
	exhaust.record_trail(0.1)
	exhaust.present()
	check(exhaust.flares[0].transform == aperture, id + " keeps its luminous aperture fixed during boost")
	check(exhaust.engine_light.omni_range <= 3.3 and exhaust.engine_light.light_specular < 0.2,
		id + " limits the aft wash to a short diffuse fill")
	for i in exhaust.nozzles.size():
		var nozzle := exhaust.nozzles[i]
		var anchor := Vector3(nozzle.x, nozzle.y, nozzle.z)
		var plume := exhaust.plumes[i]
		check((plume.transform * Vector3(0, 0.5, 0)).is_equal_approx(anchor), id + " jet starts on the lens")
		check(maxf(plume.scale.x, plume.scale.z) <= nozzle.w, id + " boosted jet fits inside the vanes")
		check(exhaust.flares[i].position.distance_to(anchor) < nozzle.w * 0.25, id + " aperture stays inside the throat")
	var jet := exhaust.plumes[0].scale
	var width := exhaust.half_widths[0][0] / exhaust.nozzles[0].w
	var spacing: float = exhaust.trail.get_instance_shader_parameter("core_spacing")
	var color: Color = exhaust.trail.get_instance_shader_parameter("ion_color")
	match id:
		"phoenix":
			var reach := exhaust.trail_length(exhaust.nozzles[0].w)
			var decay: float = exhaust.trail.get_instance_shader_parameter("core_decay")
			check(reach > 5.0 and reach < 6.0 and decay < 1.8, "Pinhole sustains a visible short boost core")
			check(width > 1.5 and exhaust.half_widths[0][0] < 0.15, "Pinhole keeps two distinct streams")
		"liberator":
			check(jet.x > jet.z * 1.8 and is_zero_approx(spacing), "Waymark has a flat unsplit jet")
		"goliath":
			check(is_equal_approx(jet.x, jet.z) and spacing > 0.3 and width > 2.0, "Longspan has a broad annular wake")
		"vengeance":
			check(jet.x < jet.z and width < 1.3, "Breakline keeps its four jets narrow")
		"aegis":
			check(color.g > color.b and spacing > 0.0, "Havenframe's paired streams pick up its green lens")
	pilot.free()


## Compare the same rendered manoeuvre in nozzle radii, independent of hull size.
func sample_drive(world: Node3D, id: String) -> Vector3:
	var pilot := Pilot.new()
	pilot.ship_model = id
	world.add_child(pilot)
	pilot.camera.clear_current(false) # Compare full arcs before camera clipping.
	var exhaust := pilot.exhaust
	exhaust._process(STEP)
	fly(pilot, 0.25, func(t: float) -> float: return 40.0 * t)
	var onset := exhaust.throttle
	check(onset > 0.35, id + " responds during the first quarter second")
	pilot.boosting = true
	for frame in 60:
		pilot.rotate_y(1.5 * STEP)
		pilot.global_position -= pilot.global_basis.z * 70.0 * STEP
		exhaust._process(STEP)
	var radius := exhaust.nozzles[0].w
	var arc := trail_bend(exhaust, exhaust.centerlines[0]) / radius
	check(exhaust.throttle > 0.98 and exhaust.boost > 0.98, id + " reaches full boost")
	check(exhaust.centerlines[0].size() <= ShipExhaust.TRAIL_POINTS + 1, id + " respects the history budget")
	pilot.boosting = false
	fly(pilot, 0.5, func(_t: float) -> float: return 0.0)
	var release := exhaust.throttle
	pilot.free()
	return Vector3(onset, release, arc)


func check_families(world: Node3D) -> void:
	var needle := sample_drive(world, "vengeance")
	var slot := sample_drive(world, "liberator")
	var turbine := sample_drive(world, "goliath")
	var reactor := sample_drive(world, "aegis")
	check(needle.x > slot.x and slot.x > turbine.x, "Needles open first and turbines spool up last")
	check(needle.y < slot.y and slot.y < turbine.y, "Heavy drives retain heat longer on release")
	check(reactor.x > slot.x and reactor.y > slot.y, "Reactors light quickly but cool slowly")
	check(needle.z < slot.z and slot.z < turbine.z, "Heavy wakes retain more of a turn")
	check(reactor.z < turbine.z, "The compact reactor wash stays inside the turbine arc")


## Match the same forward boost, 0.55 rad mouse turn and assisted stop.
func sample_attitude(world: Node3D, id: String) -> Array[Vector3]:
	var pilot := Pilot.new()
	pilot.ship_model = id
	world.add_child(pilot)
	var samples: Array[Vector3] = []
	var arm := pilot.arm.transform
	var camera := pilot.camera.transform
	for tick in 294:
		if tick == 168:
			pilot.pending_look.x = 0.55
		var thrust := tick >= 36 and tick < 195
		pilot.fly_command(STEP, Vector3.FORWARD if thrust else Vector3.ZERO, tick >= 120 and thrust)
		pilot.exhaust._process(STEP)
		if id == "phoenix" and tick in [169, 174]:
			var port := pilot.exhaust.brake_jets[0]
			var starboard := pilot.exhaust.brake_jets[1]
			var first := tick == 169
			check(port.visible == first and starboard.visible != first,
				"Pinhole swaps steering jets to check the pivot")
			var main := pilot.exhaust.plumes
			check((main[0].scale.y - main[1].scale.y) * (1 if first else -1) > 0.2,
				"The main opposite the firing collar carries the turn")
		if id == "aegis" and tick == 205:
			var stern := pilot.model.transform * (Vector3.BACK * 2.54)
			var bridge := pilot.model.transform * (Vector3.FORWARD * 1.32)
			check(absf(stern.x) > 1.7 and absf(bridge.x) < 0.01,
				"Havenframe carries the engine housings around the bridge during braking")
		if tick == 211:
			if id == "phoenix":
				check(pilot.exhaust.boost < 0.3, "Pinhole cuts its jets promptly on release")
			if id == "aegis":
				check(pilot.exhaust.boost > 0.8, "Havenframe retains a hot wake into braking")
		samples.append(pilot.model.rotation)
	check(pilot.arm.transform == arm and pilot.camera.transform == camera, id + " keeps the chase view level")
	check(is_equal_approx(pilot.rotation.y, 0.55) and is_zero_approx(pilot.rotation.z), id + " banks independently of steering")
	check(samples[-1].length() < 0.01, id + " settles level after stopping")
	pilot.free()
	return samples


func check_attitude(world: Node3D) -> void:
	var light := sample_attitude(world, "phoenix")
	var medium := sample_attitude(world, "liberator")
	var heavy := sample_attitude(world, "aegis")
	check(light[127].x > medium[127].x and medium[127].x > heavy[127].x, "Pinhole pitches into boost first")
	check(light[175].z > 0.5 and medium[175].z > 0.2 and heavy[175].z < 0.1, "Mouse steering banks each hull at its own rate")
	check(light[175].y > 0.1 and light[175].z > 0.85 and heavy[175].y < 0.0,
		"Pinhole leads with the nose while Havenframe turns across its old heading")
	check(absf(light[205].y) < 0.01 and heavy[205].y < -0.25 and heavy[249].y < -0.1,
		"The heavy stern swings through braking after the needle levels off")
	check(light[202].x < -0.1 and heavy[202].x > 0.0, "Havenframe takes longer to pitch into braking")
	check(light[205].z < 0.01 and heavy[205].z > 0.1, "Havenframe carries the bank through release")
	check(heavy[225].x < -0.08, "Havenframe loads up under sustained braking")
	check(light[202].z < -0.07 and absf(light[215].z) < 0.01,
		"Pinhole catches the release with one short opposite bank")
	check(heavy[249].y < -0.35 and absf(heavy[249].z) < 0.06 and absf(heavy[280].y) < 0.06,
		"Havenframe levels its bank before the stern comes back in line")


func check_pivot(scene: FlightScene) -> void:
	var pilot := scene.player
	var id := pilot.ship_model
	scene.settings.reduce_motion = false
	pilot.velocity = pilot.global_basis * Vector3(30, 0, -50)
	var correction := Vector3(0.4, 0.2, -0.6)
	var body := pilot.transform
	pilot.set_visual_offset(correction)
	var eye := pilot.arm.position
	for tick in 18:
		pilot.present_motion(STEP, Vector3.FORWARD)
	var swing := pilot.model.position - pilot.global_basis.inverse() * correction
	pilot.set_visual_offset(Vector3.ZERO)
	pilot.set_visual_offset(correction)
	pilot._process(STEP)
	check(swing.length() > 0.05 and pilot.model.position.is_equal_approx(eye - pilot.chase_position() + swing),
		id + " preserves the pivot when prediction reapplies the render offset")
	check(pilot.transform == body and pilot.arm.position.is_equal_approx(eye),
		id + " pivots without moving the body or chase eye")
	scene.settings.reduce_motion = true
	pilot.present_motion(STEP, Vector3.FORWARD)
	pilot.set_visual_offset(Vector3.ZERO)
	check(pilot.model.position.is_zero_approx() and pilot.exhaust.yaw_load == 0.0,
		id + " removes the pivot and steering load with reduced motion")


func check_brake_mounts(pilot: Pilot) -> void:
	var jets := pilot.exhaust.brake_jets
	var id := pilot.ship_model
	check(jets.size() == 2, id + " has a matched braking pair")
	var part := pilot.model.find_children("*", "MeshInstance3D")[0] as MeshInstance3D
	var faces := part.mesh.get_faces()
	for jet in jets:
		var mouth := jet.transform * (Vector3.UP * 0.5)
		var tip := jet.transform * (Vector3.DOWN * 0.5)
		var reach := tip - mouth
		check(jet.visible and reach.x * mouth.x > 0.0 and reach.z < 0 and reach.length() < 2.2,
			id + " redirects gas forward and out, close to the drive")
		var probe := reach.normalized() * 0.06
		var seated := false
		var clear := true
		for i in range(0, faces.size(), 3):
			if Geometry3D.segment_intersects_triangle(mouth - probe, mouth + probe, faces[i], faces[i + 1], faces[i + 2]) != null:
				seated = true
			if Geometry3D.segment_intersects_triangle(mouth + probe, tip, faces[i], faces[i + 1], faces[i + 2]) != null:
				clear = false
				break
		check(seated, id + " seats each braking jet on the imported collar")
		check(clear, id + " vents clear of the rest of the hull")


## Identical straight inputs, with no mouse turn or boost lens change.
func sample_load(scene: FlightScene) -> Vector3:
	var pilot := scene.player
	var id := pilot.ship_model
	var drive := pilot.exhaust
	check(drive.get_parent() == pilot.model and drive.brake_jets.size() == 2 and pilot.camera.current,
		id + " starts with paired brake ports attached to the local flight model")
	scene.settings.reduce_motion = false
	pilot.velocity = Vector3.ZERO
	pilot.global_position = Sector.SPAWN_POSITION
	drive._process(STEP)
	var rest := pilot.arm.spring_length
	var response := Vector3.ZERO
	for tick in 150:
		pilot.fly_command(STEP, Vector3.FORWARD, false)
		drive._process(STEP)
		if tick == 8:
			response.x = pilot.arm.spring_length / rest
		if tick == 28:
			check(drive.throttle > 0.8 and pilot.arm.spring_length > rest, id + " loads up under forward thrust")
	check(absf(pilot.arm.spring_length - rest) < 0.01 and drive.throttle < 0.35 and drive.brake == 0.0,
		id + " returns to steady framing and a short wake at cruise")
	for tick in 100:
		pilot.fly_command(STEP, Vector3.ZERO, false)
		drive._process(STEP)
		if tick == 8:
			response.y = pilot.arm.spring_length / rest
		if tick == 19:
			check(drive.brake > 0.85 and drive.throttle < 0.15, id + " transfers thrust outboard on release")
			check_brake_mounts(pilot)
		if tick == 42:
			response.z = drive.brake
	check(absf(pilot.arm.spring_length - rest) < 0.02 and drive.brake_jets.all(func(jet: MeshInstance3D) -> bool: return not jet.visible),
		id + " finishes the stop with dark collars and the ordinary chase distance")
	scene.settings.reduce_motion = true
	for tick in 15:
		pilot.fly_command(STEP, Vector3.FORWARD, false)
		drive._process(STEP)
	check(pilot.arm.spring_length == rest and pilot.model.rotation.is_zero_approx(), id + " holds the boom still with reduced motion")
	for tick in 6:
		pilot.fly_command(STEP, Vector3.ZERO, false)
		drive._process(STEP)
	check(drive.brake > 0.0, id + " retains braking feedback with reduced motion")
	pilot.global_position += Vector3.RIGHT * 5000.0
	drive._process(STEP)
	check(drive.brake == 0.0 and drive.centerlines.is_empty(), id + " clears braking and wake on a jump")
	return response


func check_load(world: Node3D) -> void:
	var scene := FlightScene.new()
	world.add_child(scene)
	scene.setup_pilot()
	# Check the actual starter before the first refit, then every hull switch.
	var slot := sample_load(scene)
	var loads: Dictionary[String, Vector3] = {}
	for id: String in ShipCatalog.MODELS:
		scene.player.set_ship_model(id)
		loads[id] = sample_load(scene)
		check_pivot(scene)
	scene.free()
	var needle := loads["phoenix"]
	var turbine := loads["goliath"]
	var reactor := loads["aegis"]
	check(needle.x > slot.x and slot.x > reactor.x and reactor.x > turbine.x and turbine.x > 1.0,
		"Pinhole pulls ahead quickest and Longspan takes longest to build load")
	check(needle.y < slot.y and slot.y < reactor.y and reactor.y < turbine.y and turbine.y < 1.0,
		"The same four hulls close on the eye at different rates on release")
	check(needle.z < slot.z and slot.z < reactor.z and reactor.z < turbine.z,
		"The broad drives vent longer after the assisted stop")


func run() -> void:
	for id: String in ShipCatalog.MODELS:
		var nozzles: Array = ShipCatalog.info(id).get("exhausts", [])
		check(not nozzles.is_empty(), id + " declares exhaust nozzles")
		var hull := ShipCatalog.model_scene(id)
		var part := hull.find_children("*", "MeshInstance3D")[0] as MeshInstance3D
		check_finish(part, id)
		var mesh := part.mesh
		var bounds := mesh.get_aabb()
		if id == "liberator":
			check_twin_lenses(mesh, nozzles, "Ion blue", id)
		elif id == "aegis":
			check_twin_lenses(mesh, nozzles, "Green reactor lens", id)
		check_drive(hull, mesh, id)
		hull.free()
		for nozzle: Array in nozzles:
			var point := Vector3(nozzle[0], nozzle[1], nozzle[2])
			check(point.z > 0.0 and bounds.grow(0.01).has_point(point) and float(nozzle[3]) > 0.0, id + " nozzles sit aft, on the hull, with a radius")
	var world := Node3D.new()
	root.add_child(world)
	check_attitude(world)
	check_load(world)
	check_families(world)
	var pilot := Pilot.new()
	world.add_child(pilot)
	pilot.global_position = Vector3(0, 500, 0)
	pilot.set_process(false)
	var exhaust := pilot.exhaust
	exhaust.set_process(false)
	check(exhaust.get_parent() == pilot.model and exhaust.plumes.size() == 2, "Liberator exhaust banks with its model and has two plumes")
	fly(pilot, 0.5, func(_t: float) -> float: return 0.0)
	var idle := exhaust.throttle
	check(idle < 0.15, "Parked ships keep only a faint nozzle glow")
	check(float(exhaust.flares[0].get_instance_shader_parameter("opacity")) < 0.15, "The idle flare leaves the drive throat visible")
	var idle_length := exhaust.plumes[0].scale.y
	fly(pilot, 0.6, func(t: float) -> float: return 40.0 * t)
	check(exhaust.throttle > 0.8 and exhaust.boost < 0.05, "Accelerating forward lights the full plume without boost")
	check(exhaust.plumes[0].scale.y > idle_length * 3.0, "The plume stretches while accelerating")
	fly(pilot, 2.0, func(_t: float) -> float: return 41.0)
	check(exhaust.throttle > 0.2 and exhaust.throttle < 0.4, "Holding cruise speed sustains a short plume")
	var cruise_flare := float(exhaust.flares[0].get_instance_shader_parameter("opacity"))
	check(cruise_flare > 0.18 and cruise_flare < 0.30, "The cruise flare keeps the drive housing visible")
	check(float(exhaust.flares[0].get_instance_shader_parameter("energy")) < 0.9, "The cruise flare limits energy before bloom")
	check(exhaust.plumes[0].scale.x < exhaust.nozzles[0].w * 0.7, "The cruise plume stays inside the nozzle rim")
	fly(pilot, 1.0, func(t: float) -> float: return maxf(0.0, 41.0 - 60.0 * t))
	check(exhaust.throttle < 0.2, "Braking lets the plume die back")
	check(exhaust.engine_light.light_energy < 1.0, "An idle drive keeps only a faint engine light")
	pilot.boosting = true
	fly(pilot, 0.5, func(_t: float) -> float: return 0.0)
	check(exhaust.throttle > 0.9 and exhaust.boost > 0.9, "Boosting flares the plume and shifts its color")
	check(exhaust.engine_light != null and exhaust.engine_light.light_energy > 2.5, "Boosting brightens the engine light on the aft hull")
	pilot.boosting = false
	fly(pilot, 2.0, func(_t: float) -> float: return 0.0)
	pilot.global_position += Vector3(5000, 0, 0)
	pilot.exhaust._process(STEP)
	check(exhaust.throttle < 0.2, "Rescues and jumps do not flash the exhaust")
	# Plumes trail the ship's motion: straight flight keeps them on the nozzle axis,
	# a turn curves the tail along the arc just flown and a sideways drift leaves it behind.
	fly(pilot, 1.0, func(_t: float) -> float: return 60.0)
	check(exhaust.tail_offset(10.0).length() < 0.05, "Straight flight keeps the plume on the nozzle axis")
	var elapsed := 0.0
	while elapsed < 0.6:
		elapsed += STEP
		pilot.rotate_y(1.5 * STEP)
		pilot.global_position += -pilot.global_basis.z * 60.0 * STEP
		exhaust._process(STEP)
	var swing := exhaust.tail_offset(10.0)
	check(swing.x < -0.3 and absf(swing.y) < absf(swing.x) * 0.2, "A left turn curves the plume tail along the arc the ship just flew")
	check(swing.length() <= 10.0 * ShipExhaust.MAX_BEND + 0.001, "Plume bending is limited to a fraction of its length")
	var bend: Vector2 = exhaust.plumes[0].get_instance_shader_parameter("bend")
	check(bend.x < 0.0, "The plume shader receives the bend")
	fly(pilot, 1.5, func(_t: float) -> float: return 0.0)
	for index in range(36):
		pilot.global_position += pilot.global_basis.x * 30.0 * STEP
		exhaust._process(STEP)
	check(exhaust.tail_offset(10.0).x < -0.3, "Drifting sideways leaves the plume tail behind")
	fly(pilot, 1.5, func(_t: float) -> float: return 0.0)
	# Engine trails are ribbons through each nozzle's world-space history.
	check_trails(pilot)
	check_reverse_boost(pilot, 20)
	check_reverse_boost(pilot, 360)
	var eye := pilot.chase_position() + pilot.arm.basis.z * pilot.arm.spring_length
	pilot.set_ship_model("phoenix")
	var pinhole_eye := pilot.arm.position + pilot.arm.basis.z * pilot.arm.spring_length
	check(pinhole_eye.length() < eye.length() * 0.8 and pinhole_eye.normalized().is_equal_approx(eye.normalized()), "Pinhole moves closer along the same chase sight line")
	pilot.set_ship_model("yamato")
	check(is_equal_approx(pilot.arm.spring_length, Pilot.ARM_LENGTH) and pilot.arm.position.is_equal_approx(pilot.chase_position()), "Changing hulls restores the standard shoulder and boom")
	check(is_instance_valid(pilot.exhaust) and pilot.exhaust.get_parent() == pilot.model and pilot.exhaust.nozzles.size() == 4, "Changing hulls rebuilds the exhaust on the new nozzles")
	var server_pilot := Pilot.new()
	server_pilot.render_enabled = false
	world.add_child(server_pilot)
	check(server_pilot.exhaust == null, "Dedicated servers create no exhaust")
	world.free()
	print("Ship exhaust: %d failures" % failures)
	quit(1 if failures > 0 else 0)
