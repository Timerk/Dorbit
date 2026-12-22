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
	var burning := get_nodes_in_group(ShipWreck.GROUP).size()
	check(burning > 0 and burning <= ShipWreck.LIMIT, "Only a bounded number of wrecks outlive a saturated blast")
	CombatVfx.reset(world)
	await process_frame
	check(get_nodes_in_group(ShipWreck.GROUP).is_empty(), "Effect reset clears the wrecks")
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
	check(is_equal_approx(endpoint.distance_to(model.global_position), SectorVisuals.PILOT_SHIELD_RADIUS), "A shielded pilot still intercepts the shot at the dome")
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


## The wreck of the latest kill, stepped by hand instead of by the frame rate.
func latest_wreck() -> ShipWreck:
	var wreck := get_nodes_in_group(ShipWreck.GROUP)[-1] as ShipWreck
	wreck.set_process(false)
	return wreck


func step(wreck: ShipWreck, until: float) -> void:
	while wreck.age < until:
		wreck.advance(minf(1.0 / 30.0, until - wreck.age + 0.0001))


func clear_kills(context: Node) -> void:
	CombatVfx.reset(context)
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	for wreck in get_nodes_in_group(ShipWreck.GROUP):
		wreck.free()


func breakup_checks(world: Node3D, ship: SpaceShip) -> void:
	ship.reset_health()
	ship.shield = 0.0
	ship.velocity = Vector3.RIGHT * 6.0
	var point := ship.global_position
	var size := SectorVisuals.destruction_size(ship)
	SectorVisuals.laser(world, point + Vector3.BACK * 50.0, point, false)
	ship.take_damage(ship.hull + 1.0, null)
	SectorVisuals.explosion(world, point, size, ship)
	var wreck := latest_wreck()
	check(ship.velocity.is_zero_approx() and wreck.drift.x > 0.0 and wreck.drift.z < 0.0,
		"Destruction retains pre-death motion and the laser impulse after the hidden body stops")
	var blast := get_nodes_in_group("destruction_feedback")[0] as CombatEffect
	check(blast.global_position.is_equal_approx(point) and wreck.get_parent() == world and not blast.is_ancestor_of(wreck),
		"The wreck lives beside the root that times the loot")
	SectorVisuals.explosion(world, point + Vector3.UP * 30, size)
	var stray := latest_wreck()
	step(stray, stray.break_time + 0.02)
	check(stray != wreck and stray.drift.is_zero_approx() and stray.hull == null and not stray.gases.is_empty(),
		"An unmatched destruction cue burns without a hull or a nearby fight's momentum")
	await create_timer(SectorVisuals.EXPLOSION_DURATION + 0.1).timeout
	check(not is_instance_valid(blast) and is_instance_valid(wreck) and get_nodes_in_group("destruction_feedback").is_empty(),
		"The loot cue expires while the wreck is still tumbling")
	clear_kills(world)
	ship.reset_health()
	CombatVfx.rocket_blast(world, point, true)
	check(not CombatVfx.recent_contact(ship) and get_nodes_in_group("destruction_feedback").is_empty(),
		"A missing rocket never marks a nearby hull or creates a destruction root")
	CombatVfx.record_contact(ship, Vector3.RIGHT, true)
	ship.take_damage(1.0, null)
	ship.take_damage(ship.hull + ship.shield + 1.0, null)
	SectorVisuals.explosion(world, point, size, ship)
	wreck = latest_wreck()
	check(not wreck.rocket and wreck.drift.is_zero_approx(), "An earlier nonlethal rocket cannot supply the killing impulse")
	ship.reset_health()
	CombatVfx.record_contact(ship, Vector3.RIGHT, true)
	ship.take_damage(ship.hull + ship.shield + 1.0, null)
	SectorVisuals.explosion(world, point, size, ship)
	wreck = latest_wreck()
	check(wreck.rocket and wreck.drift.x < 0.0, "A direct lethal rocket retains its faster breakup and impulse")
	clear_kills(world)


## Every alien and every pilot hull breaks up as itself, whatever model it uses.
func fleet_wreck_checks() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var roster: Array[String] = []
	roster.assign(Alien.TYPES.keys() + ShipCatalog.MODELS.keys())
	for kind in roster:
		var ship: SpaceShip
		if Alien.TYPES.has(kind):
			ship = Alien.new()
			(ship as Alien).kind = kind
		else:
			ship = Pilot.new()
			(ship as Pilot).ship_model = kind
		world.add_child(ship)
		ship.set_physics_process(false)
		if kind in ["Scout", "Overlord", "liberator"]:
			HullFracture.prepare(ship.model)
			check(HullFracture._layouts.has(HullFracture.from_model(ship.model).key), kind + " breaks along lines prepared while loading")
			var rehearsal := HullFracture.rehearsal(ship.model)
			var stand_in := rehearsal.get_child(0) as MeshInstance3D
			check(stand_in.mesh == HullFracture.from_model(ship.model).parts[0].mesh and stand_in.material_override == SectorVisuals.effect_resource("wreck_material"),
				kind + " is drawn in the wreck shader before its first kill")
			rehearsal.free()
		check_wreck(world, ship, kind)
		clear_kills(world)
	world.free()


func check_wreck(world: Node3D, ship: SpaceShip, kind: String) -> void:
	var size := SectorVisuals.destruction_size(ship)
	var forward := -ship.global_basis.z
	var hull := HullFracture.of(ship)
	var visuals := {}
	for visual: MeshInstance3D in ship.find_children("*", "MeshInstance3D", true, false):
		visuals[visual.mesh] = visual
	ship.velocity = forward * 20.0
	ship.vfx.capture_drift(ship.velocity)
	ship.alive = false
	SectorVisuals.explosion(world, ship.global_position, size, ship)
	var wreck := latest_wreck()
	var whole := (1 << wreck.cells.size()) - 1
	check(wreck.sections.size() == 1 and wreck.sections[0].cells == whole and wreck.sections[0].nodes.size() == hull.parts.size(),
		kind + " keeps its whole hull until the blast lets go")
	var own := true
	var finish := true
	for index in wreck.sections[0].nodes.size():
		var node := wreck.sections[0].nodes[index]
		var part := wreck.sections[0].parts[index]
		own = own and visuals.has(node.mesh)
		if visuals.has(node.mesh):
			own = own and node.global_transform.is_equal_approx((visuals[node.mesh] as MeshInstance3D).global_transform) \
				or hull.parts.size() > 1
		for surface in node.mesh.get_surface_count():
			var worn := node.get_surface_override_material(surface) as ShaderMaterial
			finish = finish and worn != null and worn.shader == HullFracture.SHADER
			var live := part.finishes[surface] as BaseMaterial3D
			if live != null and worn != null:
				finish = finish and worn.get_shader_parameter("paint") == live.albedo_color \
					and worn.get_shader_parameter("paint_map") == live.albedo_texture
	check(own, kind + " wreckage is the ship's own mesh, exactly where it died")
	check(finish, kind + " wreckage wears the finish the ship died in")
	# The original ship may respawn or leave at any point from here on.
	ship.free()
	var boss := size >= ShipWreck.BOSS_SIZE
	if boss:
		check(wreck.break_time > 2.0 and wreck.end_time > 9.0 and wreck.events.size() >= 20, kind + " dies as a staged set piece")
	elif size >= 16.0:
		check(wreck.break_time > 0.25 and wreck.break_time < 1.2, kind + " detonates inside before its hull lets go")
	else:
		check(wreck.break_time < 0.1 and wreck.end_time < 3.5, kind + " dies fast and sharp")
	var start := wreck.origin
	step(wreck, wreck.break_time + 0.02)
	var seen := 0
	var apart := true
	for section in wreck.sections:
		apart = apart and section.freed and seen & section.cells == 0 and not section.nodes.is_empty()
		seen |= section.cells
	check(wreck.broken and wreck.sections.size() >= 3 and apart and seen == whole,
		kind + " splits into sections that share out the whole hull")
	var before := wreck.sections[0].basis
	step(wreck, wreck.break_time + 0.8)
	var momentum := Vector3.ZERO
	var turning := true
	for section in wreck.sections:
		momentum += section.velocity * section.share
		turning = turning and not section.spin.is_zero_approx()
	check(turning and not wreck.sections[0].basis.is_equal_approx(before) and (wreck.origin - start).dot(forward) >= 0.0
		and momentum.dot(forward) > 0.0, kind + " pieces tumble on along the ship's course")
	check(wreck.gases.size() <= ShipWreck.GAS_LIMIT and wreck.lights.size() <= ShipWreck.LIGHT_BUDGET,
		kind + " stays inside the gas and light budgets")
	step(wreck, wreck.end_time)
	for gas in wreck.gases:
		if is_instance_valid(gas.node):
			gas.node.free()
	wreck.advance(0.01)
	check(wreck.is_queued_for_deletion() and wreck.sections.all(func(section: ShipWreck.Section) -> bool:
		return section.nodes.all(func(node: MeshInstance3D) -> bool: return not node.visible)),
		kind + " burns away completely")


func destruction_checks() -> void:
	var pilot := Pilot.new()
	pilot.render_enabled = false
	pilot.ship_model = "phoenix"
	check(is_equal_approx(SectorVisuals.destruction_size(pilot), 3.5), "Phoenix destruction uses its smaller catalog diameter without rendering")
	pilot.ship_model = "liberator"
	check(is_equal_approx(SectorVisuals.destruction_size(pilot), 7.0), "Other player hulls retain the default exported diameter")
	pilot.free()
	await fleet_wreck_checks()
	var sizes: Array[float] = []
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
		alien.free()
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
	check(SectorVisuals.shield_reach(overlord, direction) > wing_hit.length(),
		"Overlord shots stop at a shield outside the wing")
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
	check(sector.loot.is_presented(id) and not SectorVisuals.explosion_active(sector, sector.alien.position), "Loot becomes visible when the blast ends even while the wreck tumbles on")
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
	DestructionVfx.explosion(sector, point, size, victim)
	var wreck := latest_wreck()
	check(victim == enemy and enemy.snapshot_buffer.samples.size() == 1 and wreck.drift.is_equal_approx(Vector3.RIGHT * 2.75),
		"The dead snapshot preserves the last live slope even with a closer same-size survivor")
	check(not wreck.rocket and wreck.hull != null, "A delayed or lost laser cue cannot turn an earlier rocket into a replicated killing blow")
	clear_kills(sector)
	neighbour.alive = false
	check(DestructionVfx.snapshot_victim(sector, point, size) == null, "Two possible victims leave the breakup neutral")
	neighbour.alive = true
	combat.apply_alien(live, 15)
	check(not enemy.vfx.has_drift and enemy.vfx.hull == null, "Respawn discards wreck motion and hull")
	live = live.duplicate()
	live["position"] = point + Vector3.UP * 0.25
	combat.apply_alien(live, 18)
	sector.session.active = true
	combat.show_explosion(point, size)
	sector.session.active = false
	var effect := get_nodes_in_group("destruction_feedback")[-1] as CombatEffect
	var pending := effect.pending_breakup
	pending.set_process(false)
	check(pending.drift.is_zero_approx() and effect.global_position == point, "A cue before death never borrows a live ship's motion")
	check(pending.hull == null and pending.sections.is_empty(),
		"Until death is confirmed the blast is fire alone, around the ship still drawn")
	combat.apply_alien(dead, 21)
	check(pending.drift.is_equal_approx(Vector3.UP * 2.75) and effect.pending_breakup == null,
		"The later lethal snapshot supplies motion to the existing breakup")
	check(pending.hull != null and pending.sections.size() == 1, "The confirmed hull joins the blast already burning")

	# Repeat with the confirmation after the blast has let go.
	combat.apply_alien(live, 24)
	sector.session.active = true
	combat.show_explosion(point, size)
	sector.session.active = false
	effect = get_nodes_in_group("destruction_feedback")[-1] as CombatEffect
	pending = effect.pending_breakup
	pending.set_process(false)
	step(pending, pending.break_time + 0.2)
	check(pending.broken and pending.sections.is_empty(), "A blast without a hull still runs its course")
	combat.apply_alien(dead, 27)
	check(effect.pending_breakup == null and pending.sections.size() >= 3 and pending.sections.all(
		func(section: ShipWreck.Section) -> bool: return section.freed),
		"Late confirmation throws the real sections out of the running blast")
	CombatVfx.reset(sector)
	await process_frame
	check(not is_instance_valid(effect) and get_nodes_in_group(ShipWreck.GROUP).is_empty(),
		"Reset clears the confirmed blast and its wreck")
	# Reverse the message order for a banked Scout. Only its own death may supply the
	# attitude and the worn finish.
	var scout := Alien.new()
	scout.kind = "Scout"
	sector.add_child(scout)
	scout.position = sector.player.position + Vector3.FORWARD * 116.0
	scout.rotation.y = PI
	scout.engaged = true
	scout.shield = 0.0
	scout._process(0.7)
	var attitude := scout.model.global_basis.orthonormalized()
	DestructionVfx.explosion(sector, scout.position, SectorVisuals.destruction_size(scout))
	effect = get_nodes_in_group("destruction_feedback")[-1] as CombatEffect
	pending = effect.pending_breakup
	pending.set_process(false)
	DestructionVfx.snapshot_death(scout, scout.position, null)
	var whole := pending.sections[0]
	check(not attitude.is_equal_approx(scout.global_basis) and whole.basis.is_equal_approx(attitude),
		"Death just after the cue keeps the Scout's bank")
	var worn := whole.nodes.any(func(node: MeshInstance3D) -> bool:
		for index in node.mesh.get_surface_count():
			var finish := node.get_surface_override_material(index) as ShaderMaterial
			if finish.get_shader_parameter("baked") == true and finish.get_shader_parameter("surface_map") is Texture2D:
				return true
		return false)
	check(worn, "The wreck keeps the hull's baked wear")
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
	var fire_look := SectorVisuals.effect_resource("volume_material") as ShaderMaterial
	check(is_equal_approx(float(shield_look.get_shader_parameter("dome_gain")), CombatVfx.COMPATIBILITY_DOME_GAIN if compatibility else 1.0) and is_equal_approx(float(fire_look.get_shader_parameter("white_spill")), 1.0 if compatibility else 0.0), "Only Compatibility lifts the shield dome and whitens flame highlights, standing in for HDR glow")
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
	check(shards != null and shards.basis.z.normalized().is_equal_approx((shell.basis * hit_direction).normalized()), "The shards tear away around the impact")
	enemy.rotate_y(0.6)
	enemy.lean = Basis(Vector3.BACK, 0.5)
	breaking._process(0.0)
	check(shell.basis.orthonormalized().is_equal_approx((enemy.global_basis * enemy.lean).orthonormalized()), "An alien's shield turns and leans with its hull")
	enemy.rotate_y(-0.6)
	enemy.lean = Basis.IDENTITY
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
	step(latest_wreck(), 0.1)
	var blast_starts := pool.started["embers"].duplicate()
	var blast_smoke := pool.started["smoke"].duplicate()
	for index in range(40):
		enemy.present_impact(false, true)
		SectorVisuals.laser(sector, player.position, enemy.position, false)
	check(pool.started["embers"] == blast_starts and pool.started["smoke"] == blast_smoke, "Hull hits and lasers never restart a kill's embers or smoke")
	SectorVisuals.explosion(sector, enemy.position + Vector3(0, 0, -15), 10.0)
	step(latest_wreck(), 0.1)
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
	for look: String in ["sparks", "embers", "debris", "shards", "smoke", "wake"]:
		check(warmed.has(EffectParticles.draw_mesh(look)), "Warm-up draws the live world-space %s variant" % look)
	check(probe.has_node("EffectLightWarmup") == (not CombatVfx.cinematic()), "Only Compatibility needs a light to warm lit variants")
	var drawn := {}
	for visual: GeometryInstance3D in probe.find_children("*", "GeometryInstance3D", true, false):
		if visual is MeshInstance3D and visual.material_override != null:
			drawn[visual.material_override] = true
		elif visual is GPUParticles3D:
			drawn[visual.draw_pass_1.surface_get_material(0)] = true
	var effect_keys := ["glow_material", "laser_material", "volume_material", "shockwave_material", "scorch_material", "streak_material", "shield_material", "debris_material", "shards_material", "spall_material", "wreck_material", "surge_material", "pilot_crest_material"]
	check(effect_keys.all(func(key: String) -> bool: return drawn.has(SectorVisuals.effect_resource(key))) and drawn.size() >= effect_keys.size() + 3, "The warm-up probe draws every effect material and the particle looks")
	probe.free()
	# Blasts below the heat-ring size skip it; ship kills get one, and charred fragments fly.
	for effect in get_nodes_in_group("transient_feedback"):
		effect.free()
	var effect_meshes := func(surface: String) -> Array:
		var found := []
		for effect: Node in get_nodes_in_group("transient_feedback") + get_nodes_in_group(ShipWreck.GROUP):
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
	clear_kills(sector)
	SectorVisuals.explosion(sector, enemy.position, CombatVfx.SHOCKWAVE_MIN_SIZE - 1.0)
	step(latest_wreck(), 0.2)
	check(effect_meshes.call("shockwave_material").is_empty(), "Small blasts skip the shockwave")
	SectorVisuals.explosion(sector, enemy.position + Vector3(20, 0, 0), 8.0)
	step(latest_wreck(), 0.06)
	var waves: Array = effect_meshes.call("shockwave_material")
	check(waves.size() == 1 and (waves[0] as MeshInstance3D).scale.x > 8.0 * 4.0, "One expanding vapor front clears the fireball at combat distance")
	check(effect_meshes.call("volume_material").size() >= 4, "A High blast is one body of fire with lobes bursting out of it")
	clear_kills(sector)
	# Overlapping kills stay bounded, and a boss keeps its finale while fighters make room.
	var boss := Alien.new()
	boss.kind = "Mothership"
	sector.add_child(boss)
	boss.position = enemy.position + Vector3(0, 0, -200)
	boss.alive = false
	SectorVisuals.explosion(sector, boss.position, SectorVisuals.destruction_size(boss), boss)
	var finale := latest_wreck()
	boss.free()
	for index in 10:
		SectorVisuals.explosion(sector, enemy.position + Vector3(index * 12.0, 0, 0), 8.0)
	check(get_nodes_in_group(ShipWreck.GROUP).size() == ShipWreck.LIMIT and finale.is_in_group(ShipWreck.GROUP) and finale.end_time > 9.0,
		"Simultaneous kills retire the oldest small wrecks first")
	finale.hurry()
	check(finale.broken and finale.sections.size() >= 3 and finale.end_time <= finale.age + 0.5, "A retired wreck breaks before it burns out")
	clear_kills(sector)
	shake.settle()
	# Low keeps the ship's own hull with fewer cuts and no lights, lobes or trails.
	var diameter := SectorVisuals.destruction_size(scout)
	var trails := pool.started["wake"].duplicate()
	sector.settings.effects_quality = 1
	SectorVisuals.explosion(sector, scout.position, diameter, scout)
	var modest := latest_wreck()
	step(modest, 0.12)
	check(modest.sections.size() >= 3 and modest.cells.size() == 4 and modest.gases.size() == 2 and modest.lights.is_empty()
		and pool.started["wake"] == trails and effect_meshes.call("shockwave_material").is_empty(),
		"Low breaks the real hull with two fireballs, no light, trail or distortion")
	sector.settings.effects_quality = 2
	clear_kills(sector)
	shake.settle()
	sector.settings.reduce_motion = true
	SectorVisuals.impact(player, player.position, true, true, true)
	SectorVisuals.explosion(sector, scout.position, diameter, scout)
	var calm := latest_wreck()
	step(calm, 0.12)
	check(effect_meshes.call("pilot_crest_material").is_empty(), "Reduced motion skips the pilot crest")
	SectorVisuals.laser(sector, player.position, scout.position, false, "x3", true)
	SectorVisuals.impact(scout, scout.position, true, true, true)
	check(effect_meshes.call("surge_material").is_empty() and effect_meshes.call("laser_material")[0].get_instance_shader_parameter("fork") != 1.0,
		"High with reduced motion omits the shield sweep and travelling fork")
	check(calm.sections.size() >= 3 and calm.sections.all(func(section: ShipWreck.Section) -> bool: return section.spin.length() < 1.5 and section.wake == null)
		and effect_meshes.call("shockwave_material").is_empty() and shake.trauma == 0.0,
		"Reduce motion retains a slow breakup without distortion, trails or camera shake")
	sector.settings.reduce_motion = false
	clear_kills(sector)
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
	check(player.camera.fov > Pilot.BOOST_FOV, "Gate transit kicks the field of view")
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
	check(shake.trauma == 0.0 and player.camera.h_offset == 0.0 and not transit.visible and player.camera.fov <= Pilot.BOOST_FOV, "Effect-level changes settle shake, transit and the field-of-view kick")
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
