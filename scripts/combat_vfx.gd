class_name CombatVfx
extends RefCounted
## Layered combat presentation: laser bolts, shield and hull hits, rocket
## detonations and boost bursts, plus the shared tuning DestructionVfx uses for
## ship explosions and breakups. Everything here is cosmetic and driven by
## existing combat cues; it never changes damage, timing or network state.
## Per-ship memory between effects lives in each ship's ShipVfxState.
##
## Each effect hangs off one bounded CombatEffect root (see SectorVisuals.feedback_root)
## built from shared meshes and materials. Sparks, embers, debris and smoke come from
## the sector's pooled EffectParticles, so they may outlive the root without holding
## up loot reveal. Dynamic lights share the 12-light effect cap.

const LASER_DURATION: float = 0.18
const SHIELD_DURATION: float = 0.4
const SHATTER_DURATION: float = 0.65
const HIT_MEMORY_MSEC: int = 500
# Public snapshot positions are rounded to 1/256 m per axis.
const SHIELD_CELL_SCALE: float = 7.0 # Hex cells per unit of the shield shader's projected plane.
const SHATTER_CELLS: float = 3.6 # Radius of the shed patch, in cells.
# Breach flare size is a multiple of the shield radius.
const BREACH_SIZE: float = 0.75
const BREACH_ENERGY: float = 2.4
const SCORCH_MARKS: int = 3 # Molten spots kept per ship, reused oldest first.
const SCORCH_COOLING: float = 2.4
const SHIELD_TINT := Color("65dfff")
const HULL_FLASH := Color("ffaf50")
const BOOST_BURST_INTERVAL_MSEC: int = 1500
const SHOCKWAVE_MIN_SIZE: float = 4.5 # Rocket blasts and the smallest hulls skip the heat ring.
# Forward+ blooms the HDR core. Keep the surrounding light narrow and coloured
# so crossing ribbons don't turn the whole aiming area white.
const CINEMATIC_LASER_GAIN: float = 3.5
const CINEMATIC_LASER_HALO: float = 1.45
const CINEMATIC_SPARK_GAIN: float = 1.8
const CINEMATIC_SHARD_GAIN: float = 0.6
const COMPATIBILITY_SHARD_GAIN: float = 1.25
# Compatibility has no HDR glow: the shield's faint shell needs more presence. Smoke is
# lit on both renderers; Compatibility has no bloom or fog to lift it off black space, so it
# gets more scattered light and opacity.
const COMPATIBILITY_SMOKE_OPACITY: float = 1.25
const COMPATIBILITY_SMOKE_ALBEDO: float = 1.0
const COMPATIBILITY_SMOKE_SCATTER: float = 0.9
# Forward+ smoke goes through ACES, which crushes dark grey towards black: lift it so
# Cinematic kill smoke reads as clearly as Compatibility's.
const CINEMATIC_SMOKE_OPACITY: float = 1.3
const CINEMATIC_SMOKE_ALBEDO: float = 1.35
const CINEMATIC_SMOKE_SCATTER: float = 0.85
const COMPATIBILITY_FIRE_GAIN: float = 0.62
const COMPATIBILITY_ASH_GAIN: float = 3.4
const CINEMATIC_ASH_GAIN: float = 1.5
const COMPATIBILITY_DOME_GAIN: float = 3.0
# Compatibility tonemaps each additive material alone: a hot laser core bleaches to white
# and its dim halo sinks into black, so the beam read as a thin pale line. It keeps the
# beam's hue in the core, resaturates the tint and draws a wider, brighter halo.
const COMPATIBILITY_LASER_HALO: float = 1.9
const COMPATIBILITY_LASER_SATURATION: float = 2.4
const COMPATIBILITY_LASER_HALO_GAIN: float = 2.6
const COMPATIBILITY_LASER_CORE: float = 0.55
const COMPATIBILITY_LASER_CORE_WHITE: float = 0.35
# Engine trails: Forward+ blooms the hot core; Compatibility clips it to white, so the
# core runs cooler there and the dim tail gets more body to keep the same length.
const CINEMATIC_TRAIL_ENERGY: float = 1.8
const COMPATIBILITY_TRAIL_ENERGY: float = 2.6
const COMPATIBILITY_TRAIL_TAIL: float = 2.4
const COMPATIBILITY_DEBRIS_GLOW: float = 1.0
# Reach of the warm-up probe's light on Compatibility (see build_warm_probe).
const WARM_LIGHT_RANGE: float = 120.0

## True on Forward+ (the Cinematic renderer) and Mobile, false on Compatibility.
static func cinematic() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"


## Renderer-specific constants on a shared effect material; called once per material.
static func tune_material(key: String, surface: ShaderMaterial) -> void:
	var full := cinematic()
	match key:
		"laser_material":
			surface.set_shader_parameter("hdr_gain", CINEMATIC_LASER_GAIN if full else COMPATIBILITY_LASER_CORE)
			surface.set_shader_parameter("halo_scale", CINEMATIC_LASER_HALO if full else COMPATIBILITY_LASER_HALO)
			surface.set_shader_parameter("tint_saturation", 1.6 if full else COMPATIBILITY_LASER_SATURATION)
			surface.set_shader_parameter("halo_gain", 1.0 if full else COMPATIBILITY_LASER_HALO_GAIN)
			surface.set_shader_parameter("core_white", 0.65 if full else COMPATIBILITY_LASER_CORE_WHITE)
		"spark_look":
			surface.set_shader_parameter("hdr_gain", CINEMATIC_SPARK_GAIN if full else 1.0)
		"smoke_look":
			surface.set_shader_parameter("opacity_gain", CINEMATIC_SMOKE_OPACITY if full else COMPATIBILITY_SMOKE_OPACITY)
			surface.set_shader_parameter("albedo_gain", CINEMATIC_SMOKE_ALBEDO if full else COMPATIBILITY_SMOKE_ALBEDO)
			surface.set_shader_parameter("scatter", CINEMATIC_SMOKE_SCATTER if full else COMPATIBILITY_SMOKE_SCATTER)
		"volume_material":
			# Compatibility clips each channel alone: run the fire cooler and spill the
			# overflow into the other channels, so it burns orange to white there too.
			surface.set_shader_parameter("fire_gain", 1.0 if full else COMPATIBILITY_FIRE_GAIN)
			surface.set_shader_parameter("smoke_gain", CINEMATIC_ASH_GAIN if full else COMPATIBILITY_ASH_GAIN)
			surface.set_shader_parameter("white_spill", 0.0 if full else 1.0)
		"shield_material":
			surface.set_shader_parameter("dome_gain", 1.0 if full else COMPATIBILITY_DOME_GAIN)
		"shockwave_material":
			surface.set_shader_parameter("rim_gain", 1.6 if full else 1.0)
		"shards_material":
			surface.set_shader_parameter("hdr_gain", CINEMATIC_SHARD_GAIN if full else COMPATIBILITY_SHARD_GAIN)
		"trail_material":
			surface.set_shader_parameter("energy", CINEMATIC_TRAIL_ENERGY if full else COMPATIBILITY_TRAIL_ENERGY)
			surface.set_shader_parameter("tail_gain", 1.0 if full else COMPATIBILITY_TRAIL_TAIL)
		"debris_look":
			surface.set_shader_parameter("glow_gain", 1.0 if full else COMPATIBILITY_DEBRIS_GLOW)


static func record_contact(target: SpaceShip, normal: Vector3, rocket: bool) -> void:
	target.vfx.record_contact(normal, rocket)
	if target is Pilot and is_instance_valid(target.model):
		# A health snapshot may arrive after the pilot has turned.
		target.vfx.hull_hit_direction = target.model.global_basis.inverse() * normal
		target.vfx.hull_hit_model = target.model.get_instance_id()


static func recent_contact(ship: Node) -> bool:
	return ship is SpaceShip and Time.get_ticks_msec() - ship.vfx.hit_msec < HIT_MEMORY_MSEC


static func laser(parent: Node3D, start: Vector3, finish: Vector3, hostile: bool, ammo_type: String, local_shot: bool = false) -> void:
	if start.distance_squared_to(finish) < 0.01:
		return
	# Use the existing shot endpoints for presentation; no additional combat RPCs.
	if hostile:
		start = drawn_muzzle(parent, start)
	var target := SectorVisuals.shot_target(parent, finish)
	var pilot := target as Pilot
	SectorVisuals.sound(parent, "laser", start, {
		"hostile": hostile, "ammo": ammo_type, "pilot": local_shot,
		"incoming": hostile and pilot != null and parent is Sector and parent.player == pilot,
	})
	var drawn := pilot != null and is_instance_valid(pilot.model)
	if drawn:
		finish = pilot.model.global_position
	var direction := start.direction_to(finish)
	if direction.is_zero_approx():
		return
	var offset := Vector3.ZERO
	if target != null:
		record_contact(target, -direction, false)
		offset = -direction * SectorVisuals.shield_reach(target, -direction) if target.shield > 0.0 else SectorVisuals.hull_contact(target, -direction)
		if not drawn or offset.length_squared() >= start.distance_squared_to(finish):
			offset = offset.limit_length(start.distance_to(finish) * 0.5)
	var endpoint := finish + offset
	# Keep the server ray and hit normal. Only attach the drawn origin to
	# the banking fuselage, just above the forward deck.
	var source: Node3D
	var socket := Vector3.ZERO
	if local_shot and parent is Sector and is_instance_valid(parent.player) and is_instance_valid(parent.player.model):
		source = parent.player.model
		var bounds := SectorVisuals.hull_bounds(source)
		socket = bounds.get_center() + bounds.size * Vector3(0, 0.21, -0.24)
		start = source.to_global(socket)
	# Steady: the beam is drawn through its whole short life even across a frame hitch.
	var effect := SectorVisuals.feedback_root(parent, start, LASER_DURATION, SectorVisuals.EFFECT_LIMIT, true)
	if effect == null:
		return
	effect.laser = true
	var high := SectorVisuals.effects_quality(parent) > 1
	var color: Color = Color("ff6245") if hostile else Ammunition.TYPES.get(ammo_type, Ammunition.TYPES["x1"])["color"]
	var core := color.lerp(Color.WHITE, 0.35)
	# One ribbon carries the white core, coloured falloff, energy noise and bolt head.
	var width := (1.2 if high else 0.9) * (CINEMATIC_LASER_HALO if cinematic() else COMPATIBILITY_LASER_HALO)
	var beam := SectorVisuals.effect_mesh(effect, "glow", "laser_material", Vector3.ZERO, Vector3(width, 1.0, 1.0))
	effect.beam = beam
	effect.aim_beam(endpoint)
	beam.set_instance_shader_parameter("tint", core)
	if high and parent is Sector and not parent.settings.reduce_motion:
		beam.set_instance_shader_parameter("fork", 0.43 if hostile else 1.0)
		if hostile or local_shot:
			separate_crossfire(effect, hostile)
		beam.set_instance_shader_parameter("plasma", color)
		beam.extra_cull_margin = 2.0
	beam.set_instance_shader_parameter("seed", randf())
	effect.track(beam, "progress", 0.0, 1.0, 0.0, LASER_DURATION)
	# The near hardpoint occupies more screen space than the distant hit.
	var muzzle := steady_glow(effect, Vector3.ZERO, Vector2(1.8, 1.05) if high else Vector2(1.2, 0.85), color, 0.09)
	muzzle.set_instance_shader_parameter("star", true)
	muzzle.set_instance_shader_parameter("energy", 2.0)
	if high:
		steady_glow(effect, Vector3.ZERO, Vector2.ONE * 2.6, color, 0.06).set_instance_shader_parameter("energy", 0.6)
		if source != null and not parent.settings.reduce_motion:
			SectorVisuals.effect_light(effect, Vector3.ZERO, color, 4.0, 1.8, 0.1)
	# Leave room for the shield lattice or hull sparks at the same contact.
	var tip: Node3D = effect
	var point := endpoint - start
	if drawn:
		effect.follow_pilot(pilot, offset, pilot.shield <= 0.0)
	elif source != null or target is Alien:
		effect.contact = Node3D.new()
		effect.add_child(effect.contact)
		effect.contact.global_position = endpoint
		if target != null:
			effect.follow = weakref(target)
			effect.contact_offset = endpoint - target.global_position
	if source != null:
		effect.muzzle_model = weakref(source)
		effect.muzzle_offset = socket
		# A kill freezes the tip even as the pilot flies past.
		effect.contact.top_level = true
	if effect.contact != null:
		tip = effect.contact
		point = Vector3.ZERO
	var splash := steady_glow(effect, point, Vector2.ONE * (1.9 if high else 1.6), color, 0.12, tip)
	splash.set_instance_shader_parameter("star", true)
	splash.set_instance_shader_parameter("energy", 2.7)
	if target != null:
		# A few short flecks at beam contact. The damage cue owns the main spray.
		hit_sparks(parent, endpoint, -direction, 0.38, core, 0.2, drawn)
		# Hits briefly light the target hull in the beam colour.
		if high:
			SectorVisuals.effect_light(tip, point, color, 12.0, 3.0, 0.16)


## Moves an enemy beam from the shared origin near the hull's centre to a modelled gun.
static func drawn_muzzle(parent: Node, start: Vector3) -> Vector3:
	var shooter: Alien
	var distance := 36.0
	for child in parent.get_children():
		if child is Alien and child.alive and Alien.MUZZLES.has(child.kind) and is_instance_valid(child.model):
			var candidate: float = child.global_position.distance_squared_to(start)
			if candidate < distance:
				distance = candidate
				shooter = child
	return start if shooter == null else shooter.model.to_global(Alien.MUZZLES[shooter.kind].pick_random())


## When two shots run between the same ships, leave space between their
## filaments. Compare rendered endpoints so no extra attacker ID is needed.
static func separate_crossfire(shot: CombatEffect, hostile: bool) -> void:
	var incoming := &"incoming_ribbons"
	var outgoing := &"outgoing_ribbons"
	shot.add_to_group(incoming if hostile else outgoing)
	var end := shot.beam.global_position * 2.0 - shot.global_position
	for other: CombatEffect in shot.get_tree().get_nodes_in_group(outgoing if hostile else incoming):
		if other.get_parent() != shot.get_parent() or other.is_queued_for_deletion():
			continue
		var other_end := other.beam.global_position * 2.0 - other.global_position
		# Allow for the dome, muzzle height and a few frames of flight.
		if end.distance_squared_to(other.global_position) < 144.0 and shot.global_position.distance_squared_to(other_end) < 144.0:
			shot.beam.set_instance_shader_parameter("crossfire", true)
			other.beam.set_instance_shader_parameter("crossfire", true)
			var red := shot.beam if hostile else other.beam
			red.sorting_offset = 8.0


## SectorVisuals.glow on a steady effect's clock.
static func steady_glow(effect: CombatEffect, location: Vector3, size: Vector2, color: Color, duration: float, parent: Node3D = null) -> MeshInstance3D:
	var flash := SectorVisuals.effect_mesh(parent if parent != null else effect, "glow", "glow_material", location, Vector3(size.x, size.y, 1.0))
	flash.set_instance_shader_parameter("tint", color)
	effect.track(flash, "opacity", 1.0, 0.0, 0.0, duration, true)
	return flash


static func impact(ship: Node3D, location: Vector3, shield_hit: bool, hull_hit: bool, shield_broke: bool = false) -> void:
	# Parent effects to the sector so a destroyed ship cannot hide its final impact.
	var world := ship.get_parent() as Node3D
	if world == null or not (shield_hit or hull_hit):
		return
	var contact_direction: Vector3 = ship.vfx.hit_direction if recent_contact(ship) else Vector3.ZERO
	var pilot := ship as Pilot
	var drawn := pilot != null and is_instance_valid(pilot.model)
	if drawn:
		location = pilot.model.global_position
	# Direct damage presents synchronously after subtracting hull, before stopping
	# the body. Consume nonlethal contacts even when the effect pool is full.
	if ship is SpaceShip and ship.simulation_authority and ship.hull <= 0.0:
		ship.vfx.capture_drift(ship.velocity)
	elif ship is SpaceShip:
		ship.vfx.forget_contact()
	var shatter := shield_hit and shield_broke
	# Most hits also leak hull damage. Keep the lattice audible until it breaks.
	SectorVisuals.sound(ship, "shield" if shield_hit else "hull", location, {
		"pilot": world is Sector and ship == world.player, "direction": contact_direction,
		"focused": world is Sector and ship == world.target, "broke": shatter,
		"source": ship.get_instance_id(),
		"critical": ship is SpaceShip and ship.hull <= ship.max_hull * 0.2,
	})
	var duration := SHATTER_DURATION if shatter else SHIELD_DURATION
	var effect := SectorVisuals.feedback_root(world, location, duration)
	if effect == null:
		return
	var camera := ship.get_viewport().get_camera_3d()
	var direction := (camera.global_position - location).normalized() if camera != null else Vector3.BACK
	if not contact_direction.is_zero_approx():
		direction = contact_direction
	if direction.is_zero_approx():
		direction = Vector3.BACK
	var radius := SectorVisuals.shield_reach(ship, direction)
	var quality := SectorVisuals.effects_quality(ship)
	var home := SectorVisuals.sector_of(ship)
	var shake_pilot: bool = home != null and home.player == ship and not home.settings.reduce_motion
	if shield_hit:
		var crest := drawn and shake_pilot and quality > 1
		var material := "pilot_crest_material" if crest else "shield_material"
		var pulse := SectorVisuals.effect_mesh(effect, "shell_low" if quality == 1 else "shell_high", material, Vector3.ZERO, Vector3.ONE * radius * (1.04 if shatter else 1.0))
		if crest:
			# Freeze roll at contact. The centre follows the hull while the
			# dimple stays on the incoming ray, even during a banking turn.
			var up := pilot.model.global_basis.y.normalized().slide(direction)
			if up.length_squared() < 0.01:
				up = pilot.model.global_basis.z.slide(direction)
			up = up.normalized()
			pulse.basis = Basis(up.cross(direction), up, direction).scaled(pulse.scale)
			pulse.extra_cull_margin = radius
			if not shatter:
				SectorVisuals.effect_light(effect, direction * radius, Color("409aff"), radius * 2.8, 1.2, 0.17)
		elif ship is Alien:
			# Stretch the shell over the hull and express the contact on the unit sphere.
			effect.shells.append(pulse)
			effect.shell_scale = 1.04 if shatter else 1.0
			pulse.basis = SectorVisuals.shield_basis(ship) * Basis.from_scale(Vector3.ONE * effect.shell_scale)
			pulse.set_instance_shader_parameter("hit_direction", (pulse.basis.inverse() * direction).normalized())
		else:
			pulse.set_instance_shader_parameter("hit_direction", direction)
		if not crest and quality > 1 and home != null and not home.settings.reduce_motion:
			pulse.set_instance_shader_parameter("lift", 0.10 if drawn else 0.35)
			pulse.extra_cull_margin = radius * 0.4
			if ship is Alien:
				var surge := SectorVisuals.effect_mesh(effect, "glow", "surge_material", Vector3.ZERO, Vector3.ONE)
				effect.shells.append(surge)
				surge.basis = pulse.basis
				surge.extra_cull_margin = radius * (6.0 if shatter else 2.5)
				surge.set_instance_shader_parameter("hit_direction", direction)
				surge.set_instance_shader_parameter("shatter", 1.0 if shatter else 0.0)
				surge.create_tween().tween_method(func(t: float): surge.set_instance_shader_parameter("progress", t), 0.0, 1.0, duration)
		pulse.set_instance_shader_parameter("shatter", 1.0 if shatter else 0.0)
		if ship is SpaceShip and ship.max_shield > 0.0:
			pulse.set_instance_shader_parameter("charge", clampf(ship.shield / ship.max_shield, 0.0, 1.0))
		pulse.create_tween().tween_method(func(value: float): pulse.set_instance_shader_parameter("progress", value), 0.0, 1.0, duration)
		if quality > 1 and not shatter:
			var flare := SectorVisuals.glow(effect, direction * radius, Vector2.ONE * 1.8, SHIELD_TINT, 0.14)
			flare.set_instance_shader_parameter("star", true)
			flare.set_instance_shader_parameter("energy", 1.8)
		if shatter:
			shield_break(effect, ship, location, direction, radius, quality, pulse if crest else null)
		elif quality > 1:
			EffectParticles.burst(ship, "shards", location + direction * radius, direction, 0.22, Color.WHITE, 0.2)
		if shake_pilot:
			CameraShake.add(ship, 0.45 if shatter else 0.12, null, 120.0, -direction)
	var normal := direction
	if drawn and not contact_direction.is_zero_approx() and pilot.vfx.hull_hit_model == pilot.model.get_instance_id():
		var local := pilot.vfx.hull_hit_direction
		normal = (pilot.model.global_basis * local).normalized()
	var offset := SectorVisuals.hull_contact(ship, normal) if hull_hit or shatter else Vector3.ZERO
	if drawn:
		effect.follow_pilot(pilot, offset, hull_hit or shatter)
	elif ship is SpaceShip:
		effect.follow = weakref(ship)
	var surface: Node3D = effect.contact if effect.contact != null else effect
	var contact := Vector3.ZERO if drawn else offset
	if shatter:
		# Carry the shot through to the moving hull a beat later.
		var hull := effect.create_tween()
		hull.tween_interval(0.09)
		hull.tween_callback(func():
			var breach := SectorVisuals.glow(surface, contact, Vector2.ONE * 2.6, HULL_FLASH, 0.18)
			breach.set_instance_shader_parameter("star", true)
			breach.set_instance_shader_parameter("energy", 3.0)
			hull_spray(effect, surface.to_global(contact), normal, drawn))
	if hull_hit:
		# Shield leakage still heats the plating, but the cool wave leads.
		var flash := SectorVisuals.glow(surface, contact, Vector2.ONE * (1.65 if shield_hit else 3.4), HULL_FLASH, 0.18)
		flash.set_instance_shader_parameter("energy", 1.4 if shield_hit else 2.6)
		if not shatter: # The breach already sends a delayed spray through to the hull.
			hull_spray(effect, flash.global_position, normal, drawn, shield_hit)
		# Long-lived world-space fragments quickly separate from the chase ship.
		if quality > 1 and not drawn:
			EffectParticles.burst(ship, "hit_debris", location + contact, direction, 0.22, Color.WHITE, 0.3)
			EffectParticles.burst(ship, "hit_embers", location + contact, direction, 0.35, Color.WHITE, 0.25)
		scorch(ship, offset)
		if shake_pilot:
			CameraShake.add(ship, 0.22, null, 120.0, -direction)


## The hit that empties a shield: the hex cells around the impact tear off as shards,
## a white flash and a crackle run across the bubble, then the shot reaches the hull
## in a spray of sparks. Nothing stays on screen afterwards; a 0 shield has no dome.
static func shield_break(effect: CombatEffect, ship: Node3D, location: Vector3, direction: Vector3, radius: float, quality: int, crest: MeshInstance3D = null) -> void:
	var shards := SectorVisuals.effect_mesh(effect, "shield_shards", "shards_material", Vector3.ZERO, Vector3.ONE)
	shards.name = "ShieldShards"
	if ship is Alien:
		# The shards leave the same stretched surface the shell was drawn on.
		var shape := SectorVisuals.shield_basis(ship)
		shards.basis = shape * shield_frame((shape.inverse() * direction).normalized()) * Basis.from_scale(Vector3.ONE * 1.04)
	else:
		shards.basis = shield_frame(direction).scaled(Vector3.ONE * radius * 1.04)
	if crest != null:
		shards.basis = crest.basis
		shards.extra_cull_margin = radius
		shards.set_instance_shader_parameter("splinters", true)
	shards.set_instance_shader_parameter("tint", SHIELD_TINT)
	var home := SectorVisuals.sector_of(ship)
	if quality > 1 and home != null and not home.settings.reduce_motion and ship is Alien:
		shards.set_instance_shader_parameter("peel", 1.0)
	shards.create_tween().tween_method(func(value: float): shards.set_instance_shader_parameter("progress", value), 0.0, 1.0, SHATTER_DURATION)
	# Keep the flash tight to the breach so the gaps between shards stay visible.
	var breach := SectorVisuals.glow(effect, direction * radius, Vector2.ONE * radius * BREACH_SIZE, SHIELD_TINT.lerp(Color.WHITE, 0.45), 0.12)
	breach.set_instance_shader_parameter("star", true)
	breach.set_instance_shader_parameter("energy", BREACH_ENERGY)
	EffectParticles.burst(ship, "shards", location + direction * radius, direction, radius * 0.22, SHIELD_TINT.lerp(Color.WHITE, 0.3), 0.8 if quality > 1 else 0.5)
	if quality > 1:
		SectorVisuals.effect_light(effect, direction * radius, SHIELD_TINT, radius * 5.0, 3.0, 0.3)


## Spall fans obliquely off the contact instead of radiating back along the beam.
static func hull_spray(context: CombatEffect, contact: Vector3, normal: Vector3, pilot_hit: bool, leak: bool = false) -> void:
	var tangent := shield_frame(normal).x.rotated(normal, randf() * TAU)
	var jet := normal * randf_range(0.35, 0.85) + tangent
	var size := randf_range(0.58, 0.84)
	var density := randf_range(0.48, 0.78)
	hit_sparks(context, contact, jet, size, HULL_FLASH, density * (0.35 if leak else 1.0), pilot_hit)
	var home := SectorVisuals.sector_of(context)
	if not pilot_hit and not leak and home != null and home.settings.effects_quality > 1 and not home.settings.reduce_motion:
		hot_chips(context, contact, jet.normalized(), 1.25)


static func hit_sparks(context: Node, point: Vector3, jet: Vector3, size: float, tint: Color, ratio: float, pilot_hit: bool) -> void:
	var sparks := EffectParticles.burst(context, "sparks", point, jet, size, tint, ratio)
	if sparks != null:
		# Halve the trail of world-space sparks behind a moving pilot.
		# Always reset the pooled emitter when an alien hit reuses it.
		sparks.speed_scale = 2.0 if pilot_hit else 1.0


## A few long, tapering slivers lead the fine particle spray at combat range.
static func hot_chips(effect: CombatEffect, contact: Vector3, jet: Vector3, strength: float) -> void:
	var camera := effect.get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(contact) if camera != null else 0.0
	var reach := lerpf(3.2, 14.5, smoothstep(15.0, 175.0, distance)) * strength
	var fan := SectorVisuals.effect_mesh(effect, "spall", "spall_material", effect.to_local(contact), Vector3.ONE)
	fan.basis = shield_frame(jet).scaled(Vector3.ONE * reach)
	fan.create_tween().tween_method(func(t: float): fan.set_instance_shader_parameter("progress", t), 0.0, 1.0, 0.32)


## One surface for the whole fan. Each quad stores its direction in NORMAL,
## travel in UV2.x and the corner across/along the sliver in UV.
static func spall_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 289
	for index in 12:
		var ray := Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.37, 0.37), 1.0)
		tool.set_normal(ray.normalized())
		tool.set_uv2(Vector2(rng.randf_range(0.45, 1.0), 0.0))
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
			tool.set_uv(corner)
			tool.add_vertex(Vector3(corner.x - 0.5, corner.y, 0.0))
	var mesh := tool.commit()
	mesh.custom_aabb = AABB(-Vector3.ONE * 1.6, Vector3.ONE * 3.2)
	return mesh


## A molten spot that sticks to the hull and cools. Each ship keeps a few marks and
## recycles the oldest, so sustained fire allocates nothing.
static func scorch(ship: Node3D, contact: Vector3) -> void:
	if not ship is SpaceShip or not ship.is_inside_tree():
		return
	var state: ShipVfxState = ship.vfx
	var center := Vector3.ZERO
	var surface := ship
	if ship is Pilot and is_instance_valid(ship.model):
		center = SectorVisuals.pilot_hit_center(ship)
		surface = ship.model
	var marks := state.marks_on(surface)
	var mark: MeshInstance3D
	var slot := marks.size()
	if marks.size() < SCORCH_MARKS:
		mark = SectorVisuals.effect_mesh(surface, "glow", "scorch_material", Vector3.ZERO, Vector3.ONE)
		mark.name = "Scorch%d" % marks.size()
		marks.append(mark)
		state.scorch_cooling.append(null)
	else:
		slot = state.scorch_next % marks.size()
		state.scorch_next = slot + 1
		mark = marks[slot]
		if not is_instance_valid(mark):
			return
	var previous := state.scorch_cooling[slot]
	if previous != null and previous.is_valid():
		previous.kill()
	# Undo the flash clearance in metres, independent of hull length.
	mark.position = surface.global_basis.inverse() * contact.move_toward(center, SectorVisuals.HULL_FLASH_OFFSET)
	mark.scale = Vector3.ONE * randf_range(0.48, 0.68)
	mark.set_instance_shader_parameter("seed", randf())
	mark.show()
	var cooling := mark.create_tween()
	cooling.tween_method(func(value: float): mark.set_instance_shader_parameter("heat", value), 1.0, 0.0, SCORCH_COOLING).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	cooling.tween_callback(mark.hide)
	state.scorch_cooling[slot] = cooling


## Detonation for a rocket. It never joins destruction_feedback, so loot timing is unaffected.
static func rocket_blast(parent: Node3D, location: Vector3, hit: bool, rocket: RocketEffect = null) -> void:
	var effect := SectorVisuals.feedback_root(parent, location, 0.9)
	if effect == null:
		return
	if hit:
		var normal := Vector3.ZERO
		var target: Alien = rocket.target.get_ref() as Alien if rocket != null else null
		if target != null and target.life == rocket.encounter:
			normal = rocket.global_basis.z.normalized()
			record_contact(target, normal, true)
		DestructionVfx.blast(effect, parent, location, 3.2, normal)
		var sector := SectorVisuals.sector_of(parent)
		if sector != null and not sector.settings.reduce_motion:
			CameraShake.add(parent, 0.3, location, 70.0)
	else:
		var flash := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * 3.5, Color("ffc27a"), 0.25)
		flash.set_instance_shader_parameter("energy", 2.0)
		EffectParticles.burst(parent, "smoke", location, Vector3.ZERO, 0.6, Color.WHITE, 0.35)
		EffectParticles.burst(parent, "blast_sparks", location, Vector3.ZERO, 0.5, Color.WHITE, 0.4)


## Clears every piece of combat presentation under `context`'s sector: effect roots,
## pooled and detached particles, molten hull marks and the local camera's shake,
## transit tunnel and field-of-view kick. Used on effect-level changes, jumps,
## disconnects and session resets; nothing here affects simulation.
static func reset(context: Node) -> void:
	var sector := SectorVisuals.sector_of(context)
	var scope: Node = sector if sector != null else context
	var tree := scope.get_tree()
	for group in ["transient_feedback", "rocket_trails", ShipWreck.GROUP]:
		for node in tree.get_nodes_in_group(group):
			if scope.is_ancestor_of(node):
				node.queue_free()
	if sector == null:
		return
	var pool := sector.get_node_or_null(EffectParticles.POOL_NAME)
	if pool != null:
		# Freeing the pool drops every live particle; it is rebuilt on the next burst.
		# Renamed so a burst later this frame builds a fresh pool instead of using this one.
		pool.name = "RetiredEffectParticles"
		pool.queue_free()
	for ship in sector.find_children("*", "SpaceShip", true, false):
		clear_ship(ship)


## Hides a ship's molten marks and, for the local pilot, settles the camera.
static func clear_ship(ship: SpaceShip) -> void:
	var state := ship.vfx
	state.clear()
	var surface: Node3D = ship.model if ship is Pilot and is_instance_valid(ship.model) else ship
	if surface.get_instance_id() == state.scorch_surface:
		for slot in state.scorch_marks.size():
			if is_instance_valid(state.scorch_marks[slot]):
				var cooling := state.scorch_cooling[slot]
				if cooling != null and cooling.is_valid():
					cooling.kill()
				state.scorch_marks[slot].hide()
	var sector := SectorVisuals.sector_of(ship)
	if sector != null and sector.player == ship and is_instance_valid(sector.player.camera):
		var camera := sector.player.camera
		var shake := camera.get_node_or_null(CameraShake.NODE_NAME) as CameraShake
		if shake != null:
			shake.settle()
		var transit := camera.get_node_or_null(WarpTransit.NODE_NAME) as WarpTransit
		if transit != null:
			transit.stop()


## A short ion flash at each nozzle when boost engages, in the engine's own blue.
## Rate-limited per ship, since remote boost state flickers with snapshot energy.
static func boost_burst(exhaust: ShipExhaust) -> void:
	var ship := exhaust.ship
	if not is_instance_valid(ship) or SectorVisuals.sector_of(ship) == null:
		return
	var now := Time.get_ticks_msec()
	if now - exhaust.boost_burst_msec < BOOST_BURST_INTERVAL_MSEC:
		return
	exhaust.boost_burst_msec = now
	var world := ship.get_parent() as Node3D
	var effect := SectorVisuals.feedback_root(world, ship.global_position, 0.3)
	if effect == null:
		return
	effect.follow = weakref(ship)
	for nozzle in exhaust.nozzles:
		var offset := exhaust.to_global(Vector3(nozzle.x, nozzle.y, nozzle.z + nozzle.w)) - ship.global_position
		var flare := SectorVisuals.glow(effect, offset, Vector2.ONE * nozzle.w * 6.0, ShipExhaust.BOOST_GLOW_TINT, 0.2)
		flare.set_instance_shader_parameter("energy", 2.2)
	if SectorVisuals.sector_of(ship).player == ship:
		CameraShake.add(ship, 0.16)


## The local pilot's evasive burst: thruster flares on the side it pushes from.
static func evade(ship: Pilot) -> void:
	var sector := SectorVisuals.sector_of(ship)
	if sector == null:
		return
	SectorVisuals.sound(sector, "evade", ship.global_position, {"pilot": true})
	CameraShake.add(ship, 0.12)
	var effect := SectorVisuals.feedback_root(sector, ship.global_position, 0.35)
	if effect == null:
		return
	effect.follow = weakref(ship)
	var side := ship.velocity.slide(ship.global_basis.z).normalized()
	for along: float in [-1.6, 1.6]:
		var flare := SectorVisuals.glow(effect, ship.global_basis.z * along - side * 2.4, Vector2.ONE * 5.0, ShipExhaust.BOOST_GLOW_TINT, 0.3)
		flare.set_instance_shader_parameter("star", true)
		flare.set_instance_shader_parameter("energy", 2.2)


## Collected or expired loot vanishes in a short sparkle of its own colour.
static func pickup_sparkle(parent: Node3D, location: Vector3, color: Color) -> void:
	var effect := SectorVisuals.feedback_root(parent, location, 0.45)
	if effect == null:
		return
	var flare := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * 5.0, color, 0.4)
	flare.set_instance_shader_parameter("star", true)
	flare.set_instance_shader_parameter("energy", 2.5)
	effect.create_tween().tween_property(flare, "scale", Vector3(10.0, 10.0, 1.0), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	EffectParticles.burst(parent, "shards", location, Vector3.ZERO, 0.45, color.lerp(Color.WHITE, 0.4), 0.4)


## An invisible probe that draws every combat-effect material and particle shader once,
## so the renderer compiles them while loading instead of stalling on the first hit or
## kill. Each part renders black, transparent or sub-millimetre. The caller adds it to
## the scene in the camera's view and frees it after it has been drawn.
static func build_warm_probe() -> Node3D:
	var probe := Node3D.new()
	probe.name = "CombatEffectsWarmup"
	var parts := {
		"surge_material": "progress", "volume_material": "progress",
		"glow_material": "opacity", "laser_material": "progress",
		"shockwave_material": "progress", "scorch_material": "heat", "streak_material": "tint",
	}
	for surface: String in parts:
		var part := SectorVisuals.effect_mesh(probe, "glow", surface, Vector3.ZERO, Vector3.ONE)
		part.set_instance_shader_parameter(parts[surface], Color.TRANSPARENT if parts[surface] == "tint" else (0.0 if parts[surface] != "progress" else 1.0))
	SectorVisuals.effect_mesh(probe, "shell_high", "pilot_crest_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	for shell in ["shell_low", "shell_high"]:
		SectorVisuals.effect_mesh(probe, shell, "shield_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	# Every wreck material shares this shader. The loading pass draws it on the map's
	# hulls (HullFracture.rehearsal).
	SectorVisuals.effect_mesh(probe, "fragment_fin", "wreck_material", Vector3.ZERO, Vector3.ONE * 0.02)
	# Spent shards draw black. Debris stays small but not degenerate (see the particles).
	SectorVisuals.effect_mesh(probe, "spall", "spall_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	SectorVisuals.effect_mesh(probe, "shield_shards", "shards_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	# All fragments share one vertex format and material. Cache every shape,
	# but only one has to draw to warm the shader.
	for shape: String in DestructionVfx.FRAGMENTS:
		SectorVisuals.effect_resource("fragment_" + shape)
	SectorVisuals.effect_mesh(probe, "fragment_fin", "debris_material", Vector3.ZERO, Vector3.ONE * 0.02).set_instance_shader_parameter("heat", 0.0)
	# Set up like the pool's emitters, which draw the real bursts, at full node scale:
	# Compatibility did not reliably pair a shrunken emitter with the probe's light.
	# Their particles are kept tiny and black instead, and always alive, so every
	# drawn frame includes them.
	for kind in ["sparks", "hit_embers", "hit_debris", "shards", "smoke", "wake"]:
		var particles := EffectParticles.configured(kind)
		var process := (particles.process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
		process.scale_min = 0.001
		process.scale_max = 0.001
		particles.process_material = process
		particles.amount = 4
		particles.explosiveness = 0.0
		particles.one_shot = false
		particles.emitting = true
		probe.add_child(particles)
		particles.set_instance_shader_parameter("tint", Color.BLACK)
		particles.set_instance_shader_parameter("size_scale", 0.001)
	var trail := RocketEffect.smoke_trail()
	trail.amount = 1
	trail.scale = Vector3.ONE * 0.001
	trail.local_coords = true
	probe.add_child(trail)
	if not cinematic():
		# Compatibility picks a shader variant per object by whether an omni light
		# reaches it, so the first hit that lit a hull or smoke with an effect light
		# compiled them mid-fight. This dim light covers the probe, the alien probes
		# beside it and the pilot's ship near the camera about 90 m behind. Forward+
		# clusters its lights and needs no variant for them.
		var light := OmniLight3D.new()
		light.name = "EffectLightWarmup"
		light.omni_range = WARM_LIGHT_RANGE
		light.light_energy = 0.001
		light.shadow_enabled = false
		probe.add_child(light)
	var tunnel := WarpTransit.new()
	probe.add_child(tunnel)
	tunnel.ready.connect(func():
		tunnel.set_progress(1.0)
		tunnel.show())
	return probe


## Forward+ builds new pipeline variants for every effect material when the graphics
## settings change (anti-aliasing, fog, shadows), and Compatibility new shader variants
## (bloom moves tonemapping out of each material, shadow splits change). Draw the
## warm-up probe for a few frames in front of the camera so that cost lands on the
## settings change, not the next kill.
static func rewarm(parent: Node3D) -> void:
	if not parent is Sector or not parent.is_inside_tree() or SectorVisuals.effects_quality(parent) == 0:
		return
	var camera := parent.get_viewport().get_camera_3d()
	if camera == null:
		return
	var probe := build_warm_probe()
	parent.add_child(probe)
	probe.global_position = camera.global_transform * Vector3(0.0, -4.0, -90.0)
	# It draws for a few frames, then goes. A loading pass tracks every instance it
	# hid, so the probe waits until no pass is running before it is freed.
	var warmup := (parent as Sector).browser_warmup
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.autostart = true
	timer.timeout.connect(func():
		if is_instance_valid(warmup) and warmup.busy():
			probe.hide()
		else:
			# Leave the tree now, so a pass starting later this frame cannot collect it.
			probe.get_parent().remove_child(probe)
			probe.queue_free())
	probe.add_child(timer)


## The plates a breaking shield sheds: hex cells on a unit-sphere cap around +Z, laid
## on the same stereographic lattice the shield shader draws, so the cells that burn
## out on the dome are the ones that fly. NORMAL is each plate's centre direction, UV
## its position inside the hexagon and UV2 (random, distance from the hit). Built once.
static func shield_shards() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 40961
	var hex := Vector2(1.0, sqrt(3.0))
	var corners: Array[Vector2] = []
	for index in 6:
		var angle := PI / 6.0 + TAU * index / 6.0
		corners.append(Vector2(cos(angle), sin(angle)) / sqrt(3.0))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var reach := SHATTER_CELLS
	for row in range(-4, 5):
		for column in range(-5, 6):
			for lattice in 2:
				var center := Vector2(column + 0.5 * lattice, (row + 0.5 * lattice) * hex.y)
				if center.length() > reach:
					continue
				var ring := center.length() / reach
				var direction := stereographic(center / SHIELD_CELL_SCALE)
				tool.set_uv2(Vector2(rng.randf(), ring))
				tool.set_normal(direction)
				# Slightly smaller than the cell, so each plate reads as a separate shard.
				for index in 6:
					for point: Vector2 in [Vector2.ZERO, corners[index], corners[(index + 1) % 6]]:
						tool.set_uv(point)
						tool.add_vertex(stereographic((center + point * 0.9) / SHIELD_CELL_SCALE))
	var built := tool.commit()
	built.custom_aabb = AABB(-Vector3.ONE * 3.0, Vector3.ONE * 6.0)
	return built


## Inverse of the shield shader's projection: a point on the plane tangent at +Z back
## onto the unit sphere.
static func stereographic(plane: Vector2) -> Vector3:
	var squared := plane.length_squared()
	return Vector3(plane.x * 2.0, plane.y * 2.0, 1.0 - squared) / (1.0 + squared)


## Orients a node so its +Z faces `hit` with the same tangent frame as the shield shader.
static func shield_frame(hit: Vector3) -> Basis:
	var forward := hit.normalized()
	var tangent := forward.cross(Vector3.UP if absf(forward.y) < 0.95 else Vector3.RIGHT).normalized()
	return Basis(tangent, forward.cross(tangent), forward)


static func random_direction() -> Vector3:
	return Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).limit_length(1.0)
