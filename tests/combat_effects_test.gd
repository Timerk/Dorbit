extends "res://tests/encounter_test.gd"
## Presentation lifecycle, contact direction, caps and unchanged combat state.


class LootHud extends FlightHud:
	var captions: Array[String] = []
	var tints: Array[Color] = []

	func marker(_location: Vector3, label: String, color: Color, _selected: bool, _ship: SpaceShip = null, _priority: bool = true) -> void:
		captions.append(label)
		tints.append(color)


func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	# A transformed sector must still display world-space shot endpoints correctly.
	world.position = Vector3(20, 10, -5)
	world.rotation.y = 0.4
	var ship := SpaceShip.new()
	world.add_child(ship)
	ship.global_position = Vector3(20, 10, -50)
	var health := Vector2(ship.shield, ship.hull)
	var nose_hit := SectorVisuals.hull_contact(ship, -ship.global_basis.z)
	check(nose_hit.length() > 4.0, "Hull sparks are placed outside the long visual nose instead of inside the physics sphere")
	CombatVfx.scorch(ship, nose_hit)
	var nose_mark := ship.get_node("Scorch0") as MeshInstance3D
	var nose_surface := nose_hit.move_toward(Vector3.ZERO, SectorVisuals.HULL_FLASH_OFFSET)
	check(nose_mark.global_position.is_equal_approx(ship.global_position + nose_surface),
		"A scorch on a rotated long hull removes only the flash clearance")
	check(nose_mark.scale.x <= 0.68 and nose_mark.mesh == SectorVisuals.effect_resource("glow"),
		"Scorches reuse the unit quad with a sub-metre footprint")
	var start := ship.global_position + Vector3(0, 0, 30)
	for kind: String in Ammunition.TYPES:
		SectorVisuals.laser(world, start, ship.global_position, false, kind)
		var effect: Node = get_nodes_in_group("transient_feedback")[-1]
		var mesh := effect.get_child(0) as MeshInstance3D
		var tint: Color = mesh.get_instance_shader_parameter("tint")
		check(tint.is_equal_approx(Ammunition.TYPES[kind]["color"].lerp(Color.WHITE, 0.35)), kind + " beam uses its cartridge color")
		effect.free()
	SectorVisuals.laser(world, start, ship.global_position, true, "x4")
	var hostile_effect: Node = get_nodes_in_group("transient_feedback")[-1]
	var hostile_tint: Color = (hostile_effect.get_child(0) as MeshInstance3D).get_instance_shader_parameter("tint")
	check(hostile_tint.is_equal_approx(Color("ff6245").lerp(Color.WHITE, 0.35)), "Alien lasers retain hostile red")
	var stars: Array[MeshInstance3D] = []
	for child in hostile_effect.get_children():
		if child is MeshInstance3D and child.get_instance_shader_parameter("star") == true:
			stars.append(child)
	check(stars.size() == 2, "A shot marks both the muzzle and the impact")
	if stars.size() == 2:
		stars.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D): return a.position.length_squared() < b.position.length_squared())
		var muzzle_energy: float = stars[0].get_instance_shader_parameter("energy")
		var hit_energy: float = stars[1].get_instance_shader_parameter("energy")
		check(stars[0].scale.x < stars[1].scale.x and muzzle_energy > 1.0 and muzzle_energy < hit_energy, "The muzzle keeps a hot core but is smaller and dimmer than the hit")
	hostile_effect.free()
	# A long frame, such as a first-use shader compile on Compatibility, cannot skip a beam.
	SectorVisuals.laser(world, start, ship.global_position, true)
	var bolt := get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	bolt._process(1.5)
	var bolt_progress := float((bolt.get_child(0) as MeshInstance3D).get_instance_shader_parameter("progress"))
	check(not bolt.is_queued_for_deletion() and bolt_progress > 0.0 and bolt_progress < 0.5, "A frame hitch advances a laser by one bounded step, so the beam is still drawn")
	bolt.free()
	SectorVisuals.laser(world, start, ship.global_position, false)
	check(ship.vfx.hit_direction == Vector3.BACK, "Confirmed shot records the incoming surface direction")
	var beam := get_nodes_in_group("transient_feedback")[0] as CombatEffect
	check(beam.global_position.is_equal_approx(start) and beam.global_basis.is_equal_approx(Basis.IDENTITY), "Beam uses world-space endpoints under a transformed parent")
	SectorVisuals.impact(ship, ship.global_position, true, true)
	var hit := get_nodes_in_group("transient_feedback")[1] as CombatEffect
	ship.global_position += Vector3(5, 0, 0)
	await process_frame
	await process_frame
	check(hit.global_position.is_equal_approx(ship.global_position), "Shield ripple follows a moving ship")
	ship.alive = false
	ship.hide()
	var death_location := hit.global_position
	ship.global_position += Vector3(10, 0, 0)
	await process_frame
	await process_frame
	check(hit.global_position.is_equal_approx(death_location) and hit.is_visible_in_tree(), "Final impact remains visible at death instead of following a hidden rescue")
	check(Vector2(ship.shield, ship.hull) == health and ship.shot_cooldown == 0.0, "Presentation never changes health or weapon cooldown")
	await create_timer(0.5).timeout
	check(get_nodes_in_group("transient_feedback").is_empty(), "All hit and beam children are freed with their root")
	# Each mesh owns its fade tween, so removing one mesh cannot call into a freed node.
	SectorVisuals.impact(ship, ship.global_position, true, true)
	var partial := get_nodes_in_group("transient_feedback")[0] as CombatEffect
	var survivor := partial.get_child(0) as MeshInstance3D
	partial.get_child(partial.get_child_count() - 1).free()
	await process_frame
	await process_frame
	check(float(survivor.get_instance_shader_parameter("progress")) > 0.0, "Remaining hit meshes keep animating after a sibling is freed")
	partial.free()
	SectorVisuals.laser(world, start, start, true)
	SectorVisuals.impact(ship, ship.global_position, false, false)
	check(get_nodes_in_group("transient_feedback").is_empty(), "Empty hit and zero-length shot create no effects")
	for index in range(100):
		SectorVisuals.laser(world, start, start + Vector3.FORWARD * 50, index % 2 == 0)
		SectorVisuals.impact(ship, ship.global_position, true, true)
	check(get_nodes_in_group("transient_feedback").size() == SectorVisuals.EFFECT_LIMIT, "Mixed shield, hull and beam requests cannot exceed the ordinary effect cap")
	shared_resource_checks()
	for index in range(30):
		SectorVisuals.explosion(world, ship.global_position)
	check(get_nodes_in_group("transient_feedback").size() == SectorVisuals.DESTRUCTION_LIMIT, "Destruction has a bounded reserve when ordinary effects are saturated")
	await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
	check(get_nodes_in_group("transient_feedback").is_empty(), "Saturated effects and destruction expire without leaked nodes")
	check(get_nodes_in_group("coasting_plates").size() == CombatVfx.COASTING_LIMIT, "Only the reserved plates outlive a saturated blast")
	CombatVfx.reset(world)
	await process_frame
	check(get_nodes_in_group("coasting_plates").is_empty(), "Effect reset clears detached plates")
	await breakup_checks(world, ship)
	pilot_contact_checks(world)
	ship.render_enabled = false
	ship.present_impact(true, true)
	check(get_nodes_in_group("transient_feedback").is_empty(), "Non-rendering ships do not allocate hit presentation")
	world.free()
	await destruction_checks()
	await sector_effect_checks()
	print("Combat effect checks: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)


## Test against actual triangles here only. Boxes include empty space above
## the nose and between the wings, which let beams end in mid-air.
func on_chase_silhouette(pilot: Pilot, point: Vector3) -> bool:
	var eye := pilot.arm.to_global(Vector3.BACK * pilot.arm.spring_length)
	for visual: MeshInstance3D in pilot.model.find_children("*", "MeshInstance3D", true, true):
		var origin := visual.to_local(eye)
		var direction := origin.direction_to(visual.to_local(point))
		var faces := visual.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			if Geometry3D.ray_intersects_triangle(origin, direction, faces[i], faces[i+1], faces[i+2]) != null:
				return true
	return false


func pilot_contact_checks(world: Node3D) -> void:
	var pilot := Pilot.new()
	world.add_child(pilot)
	pilot.shield = 0.0
	pilot.position = Vector3(50, 10, 0)
	pilot.set_visual_offset(Vector3(7, 0.5, 0))
	var model := pilot.model
	var ray := Vector3(0.55, 0.12, -1.0).normalized()
	var start := model.to_global(ray * 60.0)
	# A runtime attachment must never enlarge the imported Waymark hull.
	var extra := SectorVisuals.box(model, Vector3.ZERO, Vector3.ONE * 18.0, null)
	SectorVisuals.laser(world, start, model.global_position, true)
	var laser := get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	var ribbon := laser.get_child(0) as MeshInstance3D
	var endpoint := ribbon.to_global(Vector3.UP * 0.5)
	var local := model.to_local(endpoint)
	check(local.normalized().distance_to(ray) < 0.001 and on_chase_silhouette(pilot, endpoint),
		"An oblique laser meets the Waymark silhouette, excluding runtime meshes")
	extra.free()
	for incoming: Vector3 in [Vector3(0, 0.16, -1), Vector3(-0.25, 0.09, -1), Vector3(0.35, -0.07, -1), Vector3(-0.35, 0.21, -1)]:
		var offset := SectorVisuals.hull_contact(pilot, model.global_basis * incoming.normalized())
		check(on_chase_silhouette(pilot, model.global_position + offset),
			"An incoming beam from %s ends on the visible Waymark in chase view" % incoming)
	# Turn and reconcile between the laser cue and the health update.
	pilot.position += Vector3(4, 1, -3)
	pilot.rotation.y += 0.5
	model.rotation.z = 0.2
	pilot.set_visual_offset(Vector3(-0.2, 0.3, 0.5))
	laser._process(0.02)
	pilot.present_impact(false, true)
	var hit := get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	var flash := hit.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mark := model.get_node("Scorch0") as MeshInstance3D
	check(flash.global_position.distance_to(model.to_global(local)) < 0.001,
		"A delayed hull hit lights the same panel after a turn")
	pilot.position.x += 3.0
	model.rotation.z = -0.15
	pilot.set_visual_offset(Vector3.ZERO)
	laser._process(0.02)
	hit._process(0.02)
	endpoint = model.to_global(local)
	var light := laser.find_children("*", "OmniLight3D", true, false)[0] as OmniLight3D
	var splash := light.get_parent().get_child(0) as MeshInstance3D
	check(ribbon.to_global(Vector3.DOWN * 0.5).distance_to(start) < 0.001 and ribbon.to_global(Vector3.UP * 0.5).distance_to(endpoint) < 0.001
		and is_equal_approx(float(ribbon.get_instance_shader_parameter("beam_length")), start.distance_to(endpoint)),
		"The ribbon keeps its muzzle and updates its axis, length and shader distance")
	check(light.global_position.distance_to(endpoint) < 0.001 and splash.global_position.distance_to(endpoint) < 0.001
		and flash.global_position.distance_to(endpoint) < 0.001 and mark.position.distance_to(local.move_toward(Vector3.ZERO, SectorVisuals.HULL_FLASH_OFFSET)) < 0.001,
		"The splash, light, flash and cooling mark stay together through banking and reconciliation")
	pilot.hide()
	pilot.position += Vector3.ONE * 20.0
	laser._process(0.02)
	hit._process(0.02)
	pilot.reset_health()
	laser._process(0.02)
	hit._process(0.02)
	check(ribbon.to_global(Vector3.UP * 0.5).distance_to(endpoint) < 0.001 and flash.global_position.distance_to(endpoint) < 0.001 and not mark.visible,
		"Hidden contacts finish at the last visible pose and rescue clears the scorch")
	laser.free()
	hit.free()
	SectorVisuals.laser(world, start, pilot.global_position, true)
	laser = get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	ribbon = laser.get_child(0) as MeshInstance3D
	endpoint = ribbon.to_global(Vector3.UP * 0.5)
	check(is_equal_approx(endpoint.distance_to(model.global_position), SectorVisuals.shield_radius(pilot)), "A shielded pilot still intercepts the shot at the dome")
	pilot.set_ship_model("phoenix")
	pilot.position.x += 5.0
	laser._process(0.02)
	check(ribbon.to_global(Vector3.UP * 0.5).distance_to(endpoint) < 0.001 and SectorVisuals.hull_contact(pilot, -pilot.model.global_basis.z).length() < 1.1,
		"A replacement Pinhole gets its own bounds and does not inherit the previous beam")
	laser.free()
	fleet_contact_checks(pilot)
	pilot.free()


func fleet_contact_checks(pilot: Pilot) -> void:
	pilot.position = Vector3(250, 10, 0)
	pilot.set_visual_offset(Vector3.ZERO)
	# The Pinhole's deep, rounded nose used to swallow the entire cooling mark.
	var nose := SectorVisuals.hull_contact(pilot, -pilot.model.global_basis.z)
	CombatVfx.scorch(pilot, nose)
	var mark := pilot.model.get_node("Scorch0") as MeshInstance3D
	var reaches_plating := false
	for mesh: MeshInstance3D in pilot.model.find_children("*", "MeshInstance3D", true, true):
		var point := mesh.to_local(mark.global_position)
		for vertex: Vector3 in mesh.mesh.get_faces():
			if vertex.distance_to(point) < 0.24: # Smallest scorch radius.
				reaches_plating = true
				break
	check(reaches_plating, "Pinhole's cooling mark reaches the nose plating")

	# Shots into gaps between wings and fuselage, including a full strafe bank.
	var shots := {
		"goliath": Vector3(0, -0.3, -1), "leonov": Vector3(-0.9, 0, -1),
		"spearhead": Vector3(-0.9, -0.2, -1), "aegis": Vector3(-0.2, 0.5, -1),
		"nostromo": Vector3(0.6, 0.3, -1),
	}
	for id: String in shots:
		pilot.set_ship_model(id)
		if id in ["aegis", "nostromo"]:
			pilot.model.rotation.z = -0.23
		var incoming: Vector3 = pilot.model.global_basis * shots[id]
		var contact := SectorVisuals.hull_contact(pilot, incoming.normalized())
		check(on_chase_silhouette(pilot, pilot.model.global_position + contact),
			"Incoming laser ends on the visible %s hull" % id)


func shared_resource_checks() -> void:
	# Saturated hits and beams of every size reuse a fixed set of meshes and materials.
	var meshes := {}
	var materials := {}
	var instances := 0
	for effect: Node in get_nodes_in_group("transient_feedback"):
		for visual: MeshInstance3D in effect.find_children("*", "MeshInstance3D", true, false):
			meshes[visual.mesh] = true
			materials[visual.material_override] = true
			instances += 1
	check(instances > 150, "Shared resource check inspects many live effect meshes")
	check(meshes.size() == 2 and materials.size() == 3, "Repeated shots and hits reuse one quad and one shell mesh with beam, glow and shield materials")
	var shell := SectorVisuals.effect_resource("shell_high")
	check(meshes.has(shell) and materials.has(SectorVisuals.effect_resource("shield_material")), "Shield hits use the cached unit shell and material")
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	for index in range(20):
		SectorVisuals.laser(get_nodes_in_group("transient_feedback")[0].get_parent(), Vector3.ZERO, Vector3.FORWARD * 50, false)
	check(Performance.get_monitor(Performance.OBJECT_COUNT) == objects, "Capped effect requests allocate no nodes or resources")


func breakup_checks(world: Node3D, ship: SpaceShip) -> void:
	ship.reset_health()
	ship.shield = 0.0
	ship.velocity = Vector3.RIGHT * 6.0
	var point := ship.global_position
	var size := SectorVisuals.destruction_size(ship)
	SectorVisuals.laser(world, point + Vector3.BACK * 50.0, point, false)
	ship.take_damage(ship.hull + 1.0, null)
	var wreck := DestructionVfx.breakup_at(world, point, size, ship)
	check(ship.velocity.is_zero_approx() and wreck.drift.x > 0.0 and wreck.drift.z < 0.0,
		"Destruction retains pre-death motion and the laser impulse after the hidden body stops")
	check(DestructionVfx.breakup_at(world, point + Vector3.UP * 30, size).drift.is_zero_approx(),
		"An unmatched destruction cue cannot inherit a nearby fight's momentum")
	SectorVisuals.explosion(world, point, size, ship)
	var blast := get_nodes_in_group("destruction_feedback")[0] as CombatEffect
	var pieces: Array[MeshInstance3D] = []
	var gas: Array[MeshInstance3D] = []
	for child in blast.get_children():
		if child is MeshInstance3D:
			if child.material_override == SectorVisuals.effect_resource("debris_material"):
				pieces.append(child)
			elif child.material_override == SectorVisuals.effect_resource("fireball_material"):
				gas.append(child)
	check(gas.size() >= 6 and gas.size() <= 10 and gas[0].visible and gas.filter(func(puff): return puff.visible).size() == 1,
		"Only the core ignites immediately and both plate fires fit the High puff budget")
	check(pieces.size() >= 5 and pieces.size() <= 8, "Breakup stays inside the fragment budget")
	if pieces.size() >= 3 and gas.size() >= 5:
		var wing := pieces[0]
		var wedge := pieces[1]
		var keel := pieces[2]
		var start := wing.basis
		var tear: Vector3 = gas[0].get_instance_shader_parameter("vent_axis")
		check(tear.is_normalized() and tear.dot(wing.position.normalized()) > 0.8 and tear.dot(wedge.position.normalized()) < -0.7,
			"The core vents along the split between the two wings")
		check(wing.basis.x.dot(wing.position) > 0.0 and wedge.basis.x.dot(wedge.position) > 0.0,
			"Both torn roots face inward as the wings detach")
		check(wing.position.dot(wedge.position) < 0.0 and keel.scale.x < minf(wing.scale.x, wedge.scale.x),
			"Two opposing main panels separate from a smaller central section")
		check(wedge.mesh.get_aabb().size.z > wing.mesh.get_aabb().size.z and keel.mesh.get_aabb().size.y > wedge.mesh.get_aabb().size.y,
			"The narrow fin, broad wedge and deep keel have distinct silhouettes")
		await create_timer(0.35).timeout
		check(gas[1].visible and gas[2].visible and wing.position.distance_to(wedge.position) > size * 1.5,
			"Secondary fires ignite as the two sides separate beyond the original hull")
		var center := wreck.drift * 0.35
		check(wing.position.distance_to(center) > wedge.position.distance_to(center) * 1.4
			and wedge.position.distance_to(center) > keel.position.distance_to(center),
			"The torn wing clears the slower burning plate and central keel")
		check(gas[3].visible and gas[3].position.distance_to(wing.position) < size * 0.35,
			"The first fire trails the moving wing")
		check(not wing.basis.is_equal_approx(start) and blast.global_position.is_equal_approx(point),
			"Sections tumble while the destruction root stays anchored to the loot")
		# No active camera in this world, so the launch sight line is +Z.
		# Local Y is the face normal of the XZ fragment outlines.
		for part: MeshInstance3D in [wing, wedge, keel]:
			var facing := absf(part.basis.y.normalized().dot(Vector3.BACK))
			var span := part.mesh.get_aabb().size.x * part.basis.x.slide(Vector3.BACK).length()
			check(facing > 0.75 and span > size * (0.11 if part == keel else 0.16) and span < size * 0.24,
				"Tumbling sections show broad faces at a fraction of the hull span after the flash")
		var separation := wing.position.distance_to(wedge.position)
		await create_timer(0.3).timeout
		check(not is_instance_valid(gas[0]) and wing.position.distance_to(wedge.position) > separation,
			"The core clears while the separated hull is still coasting")
		check(gas[4].visible and gas[4].position.distance_to(wedge.position) < size * 0.35
			and float(gas[4].get_instance_shader_parameter("progress")) < 0.65,
			"The opposite plate carries a fresh fire after the central blast clears")
		check(float(wing.get_instance_shader_parameter("heat")) > 0.4 and wing.scale.is_equal_approx(start.get_scale()),
			"Main sections keep their original mass and a hot fracture through the second burn")
		var pose := wing.global_basis
		await create_timer(0.8).timeout
		check(not is_instance_valid(blast) and get_nodes_in_group("destruction_feedback").is_empty(),
			"The loot cue expires independently of the cooling plates")
		check(is_instance_valid(wing) and wing.get_parent() == world and not wing.global_basis.is_equal_approx(pose)
			and wing.global_position.distance_to(point) > size and wing.global_basis.get_scale().is_equal_approx(start.get_scale())
			and float(wing.get_instance_shader_parameter("heat")) > 0.1,
			"A hot plate keeps tumbling in world space after loot appears")
		await create_timer(1.4).timeout
		check(not is_instance_valid(wing) and get_nodes_in_group("coasting_plates").is_empty(),
			"The last plates cool and expire without a second effect root")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	ship.reset_health()
	CombatVfx.rocket_blast(world, point, true)
	check(not CombatVfx.recent_contact(ship) and get_nodes_in_group("destruction_feedback").is_empty(),
		"A missing rocket never marks a nearby hull or creates a destruction root")
	CombatVfx.record_contact(ship, Vector3.RIGHT, true)
	ship.take_damage(1.0, null)
	ship.take_damage(ship.hull + ship.shield + 1.0, null)
	wreck = DestructionVfx.breakup_at(world, point, size, ship)
	check(not wreck.rocket and wreck.drift.is_zero_approx(), "An earlier nonlethal rocket cannot supply the killing impulse")
	ship.reset_health()
	CombatVfx.record_contact(ship, Vector3.RIGHT, true)
	ship.take_damage(ship.hull + ship.shield + 1.0, null)
	wreck = DestructionVfx.breakup_at(world, point, size, ship)
	check(wreck.rocket and wreck.drift.x < 0.0, "A direct lethal rocket retains its faster breakup and impulse")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()


## Compare against the actual head-on span of the scaled model.
func check_wreck_sections(alien: Alien, width: float, silhouettes: Dictionary) -> void:
	var size := SectorVisuals.destruction_size(alien)
	var wreck := DestructionVfx.breakup_at(alien, alien.global_position, size, alien)
	var effect := CombatEffect.new()
	alien.add_child(effect)
	DestructionVfx.debris(effect, size, wreck)
	var connected := alien.kind in ["Scout", "Sentinel"]
	var mains: int = {"Scout": 2, "Sentinel": 3, "Heavy": 4}[alien.kind]
	var sections := 0
	var fragments := 0
	for part: MeshInstance3D in effect.get_children():
		# The gas ribbons share the draw budget but have no metal or torn root.
		if part.material_override == SectorVisuals.effect_resource("wake_material"):
			continue
		fragments += 1
		var bounds := part.mesh.get_aabb().size * part.scale
		check(bounds.length() < width * 0.48, alien.kind + " fragments stay under half the wingspan at any angle")
		if bounds.x > width * 0.19:
			sections += 1
			check(bounds.z > bounds.x * 0.38 and bounds.y > bounds.x * 0.17,
				alien.kind + " sections retain broad faces and visible thickness")
			var arrays := part.mesh.surface_get_arrays(0)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			var hot_min := INF
			var hot_max := -INF
			for index in vertices.size():
				if colors[index].r > 0.9:
					hot_min = minf(hot_min, vertices[index].x)
					hot_max = maxf(hot_max, vertices[index].x)
			if connected and part.get_index() == mains:
				check(hot_min == INF, alien.kind + " retained blade has no exposed hot root")
			else:
				check(hot_min < -0.3 and hot_max < -0.14, alien.kind + " only the torn root is hot")
	var lead := effect.get_child(0) as MeshInstance3D
	var lead_mesh := lead.mesh
	silhouettes[lead_mesh.get_aabb().size] = true
	var extra_sections: int = {"Scout": 2, "Sentinel": 3, "Heavy": 0}[alien.kind]
	check(lead.scale.x > width * 0.28 and sections == mains + extra_sections,
		alien.kind + " keeps its main sections and full-width pieces of the connected wing")
	check(fragments >= 5 and effect.get_child_count() <= 8, alien.kind + " keeps five or more solid fragments within eight debris draws")
	effect.free()

	# Record both geometry and launch transforms to catch accidental global RNG use.
	var first := anonymous_sections(alien, size)
	check(first == anonymous_sections(alien, size) and first[0] == lead_mesh,
		alien.kind + " has repeatable geometry and launch directions before the lethal snapshot")
	check_wing_breakup(alien, size, width)


func check_wing_breakup(alien: Alien, size: float, width: float) -> void:
	# A 120 m target plus the chase camera's setback.
	var camera := Camera3D.new()
	camera.position = Vector3.BACK * 135.0
	root.add_child(camera)
	camera.make_current()
	if alien.kind == "Scout":
		alien.rotation.y = PI
		var body := alien.transform
		alien.engaged = true
		alien._process(0.5)
		var armed := alien.scout_hook_pose()
		alien.shield = 0.0
		alien._process(0.5)
		var lifted := alien.scout_hook_pose()
		check(armed.basis.x.normalized().y > 0.2 and lifted.basis.x.normalized().y > 0.54
			and alien.transform == body and is_equal_approx((alien.get_child(0) as CollisionShape3D).shape.radius, 2.2),
			"Only the Scout art banks into the attack and raises the hook as its shield falls")
		# A lethal sample snaps the body to the latest server attitude.
		DestructionVfx.snapshot_death(alien, alien.global_position, null)
		alien.rotation.y += 0.17
	var before := get_processed_tweens()
	var effect := CombatEffect.new()
	effect.top_level = true
	alien.add_child(effect)
	var wreck := DestructionVfx.breakup_at(alien, alien.global_position, size, alien)
	camera.free()
	DestructionVfx.hull_fire(effect, size, wreck, true)
	wreck.paint_plating(alien)
	var pieces: Array[MeshInstance3D] = []
	var gas: Array[MeshInstance3D] = []
	for child: MeshInstance3D in effect.get_children():
		if child.material_override == SectorVisuals.effect_resource("debris_material"):
			pieces.append(child)
		elif child.material_override == SectorVisuals.effect_resource("fireball_material"):
			gas.append(child)
	var mains: int = {"Scout": 2, "Sentinel": 3, "Heavy": 4}[alien.kind]
	check(pieces.size() >= mains + 3 and pieces.size() <= 8 and gas.size() == mains + 4,
		alien.kind + " reuses two offcuts for the blades inside the fragment and fire budgets")
	if pieces.size() < mains + 2 or gas.size() < 5:
		effect.free()
		return
	var cut: Vector3 = gas[0].get_instance_shader_parameter("vent_axis")
	var cut_axis: Vector3 = {"Scout": Vector3(-0.74, -1.0, 0).normalized(), "Sentinel": Vector3.UP, "Heavy": Vector3.RIGHT}[alien.kind]
	check(cut.is_equal_approx(wreck.frame * cut_axis) and float(gas[0].get_instance_shader_parameter("compression")) > 0.8,
		alien.kind + " starts with a narrow cut along its own fracture axis")
	if alien.kind == "Scout":
		var seat := alien.vfx.hook_pose
		check(pieces[0].transform.is_equal_approx(seat) and pieces[mains].transform.is_equal_approx(seat)
			and pieces[mains + 2].transform.is_equal_approx(seat),
			"The shoulder, hooked blade and spar retain the last visible bank and pivot through a snapshot snap")
		check(is_equal_approx(pieces[0].get_instance_shader_parameter("stow"), 1.0),
			"The Scout wing stays folded at the instant of separation")
		var shell := SectorVisuals.effect_resource("fragment_scout_hook") as ArrayMesh
		var joined := pieces[0].mesh.get_faces()
		joined.append_array(pieces[mains].mesh.get_faces())
		check(shell.get_faces() == joined, "The live Scout hook consists of the same two metal shells that tear apart")
	if alien.kind == "Heavy":
		check(pieces[2].transform == pieces[3].transform
			and is_equal_approx(pieces[2].mesh.get_aabb().end.z, pieces[3].mesh.get_aabb().position.z)
			and is_zero_approx(pieces[2].get_instance_shader_parameter("fracture")),
			"Heavy reactor and cradle meet along a closed rail at ignition")
	var connected := alien.kind in ["Scout", "Sentinel"]
	check((pieces[0].mesh != pieces[1].mesh) == connected and (pieces[mains].mesh != pieces[mains + 1].mesh) == connected
		and pieces[0].basis.x.normalized().dot(pieces[1].basis.x.normalized()) < -0.99
		and pieces[0].basis.z.normalized().dot(pieces[1].basis.z.normalized()) > 0.9,
		alien.kind + " preserves handedness with an asymmetric light wreck or mirrored Heavy")
	var tint: Color = alien.tuning()["color"]
	for side in 2:
		var wing := pieces[side]
		var tip := pieces[mains + side]
		var shoulder := wing.mesh.get_aabb()
		var blade := tip.mesh.get_aabb()
		check(wing.transform == tip.transform and is_equal_approx(shoulder.end.z, blade.position.z)
			and (blade.end.z - shoulder.position.z) * wing.scale.z > width * 0.31,
			alien.kind + " shoulder and blade share a joint and restore the vertical profile at impact")
		check(wing.get_instance_shader_parameter("plating") == tint and tip.get_instance_shader_parameter("plating") == tint,
			alien.kind + " paints each whole assembly on confirmation")
	var frame := wreck.frame.inverse()
	var mount := (frame * pieces[0].position).x / width
	var initial_span := pieces[0].global_basis.x.normalized()
	var local_tweens := get_processed_tweens().filter(func(tween: Tween): return not before.has(tween))
	for tween: Tween in local_tweens:
		tween.pause()
		tween.custom_step(0.11)
	var right := frame * pieces[0].position / width
	var left := frame * pieces[1].position / width
	var vent := frame * (gas[1].get_instance_shader_parameter("vent_axis") as Vector3)
	check(gas[1].visible == (alien.kind != "Heavy") and not gas[2].visible and gas[0].scale.x < size * 1.3
		and (frame * gas[0].position).z < -size * 0.1 and (frame * gas[1].position).z < -size * 0.1,
		alien.kind + " confines ignition behind the separating plates before the second vent")
	match alien.kind:
		"Scout":
			check(vent.x < -0.5 and vent.y < -0.7 and right.y > 1.0 and right.x > 0.8 and left.y < 0.0,
				"The Scout hook clears a full span above the burst as its other side falls away")
		"Sentinel":
			check(vent.y > 0.95 and right.x - left.x > 0.78 and absf(right.y - left.y) < 0.1,
				"Sentinel banks expose a tall central jet before either claw tears off")
		"Heavy":
			var fracture: float = pieces[2].get_instance_shader_parameter("fracture")
			check(vent.x > 0.8 and vent.y < -0.4 and absf(right.x - mount) < 0.01 and absf(left.x + mount) < 0.01
				and fracture > 0.1 and fracture < 0.5 and pieces[2].transform == pieces[3].transform,
				"The fracture advances across the connected Heavy before either mount releases")
	for tween: Tween in local_tweens:
		tween.custom_step(0.19)
	var spread := pieces[0].position.distance_to(pieces[1].position)
	var first_position := wreck.frame.inverse() * pieces[0].position / width
	var limits: Vector2 = {"Scout": Vector2(3.0, 4.2), "Sentinel": Vector2(0.9, 1.65), "Heavy": Vector2(0.7, 0.95)}[alien.kind]
	check(spread > width * limits.x and spread < width * limits.y and pieces[0].transform.is_equal_approx(pieces[mains].transform)
		and pieces[1].transform.is_equal_approx(pieces[mains + 1].transform),
		alien.kind + " wings stay assembled as they clear the first flash")
	if alien.kind == "Scout":
		check(is_zero_approx(pieces[0].get_instance_shader_parameter("stow")),
			"The Scout wing unfolds as the wreck clears the flash")
		check(pieces.all(func(piece: MeshInstance3D): return piece.get_instance_shader_parameter("charring") > 0.4),
			"The Scout's detached enamel darkens while its shoulder, blade and spar still share a pose")
	if alien.kind == "Heavy":
		var held := frame * pieces[1].position / width
		check(first_position.x - mount > 0.19 and absf(held.x + mount) < 0.04 and pieces[2].transform == pieces[3].transform
			and is_equal_approx(pieces[2].get_instance_shader_parameter("fracture"), 1.0),
			"The first mantle breaks away before the far mount and reactor separate")
	check(gas[3].visible and (pieces[0].position - gas[3].position).dot(wreck.frame.z) > 0.0,
		alien.kind + " vents behind the painted shoulder")
	check(is_zero_approx(pieces[mains + 1].get_instance_shader_parameter("joint_heat")),
		alien.kind + " leaves the intact joint cold")
	for tween: Tween in local_tweens:
		if tween.is_valid():
			tween.custom_step(0.48)
	check(pieces[0].position.distance_to(pieces[1].position) > spread
		and pieces[1].position.distance_to(pieces[mains + 1].position) > 0.05 * width,
		alien.kind + " opposite blade tears loose during the second burn")
	check(float(pieces[mains + 1].get_instance_shader_parameter("joint_heat")) > 0.75,
		alien.kind + " exposes fresh heat along the departing blade's torn joint")
	if connected:
		var shoulder := pieces[0]
		var blade := pieces[mains]
		var spar := pieces[mains + 2]
		var bounds := shoulder.mesh.get_aabb().merge(blade.mesh.get_aabb()).merge(spar.mesh.get_aabb())
		check(spar.mesh.get_aabb().intersects(shoulder.mesh.get_aabb())
			and bounds.size.x * shoulder.scale.x > width * 0.6
			and bounds.size.z * shoulder.scale.z > width * 0.6,
			alien.kind + " keeps over three fifths of the original span in one connected silhouette")
		check(spar.get_instance_shader_parameter("rim_paint") == Alien.FLIGHT_RIMS[alien.kind]
			and shoulder.get_instance_shader_parameter("rim_paint") == Alien.FLIGHT_RIMS[alien.kind]
			and blade.get_instance_shader_parameter("rim_paint") == Alien.FLIGHT_RIMS[alien.kind],
			alien.kind + " carries the flight rim across the joint")
		var tip := blade.mesh.get_aabb()
		if alien.kind == "Scout":
			check(tip.position.x < -0.3 and spar.mesh.get_aabb().position.z > -0.4,
				"Scout has a low spar and inward hook")
			var high := wreck.frame.inverse() * shoulder.position / width
			check(first_position.y > 1.9 and high.y > 3.0 and high.x > first_position.x * 1.55,
				"Scout lifts above the burst and rolls out across it")
		else:
			check(tip.position.x > -0.2 and spar.mesh.get_aabb().position.z < -0.7,
				"Sentinel has a tall inner fin and outward claw")
			var separation := wreck.frame.inverse() * (shoulder.position - pieces[1].position) / width
			check(separation.x > 3.0 and absf(separation.y) < 0.5
				and shoulder.basis.x.normalized().dot(pieces[1].basis.x.normalized()) > -0.4,
				"Sentinel engines split laterally and tumble at independent rates")
			check(pieces.size() == 7 and pieces[6].transform.is_equal_approx(pieces[1].transform)
				and pieces[6].get_instance_shader_parameter("engine_bank") == true,
				"The secondary Sentinel bank retains its own fork after its claw breaks off")
		check(projected_pixels([shoulder, blade, spar]) > 155,
			alien.kind + " retains a broad silhouette clear of the flash at patrol range")
		for tween: Tween in local_tweens:
			if tween.is_valid():
				tween.custom_step(0.23)
		check(shoulder.global_transform.is_equal_approx(blade.global_transform)
			and shoulder.global_transform.is_equal_approx(spar.global_transform)
			and shoulder.global_basis.y.normalized().dot(wreck.frame.z) > 0.9
			and shoulder.global_basis.x.normalized().dot(initial_span) > 0.86,
			alien.kind + " exposes a broad, slowly rolling face through the first second")
		check(projected_pixels([shoulder, blade, spar]) > 155,
			alien.kind + " keeps its projected area through the first second")
		if alien.kind == "Sentinel":
			check(pieces[1].transform.is_equal_approx(pieces[6].transform)
				and projected_pixels([pieces[1], pieces[6]]) > 100,
				"Sentinel still shows two substantial independent banks at one second")
		for tween: Tween in local_tweens:
			if tween.is_valid():
				tween.custom_step(0.28)
		var second := blade if alien.kind == "Scout" else pieces[1]
		check(shoulder.get_parent() == alien and second.get_parent() == alien
			and shoulder.global_position.distance_to(second.global_position) > width * 0.16
			and get_nodes_in_group("coasting_plates").size() == 2,
			alien.kind + " retains its two major sections in the original two slots after loot appears")
		shoulder.free()
		second.free()
	else:
		check((frame * (pieces[2].position - pieces[3].position)).y > width * 0.65
			and pieces[2].basis.x.normalized().dot(pieces[3].basis.x.normalized()) < 0.0,
			"The reactor lid and cradle tumble independently above and below the failed mounts")
		check(pieces[0].position.distance_to(pieces[mains].position) > 0.1 * width,
			"Heavy first blade still tears loose during the second burn")
		check(projected_pixels([pieces[0]]) > 130 and projected_pixels([pieces[1]]) > 130
			and (frame * (pieces[0].position - pieces[1].position)).z > width * 0.65,
			"Both Heavy shoulders retain broad faces as they separate in depth at patrol distance")
	effect.free()


## Count actual triangle coverage at 960 x 600 and 75 degrees, excluding
## gaps in the outline, overlapping panels, smoke, and the HUD.
func projected_pixels(shells: Array[MeshInstance3D]) -> int:
	var covered := {}
	var focal := 300.0 / tan(deg_to_rad(37.5))
	for shell in shells:
		var vertices: PackedVector3Array = shell.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for i in range(0, vertices.size(), 3):
			var face: Array[Vector2] = []
			for j in 3:
				var point := shell.to_global(vertices[i + j])
				face.append(Vector2(point.x, point.y) * focal / (135.0 - point.z))
			var bounds := Rect2(face[0], Vector2.ZERO).expand(face[1]).expand(face[2])
			for x in range(floori(bounds.position.x), ceili(bounds.end.x)):
				for y in range(floori(bounds.position.y), ceili(bounds.end.y)):
					var pixel := Vector2(x, y) + Vector2.ONE * 0.5
					if Geometry2D.point_is_inside_triangle(pixel, face[0], face[1], face[2]):
						covered[pixel] = true
	return covered.size()


func anonymous_sections(parent: Node3D, size: float) -> Array:
	var effect := CombatEffect.new()
	parent.add_child(effect)
	var wreck := DestructionVfx.breakup_at(parent, parent.global_position, size)
	DestructionVfx.debris(effect, size, wreck)
	var result := []
	for part: MeshInstance3D in effect.get_children():
		result.append(part.mesh)
		result.append(part.transform)
	effect.free()
	return result


func destruction_checks() -> void:
	var pilot := Pilot.new()
	pilot.render_enabled = false
	pilot.ship_model = "phoenix"
	check(is_equal_approx(SectorVisuals.destruction_size(pilot), 3.5), "Phoenix destruction uses its smaller catalog diameter without rendering")
	pilot.ship_model = "liberator"
	check(is_equal_approx(SectorVisuals.destruction_size(pilot), 7.0), "Other player hulls retain the default exported diameter")
	pilot.free()
	check(DestructionVfx.wreck_profile(7.0, null) == DestructionVfx.GENERIC_WRECK and DestructionVfx.wreck_profile(8.0, null) == DestructionVfx.GENERIC_WRECK,
		"Pilot and unknown diameters use neutral fragments")
	var sizes: Array[float] = []
	var silhouettes := {}
	for kind in ["Scout", "Sentinel", "Heavy"]:
		var alien := Alien.new()
		alien.kind = kind
		root.add_child(alien)
		var bounds := AABB()
		var first := true
		for child in alien.model.find_children("*", "MeshInstance3D", true, false):
			var visual := child as MeshInstance3D
			for corner in range(8):
				var point := alien.to_local(visual.to_global(visual.get_aabb().get_endpoint(corner)))
				bounds = AABB(point, Vector3.ZERO) if first else bounds.expand(point)
				first = false
		var diameter := SectorVisuals.destruction_size(alien)
		sizes.append(diameter)
		check(absf(diameter - bounds.size.length()) < 0.001, kind + " explosion size matches its actual scaled visual bounds")
		check_wreck_sections(alien, bounds.size.x, silhouettes)
		alien.free()
	check(silhouettes.size() == 3, "Scout, Sentinel and Heavy have different leading shapes before scaling or paint")
	check(sizes[0] < sizes[1] and sizes[1] < sizes[2], "Scout, Sentinel and Heavy destruction sizes increase with the modeled ship")
	var overlord := Alien.new()
	overlord.kind = "Overlord"
	root.add_child(overlord)
	var direction := Vector3(1.0, -0.06, 0.2).normalized()
	var wing_hit := SectorVisuals.hull_contact(overlord, direction)
	var visual := overlord.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var wing_edge := overlord.to_local(visual.to_global(visual.get_aabb().end)).x
	check(is_equal_approx(wing_hit.x, wing_edge + direction.x * 0.08),
		"Overlord wing sparks reach its actual scaled mesh bounds")
	check(SectorVisuals.shield_radius(overlord) > 3.6,
		"Overlord shield presentation grows with the larger hull")
	# Keep the old short-ray regression independent of the authored hull's width.
	var wide_hull := MeshInstance3D.new()
	var wide_box := BoxMesh.new()
	wide_box.size = Vector3(50.0, 6.0, 12.0)
	wide_hull.mesh = wide_box
	wide_hull.scale = Vector3.ONE / overlord.model.scale
	overlord.model.add_child(wide_hull)
	check(not overlord.hull_visuals.is_empty(), "Hull contact caches the searched model meshes")
	# Replacing or reassigning the model clears the cached mesh search.
	overlord.model = overlord.model
	check(overlord.hull_visuals.is_empty(), "Assigning a model clears cached hull meshes")
	var wide_hit := SectorVisuals.hull_contact(overlord, direction)
	check(is_equal_approx(wide_hit.x, 25.0 + direction.x * 0.08),
		"Wide hull sparks reach the surface beyond the old 20 m ray")
	overlord.free()
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	sector.player.position = Vector3(200, 100, 50)
	sector.alien.position = Vector3(200, 100, 0)
	sector.alien.home_position = sector.alien.position
	sector.alien.take_damage(sector.alien.max_hull + sector.alien.max_shield + 1, sector.player)
	var id := sector.loot.next_id
	check(sector.loot.drops.has(id) and not sector.loot.is_presented(id), "Actual death creates loot state but hides the box during the explosion")
	var update: Dictionary = sector.loot.drops[id].duplicate(true)
	update["resources"] = {"prometium": 1}
	update["parts"] = {"korrath": 2, "vashar": 1}
	sector.loot.apply_drop(id, update)
	check(not sector.loot.is_presented(id), "Updating a drop during destruction does not expose its box early")
	sector.loot.apply_drop(999, {"position": sector.alien.position + Vector3(30, 0, 0), "resources": {"prometium": 1}, "ttl": 180.0})
	check(sector.loot.is_presented(999), "An explosion does not suppress unrelated nearby loot")
	var probe := ResourceLoot.box_mesh(true)
	var drop := sector.loot.meshes[id]
	check(drop.mesh == probe.mesh and drop.mesh == sector.loot.meshes[999].mesh
		and drop.material_override != probe.material_override and drop.material_override != sector.loot.meshes[999].material_override,
		"Cargo reuses the warmed prism with separate material tints for each drop")
	probe.free()
	var hud := LootHud.new()
	hud.sector = sector
	hud.draw_gate_parts()
	check(hud.captions.is_empty(), "Neither ordinary loot nor an unrevealed gate part gets a marker")
	await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
	check(sector.loot.is_presented(id) and not SectorVisuals.explosion_active(sector, sector.alien.position), "Loot becomes visible when the blast ends even while plates coast")
	hud.draw_gate_parts()
	check(hud.captions == ["3 GATE PARTS"] and hud.tints == [GalaxyGates.info("korrath")["glow"]], "Mixed gate parts share one marker tinted to match the box")
	update["parts"] = {"vashar": 1}
	sector.loot.apply_drop(id, update)
	hud.captions.clear()
	hud.tints.clear()
	hud.draw_gate_parts()
	check(hud.captions == ["1 GATE PART"] and hud.tints == [GalaxyGates.info("vashar")["glow"]], "Remaining Vashar part has its own faction tint and singular caption")
	update.erase("parts")
	sector.loot.apply_drop(id, update)
	hud.captions.clear()
	hud.draw_gate_parts()
	check(sector.loot.is_presented(id) and hud.captions.is_empty(), "Taking the parts leaves the remaining ore visible and unlabeled")
	hud.free()
	sector.loot.apply_drop(id, {})
	await process_frame
	check(not sector.loot.meshes.has(id), "Removing a drop cannot resurrect its visual")
	await snapshot_breakup_checks()
	sector.queue_free()
	await process_frame


func snapshot_breakup_checks() -> void:
	var combat := sector.session.combat
	var enemy := sector.alien
	enemy.reset_health()
	enemy.simulation_authority = false
	sector.settings.effects_quality = 2
	sector.settings.reduce_motion = false
	var point := enemy.position
	var size := SectorVisuals.destruction_size(enemy)
	var neighbour := Alien.new()
	neighbour.kind = enemy.kind
	neighbour.render_enabled = false
	sector.add_child(neighbour)
	neighbour.position = point
	neighbour.velocity = Vector3.DOWN * 8.0
	var live := combat.pack_alien(enemy)
	live["position"] = point - Vector3.RIGHT * 0.25
	combat.apply_alien(live, 6)
	var normal := Vector3(3, 0, 4).normalized()
	RocketEffect.spawn(sector, {"target": enemy.alien_id, "life": enemy.life, "id": "early", "kind": "r-310",
		"index": 0, "count": 1, "origin": enemy.position + normal * 20.0})
	RocketEffect.resolve(sector, "early", enemy.position, true)
	var pool := EffectParticles.pool(sector)
	var sparks := pool.emitters["blast_sparks"][pool.next_index["blast_sparks"] - 1] as GPUParticles3D
	check(sparks.global_basis.y.normalized().is_equal_approx(normal) and CombatVfx.recent_contact(enemy),
		"Even a rocket resolved before its first frame sprays back along its approach")
	# No final laser cue. The live sample after the rocket is the last motion.
	live = combat.pack_alien(enemy)
	live["position"] = point
	combat.apply_alien(live, 9)
	var dead := live.duplicate()
	dead.merge({"alive": false, "hull": 0.0, "position": point + Vector3.RIGHT * 0.002}, true)
	combat.apply_alien(dead, 12)
	var victim := DestructionVfx.snapshot_victim(sector, point, size)
	var wreck := DestructionVfx.breakup_at(sector, point, size, victim)
	check(victim == enemy and enemy.snapshot_buffer.samples.size() == 1 and wreck.drift.is_equal_approx(Vector3.RIGHT * 2.75),
		"The dead snapshot preserves the last live slope even with a closer same-size survivor")
	check(not wreck.rocket, "A delayed or lost laser cue cannot turn an earlier rocket into a replicated killing blow")
	neighbour.alive = false
	check(DestructionVfx.snapshot_victim(sector, point, size) == null, "Two possible victims leave the breakup neutral")
	neighbour.alive = true
	combat.apply_alien(live, 15)
	check(not enemy.vfx.has_drift, "Respawn discards wreck motion")
	live = live.duplicate()
	live["position"] = point + Vector3.UP * 0.25
	combat.apply_alien(live, 18)
	sector.session.active = true
	combat.show_explosion(point, size)
	sector.session.active = false
	var effect := get_nodes_in_group("destruction_feedback")[-1] as CombatEffect
	var pending := effect.pending_breakup
	check(pending.drift.is_zero_approx() and effect.global_position == point, "A cue before death never borrows a live ship's motion")
	var panels: Array[MeshInstance3D] = []
	for child in effect.get_children():
		if child is MeshInstance3D and child.material_override == SectorVisuals.effect_resource("debris_material"):
			panels.append(child)
	var tint: Color = enemy.tuning()["color"]
	check(not panels.is_empty() and panels.all(func(panel: MeshInstance3D): return panel.get_instance_shader_parameter("plating") != tint),
		"Unconfirmed wreckage does not borrow a live alien's paint")
	combat.apply_alien(dead, 21)
	check(pending.drift.is_equal_approx(Vector3.UP * 2.75) and effect.pending_breakup == null,
		"The later lethal snapshot supplies motion to the existing breakup")
	check(panels.all(func(panel: MeshInstance3D): return panel.get_instance_shader_parameter("plating") == tint),
		"The confirmed hull colours the existing pieces without replacing them")

	# Repeat after the plates detach but before the root expires. Step only
	# this cue's tweens so the narrow confirmation window is frame-rate independent.
	combat.apply_alien(live, 24)
	var previous := get_processed_tweens()
	sector.session.active = true
	combat.show_explosion(point, size)
	sector.session.active = false
	effect = get_nodes_in_group("destruction_feedback")[-1] as CombatEffect
	pending = effect.pending_breakup
	var plates := effect.get_children().filter(func(child: Node): return child.is_in_group("coasting_plates"))
	for tween: Tween in get_processed_tweens():
		if not previous.has(tween):
			tween.pause()
			tween.custom_step(1.15)
	await process_frame # Let expired offcuts leave the tree.
	check(plates.size() == 2 and plates.all(func(plate: Node): return plate.get_parent() == sector),
		"Both plates have left the pending blast before the death snapshot")
	combat.apply_alien(dead, 27)
	check(effect.pending_breakup == null and pending.panels.is_empty()
		and plates.all(func(plate: MeshInstance3D): return plate.get_instance_shader_parameter("plating") == tint),
		"Late confirmation paints detached plates and releases the panel references")
	CombatVfx.reset(sector)
	await process_frame
	check(not is_instance_valid(effect) and get_nodes_in_group("coasting_plates").is_empty(),
		"Reset clears the confirmed blast and its detached plates")
	# Reverse the message order for a banked Scout. No contact may supply
	# the hook's actual attitude until its own death confirms the cue.
	var scout := Alien.new()
	scout.kind = "Scout"
	sector.add_child(scout)
	scout.position = sector.player.position + Vector3.FORWARD * 116.0
	scout.rotation.y = PI
	scout.engaged = true
	scout.shield = 0.0
	scout._process(0.7)
	var seat := scout.scout_hook_pose()
	previous = get_processed_tweens()
	DestructionVfx.explosion(sector, scout.position, SectorVisuals.destruction_size(scout))
	effect = get_nodes_in_group("destruction_feedback")[-1] as CombatEffect
	pending = effect.pending_breakup
	var hook := pending.panels[0].get_ref() as MeshInstance3D
	var circles := [SectorVisuals.effect_resource("glow_material"), SectorVisuals.effect_resource("shockwave_material")]
	check(not pending.hook_pose.is_equal_approx(seat)
		and effect.get_children().all(func(child: Node): return not child is MeshInstance3D or child.material_override not in circles),
		"An early Scout cue starts from the catalog pose without a circular flash or pressure ring")
	DestructionVfx.snapshot_death(scout, scout.position, null)
	for tween: Tween in get_processed_tweens():
		if not previous.has(tween):
			tween.pause()
			tween.custom_step(0.02)
	check(pending.hook_pose.is_equal_approx(seat) and hook.global_basis.x.normalized().dot(seat.basis.x.normalized()) > 0.99
		and hook.get_instance_shader_parameter("rim_paint") == Alien.FLIGHT_RIMS["Scout"],
		"Death just after the cue restores the live Scout bank and amber rail before separation")
	scout.free()
	CombatVfx.reset(sector)
	await process_frame


func moving_shot_checks(player: Pilot, enemy: Alien) -> void:
	var origin := player.position
	var destination := enemy.position
	SectorVisuals.laser(sector, origin - player.basis.z * 3.0, destination, false, "x3", true)
	var bolt := get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	check(bolt.beam.get_instance_shader_parameter("fork") == 1.0, "High local laser has the full discharge fork")
	SectorVisuals.laser(sector, destination + Vector3.UP * 30.0, origin, true)
	var remote := get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	check(bolt.beam.get_instance_shader_parameter("crossfire") != true, "Shots from another direction keep the full pulse")
	remote.free()
	SectorVisuals.laser(sector, destination, origin, true)
	var reply := get_nodes_in_group("transient_feedback")[-1] as CombatEffect
	check(bolt.beam.get_instance_shader_parameter("crossfire") == true
		and reply.beam.get_instance_shader_parameter("crossfire") == true
		and reply.beam.sorting_offset > bolt.beam.sorting_offset, "Opposed shots share a narrower profile with red drawn last")
	reply.free()
	var muzzle := bolt.global_position
	var tip := bolt.contact.global_position
	player.position += Vector3.RIGHT
	enemy.position += Vector3.UP
	bolt._process(0.02)
	check(bolt.global_position.is_equal_approx(muzzle + Vector3.RIGHT)
		and bolt.contact.global_position.is_equal_approx(tip + Vector3.UP),
		"Local discharge and impact follow separate ships")
	enemy.hide()
	player.position += Vector3.RIGHT
	enemy.position += Vector3.UP
	bolt._process(0.02)
	check(bolt.contact.global_position.is_equal_approx(tip + Vector3.UP)
		and (bolt.beam.global_position * 2.0 - bolt.global_position).is_equal_approx(tip + Vector3.UP),
		"The tip stays at the wreck while the muzzle travels")
	enemy.show()
	player.position = origin
	enemy.position = destination
	bolt.free()


func sector_effect_checks() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	sector.settings.effects_quality = 2
	var player := sector.player
	var enemy := sector.alien
	player.position = Vector3(200, 100, 50)
	enemy.position = player.position + Vector3(0, 0, -30)
	enemy.home_position = enemy.position
	await process_frame
	moving_shot_checks(player, enemy)
	# Pooled particles: bursts reuse a fixed set of emitters and allocate nothing once warm.
	SectorVisuals.laser(sector, player.position, enemy.position, false)
	enemy.present_impact(false, true)
	SectorVisuals.explosion(sector, enemy.position + Vector3(0, 0, -15), 10.0)
	var pool := sector.get_node_or_null(EffectParticles.POOL_NAME) as EffectParticles
	check(pool != null, "Rendered sectors create one particle pool on first use")
	var spray := pool.emitters["sparks"][pool.next_index["sparks"] - 1] as GPUParticles3D
	var fan := SectorVisuals.effect_resource("spall") as ArrayMesh
	check(fan.surface_get_array_len(0) == 72 and get_nodes_in_group("transient_feedback").any(
		func(root_node: Node): return root_node.find_children("*", "MeshInstance3D", true, false).any(
			func(part: MeshInstance3D): return part.mesh == fan)),
		"High hull hits add the shared twelve-chip fan")
	var alignment := spray.global_basis.y.normalized().dot(enemy.position.direction_to(player.position))
	check(alignment > 0.25 and alignment < 0.7 and spray.amount_ratio < 0.8,
		"Hull sparks form an oblique fan instead of a full burst aligned with the beam")
	var emitters := pool.get_child_count()
	var debris_before := pool.started["hit_debris"].duplicate()
	var embers_before := pool.started["hit_embers"].duplicate()
	player.present_impact(false, true)
	var pilot_spray := pool.emitters["sparks"][pool.next_index["sparks"] - 1] as GPUParticles3D
	check(pilot_spray.lifetime / pilot_spray.speed_scale < 0.3 and pool.started["hit_debris"] == debris_before and pool.started["hit_embers"] == embers_before,
		"Pilot hits shed short sparks without long-lived glowing chunks or embers")
	var expected := 0
	for kind: String in EffectParticles.KINDS:
		expected += int(EffectParticles.KINDS[kind]["emitters"])
	check(emitters == expected, "The pool holds a fixed emitter count per particle kind")
	check(pool.get_children().all(func(emitter: GPUParticles3D) -> bool: return emitter.fixed_fps > 0 and emitter.interpolate), "Pooled particles step at a fixed rate, so long bursts survive on Compatibility")
	var compatibility := not CombatVfx.cinematic()
	var shield_look := SectorVisuals.effect_resource("shield_material") as ShaderMaterial
	var fire_look := SectorVisuals.effect_resource("fireball_material") as ShaderMaterial
	check(is_equal_approx(float(shield_look.get_shader_parameter("dome_gain")), CombatVfx.COMPATIBILITY_DOME_GAIN if compatibility else 1.0) and is_equal_approx(float(fire_look.get_shader_parameter("highlight_rolloff")), 1.0 if compatibility else 0.0), "Only Compatibility lifts the shield dome and whitens flame highlights, standing in for HDR glow")
	await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	for index in range(200):
		EffectParticles.burst(sector, "sparks", enemy.position, Vector3.UP, 1.0)
		EffectParticles.burst(sector, "smoke", enemy.position, Vector3.ZERO, 1.0)
	check(Performance.get_monitor(Performance.OBJECT_COUNT) == objects and pool.get_child_count() == emitters, "Repeated particle bursts reuse pooled emitters without allocating")
	# Hull hits leave a bounded set of molten marks that are reused.
	for index in range(10):
		enemy.present_impact(false, true)
	var marks := enemy.vfx.scorch_marks
	check(marks.size() == CombatVfx.SCORCH_MARKS and enemy.find_children("Scorch*", "MeshInstance3D", false, false).size() == CombatVfx.SCORCH_MARKS, "Hull scorch marks are capped and recycled per ship")
	# Replicated snapshots present before assigning health; a 10 -> 0 shield update must still shatter.
	var combat := sector.session.combat
	enemy.reset_health()
	enemy.shield = 10.0
	enemy.set_meta("feedback_health_received", true)
	var snapshot := {"hull": enemy.hull, "shield": 0.0, "alive": true, "since_hit": 0.0}
	combat.apply_health(enemy, snapshot)
	var shell := (get_nodes_in_group("transient_feedback")[-1] as CombatEffect).get_child(0) as MeshInstance3D
	check(float(shell.get_instance_shader_parameter("shatter")) == 1.0 and enemy.shield == 0.0, "A replicated snapshot that empties the shield plays the shatter")
	enemy.shield = 30.0
	snapshot["shield"] = 20.0
	combat.apply_health(enemy, snapshot)
	shell = (get_nodes_in_group("transient_feedback")[-1] as CombatEffect).get_child(0) as MeshInstance3D
	check(float(shell.get_instance_shader_parameter("shatter")) == 0.0, "A replicated partial shield hit ripples without shattering")
	check(is_equal_approx(float(shell.get_instance_shader_parameter("charge")), 30.0 / enemy.max_shield), "A weak shield's ripple carries its remaining charge, so the dome is fainter")
	# The authority path breaks the shield through take_damage.
	enemy.reset_health()
	enemy.take_damage(enemy.shield / maxf(enemy.shield_absorption, 0.01) + 1.0, null)
	shell = (get_nodes_in_group("transient_feedback")[-1] as CombatEffect).get_child(0) as MeshInstance3D
	check(enemy.alive and float(shell.get_instance_shader_parameter("shatter")) == 1.0, "Direct damage that empties the shield shatters it")
	# The break sheds hex shards around the hit, sparks the hull, then leaves no dome.
	var breaking := shell.get_parent() as CombatEffect
	var has_outline := false
	var has_breach := false
	for light: MeshInstance3D in breaking.find_children("*", "MeshInstance3D", true, false):
		if light.material_override == SectorVisuals.effect_resource("glow_material"):
			if light.position.is_zero_approx():
				has_outline = true
			elif light.get_instance_shader_parameter("star") == true:
				has_breach = true
	check(has_breach and not has_outline, "The breach flashes at the impact without a glow outlining the broken shield")
	var shards := breaking.get_node_or_null("ShieldShards") as MeshInstance3D
	check(shards != null and shards.mesh == SectorVisuals.effect_resource("shield_shards") and shards.material_override == SectorVisuals.effect_resource("shards_material"), "A shield break sheds hex shards")
	var hit_direction: Vector3 = shell.get_instance_shader_parameter("hit_direction")
	check(shards != null and shards.basis.z.normalized().is_equal_approx(hit_direction.normalized()), "The shards tear away around the impact")
	var shard_mesh := SectorVisuals.effect_resource("shield_shards") as ArrayMesh
	check(shard_mesh.get_faces().size() >= 40 * 18, "The shed patch holds dozens of hex plates in one mesh")
	var spark_starts := pool.started["sparks"].duplicate()
	await create_timer(0.2).timeout
	check(pool.started["sparks"] != spark_starts, "The shot carries through to the hull in sparks after the shield breaks")
	await create_timer(CombatVfx.SHATTER_DURATION).timeout
	check(not is_instance_valid(breaking), "Nothing of the broken shield stays on screen")
	enemy.reset_health()
	check(marks.all(func(mark: MeshInstance3D): return not mark.visible), "Rescue and respawn clear molten hull marks")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	# A kill's lingering embers survive any number of later hull hits.
	SectorVisuals.explosion(sector, enemy.position + Vector3(0, 0, -15), 10.0)
	var blast_starts := pool.started["embers"].duplicate()
	var blast_smoke := pool.started["smoke"].duplicate()
	for index in range(40):
		enemy.present_impact(false, true)
		SectorVisuals.laser(sector, player.position, enemy.position, false)
	check(pool.started["embers"] == blast_starts and pool.started["smoke"] == blast_smoke, "Hull hits and lasers never restart a kill's embers or smoke")
	SectorVisuals.explosion(sector, enemy.position + Vector3(0, 0, -15), 10.0)
	var reused := 0
	for index in range(blast_starts.size()):
		if pool.started["embers"][index] != blast_starts[index]:
			reused += 1
			check(blast_starts[index] < 0, "A new kill takes a free ember slot before cutting a live one")
	check(reused == 1, "Each kill starts exactly one ember burst")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	# Effect lights share one cap across lasers and blasts, and a busy fight saturates it.
	for index in range(30):
		SectorVisuals.explosion(sector, enemy.position + Vector3(index * 3, 0, 0), 8.0)
		SectorVisuals.laser(sector, player.position, enemy.position, false)
	check(get_nodes_in_group("effect_lights").size() == SectorVisuals.EFFECT_LIGHT_LIMIT, "Laser and blast lights fill, but never exceed, the 12-light cap")
	check(get_nodes_in_group("coasting_plates").size() == CombatVfx.COASTING_LIMIT, "Simultaneous kills reserve a bounded number of lingering plates")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	# Camera shake follows hits on the local pilot and settles back to the rest pose.
	player.present_impact(false, true)
	var shake := player.camera.get_node_or_null(CameraShake.NODE_NAME) as CameraShake
	check(shake != null and shake.trauma > 0.0, "Hull hits on the local pilot shake the chase camera")
	var trauma := shake.trauma
	enemy.present_impact(false, true)
	enemy.present_impact(true, false)
	check(trauma > 0.0 and is_equal_approx(shake.trauma, trauma), "Hits on other ships do not shake the local camera")
	var deadline := Time.get_ticks_msec() + 3000
	while shake.is_processing() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(player.camera.h_offset == 0.0 and player.camera.v_offset == 0.0 and absf(player.camera.rotation.z) < 0.00001 and not shake.is_processing(), "Shake decays to the exact rest pose and stops processing")
	# Loading passes draw one probe holding every effect material and particle shader.
	check(BrowserWarmup.probe_factories.count(CombatVfx.build_warm_probe) == 1,
		"Each loading pass includes exactly one combat effects probe")
	var probe := CombatVfx.build_warm_probe()
	var warmed := {}
	for emitter: GPUParticles3D in probe.find_children("*", "GPUParticles3D", true, false):
		if emitter.emitting and not emitter.local_coords:
			warmed[emitter.draw_pass_1] = true
	for look: String in ["sparks", "embers", "debris", "shards", "smoke"]:
		check(warmed.has(EffectParticles.draw_mesh(look)), "Warm-up draws the live world-space %s variant" % look)
	check(probe.has_node("EffectLightWarmup") == (not CombatVfx.cinematic()), "Only Compatibility needs a light to warm lit variants")
	var drawn := {}
	for visual: GeometryInstance3D in probe.find_children("*", "GeometryInstance3D", true, false):
		if visual is MeshInstance3D and visual.material_override != null:
			drawn[visual.material_override] = true
		elif visual is GPUParticles3D:
			drawn[visual.draw_pass_1.surface_get_material(0)] = true
	var effect_keys := ["glow_material", "laser_material", "fireball_material", "shockwave_material", "scorch_material", "streak_material", "shield_material", "debris_material", "shards_material", "spall_material", "fracture_material", "surge_material", "wake_material", "pilot_crest_material"]
	check(effect_keys.all(func(key: String) -> bool: return drawn.has(SectorVisuals.effect_resource(key))) and drawn.size() >= effect_keys.size() + 3, "The warm-up probe draws every effect material and the particle looks")
	probe.free()
	# Blasts below the heat-ring size skip it; ship kills get one, and charred fragments fly.
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	var effect_meshes := func(surface: String) -> Array:
		var found := []
		for effect: Node in get_nodes_in_group("transient_feedback"):
			for visual: MeshInstance3D in effect.find_children("*", "MeshInstance3D", true, false):
				if visual.material_override == SectorVisuals.effect_resource(surface):
					found.append(visual)
		return found
	var scout := sector.aliens[1] as Alien
	var bank := player.model.global_basis
	player.model.global_basis = bank.rotated(Vector3.FORWARD, 0.62)
	var up := player.model.global_basis.y.normalized()
	for ray: Vector3 in [Vector3.FORWARD, Vector3(1, 0.2, 0.4).normalized(), up]:
		CombatVfx.record_contact(player, ray, false)
		SectorVisuals.impact(player, player.position, true, true, false)
		CombatVfx.record_contact(player, ray, false)
		SectorVisuals.impact(player, player.position, true, true, true)
		var crests: Array = effect_meshes.call("pilot_crest_material")
		check(crests.size() == 2 and crests[0].get_instance_shader_parameter("shatter") == 0.0
			and crests[1].get_instance_shader_parameter("shatter") == 1.0,
			"Only depletion tears the pilot's crest, even when both hits damage the hull")
		var splinters: Array = effect_meshes.call("shards_material")
		if crests.size() == 2:
			var frame: Basis = crests[0].global_basis.orthonormalized()
			check(frame.z.is_equal_approx(ray) and (ray == up or frame.y.is_equal_approx(up.slide(ray).normalized())),
				"The crest starts at the incoming ray and banks with the ship, including polar hits")
			check(splinters.size() == 1 and splinters[0].get_instance_shader_parameter("splinters") == true
				and splinters[0].global_basis.is_equal_approx(crests[1].global_basis),
				"One batch of ice flecks follows the torn lips only on overload")
		for effect in get_nodes_in_group("transient_feedback"):
			effect.free()
	player.model.global_basis = bank
	SectorVisuals.impact(scout, scout.position, true, true)
	SectorVisuals.impact(scout, scout.position, true, true, true)
	SectorVisuals.impact(scout, scout.position, false, true)
	var fronts: Array = effect_meshes.call("surge_material")
	check(fronts.size() == 2 and fronts[0].get_instance_shader_parameter("shatter") == 0.0
		and fronts[1].get_instance_shader_parameter("shatter") == 1.0,
		"Only a depleted shield releases the wave, leakage keeps it intact and exposed armor skips it")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	var diameter := SectorVisuals.destruction_size(scout)
	var before_split := get_processed_tweens()
	SectorVisuals.explosion(sector, scout.position, diameter, scout)
	var trails: Array = effect_meshes.call("wake_material")
	var metal: Array = effect_meshes.call("debris_material")
	check(trails.size() == 3 and metal.size() == 5, "Three Scout trails and five connected pieces fit the debris budget")
	var halves: Array = effect_meshes.call("fracture_material")
	check(halves.size() == 2 and halves[0].mesh == halves[1].mesh
		and halves[0].get_instance_shader_parameter("side") == -halves[1].get_instance_shader_parameter("side"),
		"Scout ignition cuts the shared hull along opposite sides of one seam")
	check(effect_meshes.call("fireball_material").filter(func(puff):
		return puff.get_instance_shader_parameter("jet") == 1.0).size() == 2,
		"Two jets vent through the Scout drive")
	var gas: Array = effect_meshes.call("fireball_material")
	var lobes := gas.filter(func(puff): return puff.get_instance_shader_parameter("billow") == true)
	var behind_drive: Vector3 = lobes[2].position if lobes.size() == 3 else Vector3.ZERO
	check(gas.size() == 6 and lobes.size() == 3 and not lobes.any(func(puff): return puff.visible),
		"Scout gas waits behind the contact flash and stays within the six-puff budget")
	var split_tweens := get_processed_tweens().filter(func(tween: Tween): return not before_split.has(tween))
	for tween: Tween in split_tweens:
		tween.pause()
		tween.custom_step(0.16)
	check(lobes.size() == 3 and lobes[0].visible and lobes[1].visible and not lobes[2].visible,
		"Pressure fills the initial blast before the detached drive ignites")
	for tween: Tween in split_tweens:
		if tween.is_valid():
			tween.custom_step(0.22)
	if lobes.size() == 3 and halves.size() == 2:
		var burn := lobes[2] as MeshInstance3D
		# Either drive may light, depending on which is still inside the chase lens.
		check(burn.visible and burn.position.length() > diameter and halves.any(func(half):
			return burn.position.is_equal_approx(half.position + behind_drive)),
			"The late burst stays directly behind one of the two departing drives")
	var anchors := halves + metal.filter(func(part): return part.mesh == SectorVisuals.effect_resource("fragment_sweep"))
	for piece: MeshInstance3D in anchors:
		check(trails.any(func(trail: MeshInstance3D):
			return trail.visible and trail.to_global(Vector3.RIGHT * 0.5).distance_to(piece.global_position) < 0.001),
			"The end of a burning trail follows each Scout hull half and the rising hook")
	for tween: Tween in split_tweens:
		if tween.is_valid():
			tween.custom_step(0.65)
	check(trails.all(func(trail: MeshInstance3D): return trail.is_queued_for_deletion()),
		"The trails clear before the coasting plates detach and loot appears")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	SectorVisuals.explosion(sector, enemy.position, CombatVfx.SHOCKWAVE_MIN_SIZE - 1.0)
	check(effect_meshes.call("shockwave_material").is_empty(), "Small blasts skip the shockwave")
	SectorVisuals.explosion(sector, enemy.position + Vector3(20, 0, 0), 8.0)
	var waves: Array = effect_meshes.call("shockwave_material")
	check(waves.size() == 1 and (waves[0] as MeshInstance3D).scale.x >= 8.0 * 4.0
		and (waves[0] as MeshInstance3D).scale.x <= 8.0 * 4.6 + 0.01, "One expanding vapor front clears the fireball at combat distance")
	var fragments: Array = effect_meshes.call("debris_material")
	var shapes := {}
	for fragment: MeshInstance3D in fragments:
		shapes[fragment.mesh] = true
	check(fragments.size() >= 5 and fragments.all(func(fragment: MeshInstance3D) -> bool: return fragment.mesh is ArrayMesh) and shapes.size() == 3, "Kill debris uses varied, irregular hull fragments rather than boxes")
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	shake.settle()
	var coasting_before := get_nodes_in_group("coasting_plates").size()
	sector.settings.reduce_motion = true
	SectorVisuals.impact(player, player.position, true, true, true)
	SectorVisuals.explosion(sector, scout.position, diameter, scout)
	check(effect_meshes.call("pilot_crest_material").is_empty() and not effect_meshes.call("fireball_material").any(
		func(puff): return puff.get_instance_shader_parameter("billow") == true),
		"Reduced motion skips the pilot crest and the enlarged Scout ignition")
	SectorVisuals.laser(sector, player.position, scout.position, false, "x3", true)
	SectorVisuals.impact(scout, scout.position, true, true, true)
	check(effect_meshes.call("surge_material").is_empty() and effect_meshes.call("wake_material").is_empty(),
		"High with reduced motion omits the shield sweep and burning trails")
	check(effect_meshes.call("fracture_material").is_empty()
		and effect_meshes.call("laser_material")[0].get_instance_shader_parameter("fork") != 1.0,
		"Reduced motion omits the rolling halves and travelling fork")
	check(effect_meshes.call("shockwave_material").is_empty() and shake.trauma == 0.0 and get_nodes_in_group("coasting_plates").size() == coasting_before and not effect_meshes.call("debris_material").is_empty(),
		"Reduce motion retains the breakup without distortion or camera shake")
	sector.settings.reduce_motion = false
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	# Pooled debris tumbles as real hull chunks, never as glowing streaks that read as lasers.
	var debris_mesh := EffectParticles.draw_mesh("debris")
	var debris_shapes := {}
	for color: Color in (debris_mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray):
		debris_shapes[snappedf(color.g, 0.5)] = true
	check(debris_mesh is ArrayMesh and debris_shapes.size() == 3, "Pooled debris draws all three hull fragment shapes")
	check(debris_mesh.surface_get_material(0).shader == EffectParticles.DEBRIS_SHADER and not EffectParticles.process_material("debris").particle_flag_align_y, "Pooled debris tumbles as lit chunks instead of velocity-aligned streaks")
	# Smoke is lit, so the sun gives each puff a bright and a shadowed side.
	var smoke_shader := (EffectParticles.draw_mesh("smoke").surface_get_material(0) as ShaderMaterial).shader
	check(not smoke_shader.code.contains("unshaded") and EffectParticles.KINDS["smoke"]["lifetime"] >= 3.0, "Kill smoke is a lit volume that lingers")
	# Gate transit reuses one node on the camera.
	WarpTransit.play(sector)
	WarpTransit.play(sector)
	check(player.camera.find_children("*", "WarpTransit", false, false).size() == 1, "Repeated gate transits reuse one tunnel")
	check(player.camera.fov > 80.0, "Gate transit kicks the field of view")
	# Boost engagement flashes the nozzles once.
	var exhaust := player.model.find_child("Exhaust", true, false) as ShipExhaust
	if exhaust != null:
		var before := get_nodes_in_group("transient_feedback").size()
		CombatVfx.boost_burst(exhaust)
		check(get_nodes_in_group("transient_feedback").size() == before + 1, "Boost engagement adds one nozzle burst")
		CombatVfx.boost_burst(exhaust)
		check(get_nodes_in_group("transient_feedback").size() == before + 1, "Boost bursts are rate-limited, so flickering boost state cannot stack flashes")
	# Changing the effect level clears everything outside the effect roots as well.
	SectorVisuals.explosion(sector, enemy.position, 10.0)
	enemy.present_impact(false, true)
	player.present_impact(true, true)
	WarpTransit.play(sector)
	var transit := player.camera.get_node(WarpTransit.NODE_NAME) as WarpTransit
	var trail := RocketEffect.smoke_trail()
	sector.add_child(trail)
	trail.add_to_group("rocket_trails")
	sector.settings.effects_quality = 1
	SectorVisuals.apply_graphics(sector, sector.settings)
	await process_frame
	check(get_nodes_in_group("transient_feedback").is_empty() and get_nodes_in_group("rocket_trails").is_empty(), "Effect-level changes free effect roots and detached rocket trails")
	check(sector.get_node_or_null(EffectParticles.POOL_NAME) == null, "Effect-level changes drop live pooled particles")
	check(enemy.vfx.scorch_marks.all(func(mark: MeshInstance3D): return not mark.visible), "Effect-level changes hide molten hull marks")
	check(shake.trauma == 0.0 and player.camera.h_offset == 0.0 and not transit.visible and player.camera.fov <= 83.0, "Effect-level changes settle shake, transit and the field-of-view kick")
	# Off creates no roots, particles or shake.
	sector.settings.effects_quality = 0
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	shake.trauma = 0.0
	SectorVisuals.laser(sector, player.position, enemy.position, false)
	enemy.present_impact(true, true)
	SectorVisuals.explosion(sector, enemy.position, 10.0)
	check(get_nodes_in_group("transient_feedback").is_empty() and EffectParticles.pool(sector) == null and shake.trauma == 0.0, "Effects Off creates no roots, particles or camera shake")
	check(WarpTransit.play(sector) == null, "Effects Off skips the gate transit effect")
	sector.free()
	# Dedicated servers build no presentation, even with High effects selected.
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	sector.dedicated_server = true
	root.add_child(sector)
	sector.set_physics_process(false)
	sector.settings.effects_quality = 2
	SectorVisuals.laser(sector, Vector3.ZERO, Vector3(0, 0, -30), false)
	SectorVisuals.explosion(sector, Vector3(0, 0, -30), 10.0)
	CombatVfx.rocket_blast(sector, Vector3(0, 0, -30), true)
	CameraShake.add(sector, 1.0)
	check(get_nodes_in_group("transient_feedback").is_empty() and sector.get_node_or_null(EffectParticles.POOL_NAME) == null, "Dedicated servers create no effect roots or particle pools")
	sector.free()
