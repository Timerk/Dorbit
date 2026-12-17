class_name CombatVfx
extends RefCounted
## Layered combat presentation: laser bolts, shield and hull hits, multi-stage
## explosions, rocket detonations and boost bursts. Everything here is cosmetic and
## driven by existing combat cues; it never changes damage, timing or network state.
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
const WRECK_TOLERANCE: float = 0.01
const SHIELD_CELL_SCALE: float = 7.0 # Hex cells per unit of the shield shader's projected plane.
const SHATTER_CELLS: float = 3.6 # Radius of the shed patch, in cells.
# Breach flare size is a multiple of the shield radius.
const BREACH_SIZE: float = 0.75
const BREACH_ENERGY: float = 2.4
const SCORCH_MARKS: int = 3 # Molten spots kept per ship, reused oldest first.
const SCORCH_COOLING: float = 2.4
const SHIELD_TINT := Color("65dfff")
const HULL_FLASH := Color("ffaf50")
const FLASH_TINTS: Array[Color] = [Color("ffc46e"), Color("ffd59a"), Color("ffb35a")]
const SHOCKWAVE_DURATION: float = 0.58
const COASTING_LIMIT: int = 12 # Two surviving plates each for up to six concurrent kills.
const COASTING_LIFE: float = 2.65
const JOINT_RELEASE: float = 1.04
const BOOST_BURST_INTERVAL_MSEC: int = 1500
const SHOCKWAVE_MIN_SIZE: float = 4.5 # Rocket blasts and the smallest hulls skip the heat ring.
# Forward+ blooms the HDR core. Keep the surrounding light narrow and coloured
# so crossing ribbons don't turn the whole aiming area white.
const CINEMATIC_LASER_GAIN: float = 3.5
const CINEMATIC_LASER_HALO: float = 1.45
const CINEMATIC_SPARK_GAIN: float = 1.8
const CINEMATIC_FLASH_SCALE: float = 2.3
const CINEMATIC_FLASH_ENERGY: float = 1.6
const CINEMATIC_SHARD_GAIN: float = 0.6
const COMPATIBILITY_SHARD_GAIN: float = 1.25
# Compatibility has no HDR glow: the shield's faint shell needs more presence. Smoke is
# lit on both renderers; Compatibility has no bloom or fog to lift it off black space, so it
# gets more scattered light and opacity.
const COMPATIBILITY_SMOKE_OPACITY: float = 1.25
const COMPATIBILITY_SMOKE_ALBEDO: float = 1.0
const COMPATIBILITY_SMOKE_SCATTER: float = 0.9
const COMPATIBILITY_SOOT_GAIN: float = 2.8
# Forward+ smoke goes through ACES, which crushes dark grey towards black: lift it so
# Cinematic kill smoke reads as clearly as Compatibility's.
const CINEMATIC_SOOT_GAIN: float = 2.4
const CINEMATIC_SMOKE_OPACITY: float = 1.3
const CINEMATIC_SMOKE_ALBEDO: float = 1.35
const CINEMATIC_SMOKE_SCATTER: float = 0.85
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

# Width / diagonal from the GLBs' bounds_godot in assets/aliens/export-stats.json.
# The first pair separates along the breach. Additional sections leave across it.
enum Split { NONE, SCOUT, SENTINEL, HEAVY }

const WRECK_PROFILES := {
	"Scout": {"width": 0.645, "parts": ["sweep", "arch"], "split": Split.SCOUT, "tip": "hook", "extent": 0.33,
		"spar": "bridge", "blade": "sickle", "open_extent": 0.92, "jet": Vector3(-0.74, -1.0, 0.0)},
	"Sentinel": {"width": 0.657, "parts": ["tower", "stabilizer", "wedge"], "split": Split.SENTINEL, "tip": "claw", "extent": 0.34,
		"spar": "fork", "second_spar": "intake", "blade": "greave", "open_extent": 0.64, "jet": Vector3(0.18, 1.0, 0.0)},
	"Heavy": {"width": 0.688, "parts": ["mantle", "mantle", "reactor", "cradle"], "split": Split.HEAVY, "tip": "spur", "extent": 0.35,
		"open_extent": 0.57, "jet": Vector3(1.0, -0.52, 0.0)},
	"Skirmisher": {"width": 0.542, "parts": ["fin", "talon"]},
	"Raider": {"width": 0.616, "parts": ["talon", "crescent", "fin"]},
	"Marauder": {"width": 0.539, "parts": ["cowl", "fin", "keel"]},
	"Warden": {"width": 0.630, "parts": ["shoulder", "crescent", "keel", "cowl"]},
	"Ravager": {"width": 0.532, "parts": ["fin", "talon", "wedge"]},
	"Overlord": {"width": 0.577, "parts": ["keel", "shoulder", "talon", "cowl"]},
	"Shardling": {"width": 0.575, "parts": ["crystal", "fin"]},
	"Spireguard": {"width": 0.548, "parts": ["crystal", "wedge", "fin"]},
	"Mothership": {"width": 0.685, "parts": ["wedge", "crystal", "crescent", "fin"]},
	"Husk": {"width": 0.577, "parts": ["track", "fin"]},
	"Bulwark": {"width": 0.590, "parts": ["track", "cowl", "shoulder"]},
	"Siegebreaker": {"width": 0.605, "parts": ["shoulder", "track", "keel", "wedge"]},
}
const CHIP_SHAPES := ["fin", "wedge", "keel"]
const GENERIC_WRECK := {"width": 0.62, "parts": CHIP_SHAPES}


## The root stays at the loot position while
## the two sides of the hull and the burning gas carry on moving.
class Breakup:
	var split := Split.NONE
	var profile: Dictionary
	var paired_wings := false
	var patrol_range := 0.0
	var rng := RandomNumberGenerator.new()
	var frame := Basis.IDENTITY
	var drift := Vector3.ZERO
	var hook_pose := Transform3D.IDENTITY
	var torn_drive: MeshInstance3D
	var age := 0.0
	var rocket := false
	var exit_side := 1.0
	var reduced := false
	# At most eight pieces. Offcuts can expire and plates can reparent before confirmation.
	var panels: Array[WeakRef] = []

	func paint_plating(ship: SpaceShip) -> void:
		var alien := ship as Alien
		if alien == null or panels.is_empty():
			return
		var tint: Color = alien.tuning()["color"]
		for panel in panels:
			var chunk := panel.get_ref() as MeshInstance3D
			if chunk != null and not chunk.is_queued_for_deletion():
				chunk.set_instance_shader_parameter("plating", tint)
				if paired_wings:
					chunk.set_instance_shader_parameter("rim_paint", Alien.FLIGHT_RIMS[alien.kind])
					chunk.set_instance_shader_parameter("engine_bank", profile.has("second_spar"))
		panels.clear()

	func inherit_motion(speed: Vector3, size: float, hit: Vector3 = Vector3.ZERO) -> void:
		drift = (speed * 0.55).limit_length(size * 1.1) - hit * size * 0.38
		if reduced:
			drift *= 0.35


## The loft's +Y is the painted face and +Z points down the blade.
## Mount on the port side, facing out of the Scout's -Z nose.
static func scout_mount(reach: float) -> Transform3D:
	var width := float(Alien.VISUAL_DIAMETERS["Scout"]) * float(WRECK_PROFILES["Scout"]["width"])
	var face := Basis(Vector3.LEFT, Vector3.FORWARD, Vector3.DOWN)
	return Transform3D(face.scaled(Vector3.ONE * width * lerpf(0.33, 0.46, reach)), Vector3(-0.32, 0.09, -0.23) * width)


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
		"fireball_material":
			surface.set_shader_parameter("soot_gain", CINEMATIC_SOOT_GAIN if full else COMPATIBILITY_SOOT_GAIN)
			surface.set_shader_parameter("highlight_rolloff", 0.0 if full else 1.0)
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
	target.set_meta("visual_hit_direction", null if normal.is_zero_approx() else normal)
	target.set_meta("visual_hit_time", Time.get_ticks_msec())
	target.set_meta("visual_rocket_hit", rocket)
	if target is Pilot and is_instance_valid(target.model):
		# A health snapshot may arrive after the pilot has turned.
		target.model.set_meta("hull_hit_direction", target.model.global_basis.inverse() * normal)


static func recent_contact(ship: Node) -> bool:
	return Time.get_ticks_msec() - int(ship.get_meta("visual_hit_time", -1000)) < HIT_MEMORY_MSEC


static func laser(parent: Node3D, start: Vector3, finish: Vector3, hostile: bool, ammo_type: String, local_shot: bool = false) -> void:
	if start.distance_squared_to(finish) < 0.01:
		return
	# Use the existing shot endpoints for presentation; no additional combat RPCs.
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
		offset = -direction * SectorVisuals.shield_radius(target) if target.shield > 0.0 else SectorVisuals.hull_contact(target, -direction)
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
	effect.set_meta("laser", true)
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
	var contact_direction: Vector3 = ship.get_meta("visual_hit_direction", Vector3.ZERO) if recent_contact(ship) else Vector3.ZERO
	var pilot := ship as Pilot
	var drawn := pilot != null and is_instance_valid(pilot.model)
	if drawn:
		location = pilot.model.global_position
	# Direct damage presents synchronously after subtracting hull, before stopping
	# the body. Consume nonlethal contacts even when the effect pool is full.
	if ship is SpaceShip and ship.simulation_authority and ship.hull <= 0.0:
		ship.set_meta("visual_drift", ship.velocity)
	elif ship.has_meta("visual_hit_time"):
		ship.remove_meta("visual_hit_time")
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
	var radius := SectorVisuals.shield_radius(ship)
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
		else:
			pulse.set_instance_shader_parameter("hit_direction", direction)
		if not crest and quality > 1 and home != null and not home.settings.reduce_motion:
			pulse.set_instance_shader_parameter("lift", 0.10 if drawn else 0.35)
			pulse.extra_cull_margin = radius * 0.4
			if ship is Alien:
				var surge := SectorVisuals.effect_mesh(effect, "glow", "surge_material", Vector3.ZERO, Vector3.ONE * radius)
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
	if drawn and not contact_direction.is_zero_approx() and pilot.model.has_meta("hull_hit_direction"):
		var local: Vector3 = pilot.model.get_meta("hull_hit_direction")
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
	var center := Vector3.ZERO
	if ship is Pilot and is_instance_valid(ship.model):
		center = SectorVisuals.pilot_hit_center(ship)
		ship = ship.model
	var marks: Array = ship.get_meta("scorch_marks", [])
	var mark: MeshInstance3D
	if marks.size() < SCORCH_MARKS:
		mark = SectorVisuals.effect_mesh(ship, "glow", "scorch_material", Vector3.ZERO, Vector3.ONE)
		mark.name = "Scorch%d" % marks.size()
		marks.append(mark)
		ship.set_meta("scorch_marks", marks)
	else:
		var next := int(ship.get_meta("scorch_next", 0)) % marks.size()
		ship.set_meta("scorch_next", next + 1)
		mark = marks[next]
		if not is_instance_valid(mark):
			return
	if mark.has_meta("cooling"):
		var previous := mark.get_meta("cooling") as Tween
		if previous != null and previous.is_valid():
			previous.kill()
	# Undo the flash clearance in metres, independent of hull length.
	mark.position = ship.global_basis.inverse() * contact.move_toward(center, SectorVisuals.HULL_FLASH_OFFSET)
	mark.scale = Vector3.ONE * randf_range(0.48, 0.68)
	mark.set_instance_shader_parameter("seed", randf())
	mark.show()
	var cooling := mark.create_tween()
	cooling.tween_method(func(value: float): mark.set_instance_shader_parameter("heat", value), 1.0, 0.0, SCORCH_COOLING).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	cooling.tween_callback(mark.hide)
	mark.set_meta("cooling", cooling)


static func explosion(parent: Node3D, location: Vector3, diameter: float, victim: SpaceShip = null) -> void:
	SectorVisuals.sound(parent, "destruction", location, {
		"diameter": diameter, "kind": victim.kind if victim is Alien else "",
		"pilot": victim != null and parent is Sector and victim == parent.player,
	})
	var effect := SectorVisuals.feedback_root(parent, location, SectorVisuals.EXPLOSION_DURATION, SectorVisuals.DESTRUCTION_LIMIT)
	if effect == null:
		return
	effect.add_to_group("destruction_feedback")
	var size := maxf(diameter, 1.0)
	effect.set_meta("diameter", size)
	var wreck := breakup_at(parent, location, size, victim)
	if victim == null:
		effect.set_meta("pending_breakup", wreck)
	if victim is Alien and victim.kind == "Scout" and not wreck.rocket and not wreck.reduced and SectorVisuals.effects_quality(parent) > 1:
		split_scout(effect, victim, wreck, size)
	blast(effect, parent, location, size, wreck)
	wreck.paint_plating(victim)
	if not wreck.reduced:
		CameraShake.add(parent, clampf(size / 14.0, 0.25, 0.85), location, 90.0 + size * 10.0)


## The Scout uses one shared paint atlas. Borrow only its mesh and transform,
## so a respawn can reuse the original ship while the wreck is still moving.
static func split_scout(effect: CombatEffect, scout: Alien, wreck: Breakup, size: float) -> void:
	if not is_instance_valid(scout.model):
		return
	var parts := scout.model.find_children("*", "MeshInstance3D", true, false)
	if parts.is_empty():
		return
	var source := parts[0] as MeshInstance3D
	var surface := source.mesh.surface_get_material(0) as BaseMaterial3D
	if surface == null or surface.albedo_texture == null:
		return
	var shader := SectorVisuals.effect_resource("fracture_material") as ShaderMaterial
	shader.set_shader_parameter("armor", surface.albedo_texture)
	var pose := source.global_transform
	var axis := wreck.frame.x
	var camera := effect.get_viewport().get_camera_3d()
	for side: float in [-1.0, 1.0]:
		var half := MeshInstance3D.new()
		half.mesh = source.mesh
		half.material_override = shader
		half.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		effect.add_child(half)
		half.global_transform = pose
		half.set_instance_shader_parameter("side", side)
		half.set_instance_shader_parameter("cut_axis", (pose.basis.transposed() * axis).normalized())
		var roll := (wreck.frame.z + wreck.frame.y * side * 0.74).normalized()
		var flight := axis * (5.65 if side > 0 else -4.9) - wreck.frame.y * (2.65 if side > 0 else 1.36)
		var trajectory := func(t: float) -> Vector3:
			var impulse := maxf(0.0, t - (0.055 if side > 0 else 0.13))
			var travel := impulse / (1.0 + 0.36 * impulse)
			return pose.origin + flight * size * travel + wreck.drift * t
		var tumble := func(t: float):
			var turn := Basis(roll, t * side * 2.45) * pose.basis
			var shrink := 1.0 - smoothstep(0.74, 1.0, t)
			half.global_transform = Transform3D(turn.scaled(Vector3.ONE * maxf(0.001, shrink)), trajectory.call(t))
			half.set_instance_shader_parameter("progress", t)
		var motion := half.create_tween()
		motion.tween_method(tumble, 0.0, 1.0, 1.0)
		motion.tween_callback(half.queue_free)
		burning_wake(effect, wreck, half, size * 1.55, 0 if side > 0 else 1)
		# Prefer the faster half. If it will already be off screen during
		# the second burn, ignite the other half without steering either.
		if side < 0 or camera == null or camera.is_position_in_frustum(trajectory.call(0.46)):
			wreck.torn_drive = half


## Follow the actual moving metal, including bank, lift and snapshot drift.
## The plume stays with the blast even when the hook coasts beyond loot reveal.
static func burning_wake(effect: CombatEffect, wreck: Breakup, piece: MeshInstance3D, width: float, index: int) -> void:
	var wake := SectorVisuals.effect_mesh(effect, "glow", "wake_material", Vector3.ZERO, Vector3.ONE)
	wake.set_instance_shader_parameter("seed", index * 6.3)
	var lifetime := 0.98 - index * 0.07
	var trail := func(age: float):
		if not is_instance_valid(piece):
			wake.queue_free()
			return
		var head := piece.global_position - effect.global_position
		var path := (head - wreck.drift * age) * minf(1.0, 0.52 / maxf(age, 0.001))
		var up := wreck.frame.z.cross(path)
		wake.visible = up.length_squared() > 0.01
		if not wake.visible:
			return
		up = up.normalized()
		wake.transform = Transform3D(Basis(path, up * width, path.normalized().cross(up)), head - path * 0.5)
		wake.set_instance_shader_parameter("progress", age / lifetime)
	var burn := wake.create_tween()
	burn.tween_method(trail, 0.0, lifetime, lifetime)
	burn.tween_callback(wake.queue_free)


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
		blast(effect, parent, location, 3.2, null, normal)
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
	for group in ["transient_feedback", "rocket_trails", "coasting_plates"]:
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
static func clear_ship(ship: Node) -> void:
	for key in ["visual_hit_direction", "visual_hit_time", "visual_rocket_hit", "visual_drift", "visual_hook_pose"]:
		if ship.has_meta(key):
			ship.remove_meta(key)
	var surface: Node = ship.model if ship is Pilot and is_instance_valid(ship.model) else ship
	for mark: Variant in surface.get_meta("scorch_marks", []):
		if is_instance_valid(mark):
			if mark.has_meta("cooling"):
				var cooling := mark.get_meta("cooling") as Tween
				if cooling != null and cooling.is_valid():
					cooling.kill()
			mark.hide()
	var sector := SectorVisuals.sector_of(ship)
	if sector != null and sector.player == ship and is_instance_valid(sector.player.camera):
		var camera := sector.player.camera
		var shake := camera.get_node_or_null(CameraShake.NODE_NAME) as CameraShake
		if shake != null:
			shake.settle()
		var transit := camera.get_node_or_null(WarpTransit.NODE_NAME) as WarpTransit
		if transit != null:
			transit.stop()


## Capture the last live motion before a lethal snapshot clears interpolation.
## If the reliable cue arrived first, its fragments are already in flight.
static func snapshot_death(ship: SpaceShip, point: Vector3, buffer: SnapshotBuffer) -> void:
	var speed := ship.velocity
	if buffer != null and buffer.samples.size() >= 2:
		speed = buffer.slope(buffer.samples.size() - 1) * ServerClock.TICK_RATE
	ship.set_meta("visual_drift", speed)
	if ship is Alien and ship.kind == "Scout" and ship.render_enabled:
		ship.set_meta("visual_hook_pose", ship.scout_hook_pose())
	var size := SectorVisuals.destruction_size(ship)
	var pending: CombatEffect
	for effect: Node3D in ship.get_tree().get_nodes_in_group("destruction_feedback"):
		if effect.get_parent() != ship.get_parent() or effect.is_queued_for_deletion() or not effect.has_meta("pending_breakup"):
			continue
		if point.distance_to(effect.global_position) <= WRECK_TOLERANCE and is_equal_approx(size, effect.get_meta("diameter")):
			if pending != null:
				return
			pending = effect as CombatEffect
	if pending != null:
		var wreck := pending.get_meta("pending_breakup") as Breakup
		wreck.inherit_motion(speed, size)
		# A late snapshot may still catch the release. Never swivel an
		# already detached shoulder back into its starting attitude.
		if wreck.age < 0.09 and ship.has_meta("visual_hook_pose"):
			wreck.hook_pose = ship.get_meta("visual_hook_pose")
		wreck.paint_plating(ship)
		pending.remove_meta("pending_breakup")


## The reliable cue has no identity. Only a unique dead hull at the server
## position can confirm it. A live neighbour is never evidence of a death.
static func snapshot_victim(parent: Node3D, point: Vector3, size: float) -> SpaceShip:
	var sector := SectorVisuals.sector_of(parent)
	var victim: SpaceShip
	for child in parent.get_children():
		if not child is SpaceShip or child.alive or (sector != null and child.map_id != sector.map_id):
			continue
		if point.distance_to(child.global_position) <= WRECK_TOLERANCE and is_equal_approx(SectorVisuals.destruction_size(child), size):
			if victim != null:
				return null
			victim = child
	return victim


## A cue can precede its victim. A unique catalog diameter determines geometry
## and timbre. Paint and motion still require a confirmed death.
static func wreck_profile(size: float, hull: SpaceShip) -> Dictionary:
	if hull != null:
		return WRECK_PROFILES.get(hull.kind, GENERIC_WRECK) if hull is Alien else GENERIC_WRECK
	return WRECK_PROFILES.get(wreck_kind(size), GENERIC_WRECK)


static func wreck_kind(size: float) -> String:
	for model: Dictionary in ShipCatalog.MODELS.values():
		if is_equal_approx(size, model.get("visual_diameter", 7.0)):
			return ""
	var match_kind := ""
	for kind: String in Alien.TYPES:
		if is_equal_approx(size, SectorVisuals.alien_diameter(kind)):
			if not match_kind.is_empty():
				return ""
			match_kind = kind
	return match_kind


static func breakup_at(parent: Node3D, location: Vector3, size: float, hull: SpaceShip = null) -> Breakup:
	var wreck := Breakup.new()
	wreck.profile = wreck_profile(size, hull)
	if hull == null:
		wreck.rng.seed = hash([location, snappedf(size, 0.001)])
	var sector := SectorVisuals.sector_of(parent)
	wreck.reduced = sector != null and sector.settings.reduce_motion
	wreck.split = wreck.profile.get("split", Split.NONE)
	wreck.paired_wings = wreck.split != Split.NONE and SectorVisuals.effects_quality(parent) > 1
	var camera := parent.get_viewport().get_camera_3d()
	var view := camera.global_position - location if camera != null else Vector3.BACK
	if camera != null and not wreck.reduced:
		wreck.patrol_range = smoothstep(36.0, 110.0, view.length())
	view = Vector3.BACK if view.is_zero_approx() else view.normalized()
	var wing := Vector3.RIGHT
	var hit := Vector3.ZERO
	if hull != null:
		wing = hull.global_basis.x
		# Replicated contact and death messages don't identify the killing
		# shot. A lost or late laser must never promote an earlier rocket.
		if hull.simulation_authority and not hull.alive and recent_contact(hull):
			wreck.rocket = hull.get_meta("visual_rocket_hit", false)
			hit = hull.get_meta("visual_hit_direction", Vector3.ZERO)
			if not wreck.paired_wings:
				wing -= hit * 0.65
		wreck.inherit_motion(hull.get_meta("visual_drift", hull.velocity), size, hit)
	# Keep separation legible even when the ship is seen edge on.
	wing = wing.slide(view)
	if wing.length_squared() < 0.09:
		wing = shield_frame(view).x
	if wreck.paired_wings:
		# Preserve the handedness of the hooks and fins. Anonymous cues
		# have no attitude, so present the matching head-on profile.
		var up := camera.global_basis.y if camera != null else Vector3.UP
		if wing.cross(up).dot(view) < 0.0:
			wing = -wing
		var right := wing.normalized()
		wreck.frame = Basis(right, view.cross(right), view)
		if wreck.split == Split.SCOUT:
			# Send the hot slivers away from the shooter without mirroring the hook.
			if right.dot(hit) > 0.0:
				wreck.exit_side = -1.0
			# Before confirmation only the catalog silhouette is known.
			var front := wreck.frame * Basis(Vector3.UP, PI)
			var bank := 0.18 if wreck.reduced else 0.55
			wreck.hook_pose = Transform3D(front * Basis(Vector3.FORWARD, bank), Vector3.ZERO) * scout_mount(wreck.patrol_range)
			if hull is Alien and hull.render_enabled:
				wreck.hook_pose = hull.get_meta("visual_hook_pose") if hull.has_meta("visual_hook_pose") else hull.scout_hook_pose()
		return wreck
	var axis := wing.normalized().rotated(view, wreck.rng.randf_range(-0.65, 0.65))
	if wreck.rng.randf() < 0.5:
		axis = -axis
	wreck.frame = Basis(axis, view.cross(axis), view)
	return wreck


## Free detonations and generic hulls have no breach to direct the pressure.
static func radial_flash(effect: CombatEffect, size: float, high: bool, destruction: bool, reduced: bool, venting: bool) -> void:
	var flash_tint: Color = FLASH_TINTS[randi() % FLASH_TINTS.size()]
	var core_size := 0.84 if destruction else 1.3
	var core := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * core_size, Color(1.0, 0.93, 0.8), 0.09 if destruction else 0.12)
	core.set_instance_shader_parameter("energy", 1.6 if venting else (2.0 if reduced else 5.0))
	# ACES and HDR glow on Forward+ spread the soft bloom much wider, so it is kept tighter there.
	var flash_size := CINEMATIC_FLASH_SCALE if cinematic() else 3.2
	if venting:
		flash_size *= 0.52
	var flash := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * flash_size, flash_tint, 0.17 if destruction else 0.26)
	var energy := CINEMATIC_FLASH_ENERGY if cinematic() else 2.5
	flash.set_instance_shader_parameter("energy", energy * (0.21 if venting else (0.65 if destruction else 1.0)))
	effect.create_tween().tween_property(flash, "scale", flash.scale * 1.8, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if high and not cinematic():
		# Compatibility has no HDR bloom to spread the flash into a warm halo, so draw one.
		var halo := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * 5.5, Color(1.0, 0.62, 0.3, 0.28), 0.5)
		halo.set_instance_shader_parameter("energy", 0.5)
		if size >= SHOCKWAVE_MIN_SIZE and not reduced and not venting:
			var rim := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * 1.5, Color(1.0, 0.72, 0.45, 0.25), 0.4)
			rim.set_instance_shader_parameter("ring", true)
			effect.create_tween().tween_property(rim, "scale", Vector3(size * 4.2, size * 4.2, 1.0), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# Stage 3: a pressure front beyond the fireball. Small
	# kills and rocket blasts skip it. High bends the scene; Low shows a soft ring.
	if size >= SHOCKWAVE_MIN_SIZE and (not high or reduced):
		var ring := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size, Color(1.0, 0.78, 0.55, 0.3), 0.45)
		ring.set_instance_shader_parameter("ring", true)
		effect.create_tween().tween_property(ring, "scale", Vector3(size * 2.8, size * 2.8, 1.0), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	elif size >= SHOCKWAVE_MIN_SIZE:
		var wave := SectorVisuals.effect_mesh(effect, "glow", "shockwave_material", Vector3.ZERO, Vector3.ONE * size * lerpf(4.6, 3.0, smoothstep(12.0, 30.0, size)))
		wave.set_instance_shader_parameter("strength", clampf(size / 10.0, 0.6, 1.0) * (0.07 if venting else (0.34 if destruction else 1.0)))
		wave.set_instance_shader_parameter("seed", randf())
		var waves := wave.create_tween()
		waves.tween_method(func(value: float): wave.set_instance_shader_parameter("progress", value), 0.0, 1.0, SHOCKWAVE_DURATION)
		waves.tween_callback(wave.queue_free)
	if high and not venting:
		# Anamorphic streak across the flash.
		var streak := SectorVisuals.glow(effect, Vector3.ZERO, Vector2(size * 4.0, size * 0.16), Color("ffd598"), 0.2)
		streak.set_instance_shader_parameter("energy", 2.8 if destruction and not reduced else 1.5)


static func blast(effect: CombatEffect, parent: Node3D, location: Vector3, size: float, wreck: Breakup = null, normal: Vector3 = Vector3.ZERO) -> void:
	var high := SectorVisuals.effects_quality(parent) > 1
	var destruction := wreck != null
	var reduced := destruction and wreck.reduced
	var split := destruction and wreck.paired_wings
	if not split:
		radial_flash(effect, size, high, destruction, reduced, high and destruction and not reduced and not wreck.rocket)
	# Stage 2: the two halves vent in sequence, leaving gaps for flying plates.
	if destruction:
		hull_fire(effect, size, wreck, high)
	else:
		for index in range(4 if high else 2):
			var delay := 0.0 if index == 0 else randf_range(0.0, 0.12)
			var spread := 0.0 if index == 0 else randf_range(0.2, 0.4)
			fire_puff(effect, random_direction() * size * spread, size * randf_range(0.85, 1.25), 1.0 if index == 0 else randf_range(0.6, 0.95), delay)
	if high:
		var light := SectorVisuals.effect_light(effect, Vector3.ZERO, Color("ffa04a"), maxf(size * 6.0, 20.0), 2.6 if split else 6.0, 0.98 if destruction else 0.7)
		if light != null and destruction:
			# Carry the one shared light through the gas towards the far breach.
			var sweep := func(age: float):
				var vent := -wreck.frame.x * size * (0.18 if reduced else 0.46)
				light.position = wreck.drift * age + vent * smoothstep(0.08, 0.48, age)
				light.light_color = Color("ffa04a").lerp(Color("ef5121"), age)
			light.create_tween().tween_method(sweep, 0.0, 0.98, 0.98)
	# Stage 4: sparks, burning debris trails, embers and smoke from the pooled emitters.
	var scale := size / 8.0
	var ember_scale := minf(scale * 2.1, scale * 1.2 + 1.5) if destruction and not reduced else scale * 1.2
	var jet := wreck.frame.x if destruction else normal
	if split:
		# Spray across the breach, clear of the departing wings.
		jet = wreck.frame * (wreck.profile["jet"] as Vector3).normalized()
	var spray := (2.45 if split else 1.65) * scale
	var sparks := EffectParticles.burst(parent, "blast_sparks", location, jet, scale * 0.8 if reduced else spray, HULL_FLASH, 0.5 if reduced else 1.0)
	if sparks != null and split and not reduced:
		# Widen the subpixel chips without sending them into the next target.
		sparks.set_instance_shader_parameter("size_scale", minf(scale * 4.4, 6.2))
	if high and destruction and not reduced and (not split or (wreck.split == Split.SCOUT and not wreck.rocket)):
		hot_chips(effect, location, wreck.frame.x * wreck.exit_side, clampf(scale * 1.6, 1.2, 3.0))
	EffectParticles.burst(parent, "embers", location, Vector3.ZERO, ember_scale, Color.WHITE, 1.0)
	var exhaust := location - wreck.frame.z * size * 0.24 if split else location
	EffectParticles.burst(parent, "smoke", exhaust, Vector3.ZERO, scale * (1.12 if split else 1.5), Color.WHITE, 1.0 if destruction else 0.5)
	if high and not reduced:
		EffectParticles.burst(parent, "debris", location, Vector3.ZERO, scale * 1.5, Color.WHITE, 1.0 if destruction else 0.4)


static func hull_fire(effect: CombatEffect, size: float, wreck: Breakup, high: bool) -> void:
	if wreck.paired_wings:
		wing_fire(effect, size, wreck)
		return
	var axis := wreck.frame.x
	var spread := size * (0.6 if wreck.reduced else 1.0)
	# The shader erodes the outer half of each billboard. Give small hulls
	# more burning volume without increasing the white ignition or boss fill.
	var volume := size * lerpf(1.48, 1.0, smoothstep(12.0, 30.0, size))
	# A rocket tears both sides open together. A laser burns through to the
	# opposite side later. Even Low keeps the three distinct ignition points.
	var breach := 0.08 if wreck.rocket else randf_range(0.21, 0.26)
	# Blow gas through the gap across the tumbling plates on a laser kill.
	var jets := high and not wreck.reduced and not wreck.rocket
	var vent := (wreck.frame.y + axis * 0.42).normalized() if jets else axis
	# Vent along the tear. The core burns out first, then the smaller fires
	# trail the two departing pieces, leaving the drive clear below the split.
	fire_puff(effect, Vector3.ZERO, volume * (0.62 if jets else 1.0), 0.91, 0.0, wreck)
	fire_puff(effect, (vent * 0.39 + wreck.frame.y * 0.09) * spread, volume * (0.85 if jets else 0.67), 0.8, 0.045, wreck, null, jets)
	fire_puff(effect, (-vent * 0.4 + wreck.frame.y * 0.14) * spread, volume * 0.78, 0.89, breach, wreck, null, jets)
	if not high:
		return
	# Spend two of the secondary puffs on the torn roots. Stagger the
	# cookoffs so the first plate is already smoking when the other flares.
	var sections := debris(effect, size, wreck)
	for index in 2:
		var section := sections[index]
		var ignition := 0.13 if index == 0 else breach + 0.2
		fire_puff(effect, section.position, section.scale.x * 3.05, 0.82, ignition, wreck, section)
	var count := 1 + randi() % 3
	if size > 8.0:
		count += 1 if size < 16.0 else 2
	for index in count:
		var late := index % 2 == 0
		var delay := (breach if late else 0.0) + randf_range(0.04, 0.13)
		# Stagger smaller vents across the keel, away from the core.
		var side := 1.0 if index % 4 < 2 else -1.0
		var offset := axis * (-0.24 if late else 0.21) + wreck.frame.y * side * randf_range(0.22, 0.36)
		fire_puff(effect, offset * spread, volume * randf_range(0.36, 0.53), randf_range(0.6, 0.9), delay, wreck)


## The first spray escapes through the break before the gas catches.
## Keep the later flames behind the armour and out of the empty span.
static func wing_fire(effect: CombatEffect, size: float, wreck: Breakup) -> void:
	var sections := debris(effect, size, wreck)
	var length := size * (0.66 if wreck.reduced else 1.0)
	var jet := wreck.frame * (wreck.profile["jet"] as Vector3).normalized()
	var breach := 0.21
	var second := -jet
	match wreck.split:
		Split.SCOUT:
			# One drive vents down and aft, lifting the crescent.
			second = -wreck.frame.y
			breach = 0.14
		Split.HEAVY:
			# The keel holds while the pressure blows out under each shoulder.
			second = jet.reflect(wreck.frame.y)
			breach = 0.33
	if wreck.rocket:
		breach = 0.07
	# Only the Sentinel cuts straight up its fork. Tear diagonally out
	# of the Scout's low drive and along the Heavy's horizontal seam.
	var cut := Vector3.ZERO
	if wreck.split == Split.SCOUT:
		cut = jet * length * 0.18
	elif wreck.split == Split.HEAVY:
		cut = wreck.frame.x * length * 0.11
	fire_puff(effect, cut, length * 0.62, 1.0, 0.0, wreck)
	# At patrol distance the pressure escapes past the silhouette. Enlarge
	# the two off-axis vents, keeping the initial flash inside the hull.
	var reach := 1.0 + 0.52 * wreck.patrol_range
	var first := 0.12 if wreck.split == Split.HEAVY else 0.045
	var venting := wreck.split == Split.SCOUT and not wreck.rocket and not wreck.reduced
	if venting:
		# Two rolling lobes backlight the separated metal. Keep the centre
		# free for the last, smaller ignition on the departing drive.
		var span := length * reach * lerpf(0.78, 1.0, wreck.patrol_range)
		fire_puff(effect, jet * span * 0.12, span * 2.9, 1.0, 0.03, wreck, null, true)
		fire_puff(effect, -jet * span * 0.32, span * 1.92, 0.9, breach, wreck, null, true)
		# The rising hook keeps its silhouette but loses the live ship's
		# bright enamel as it burns. Keep the newly exposed cut incandescent.
		for panel in wreck.panels:
			var piece := panel.get_ref() as MeshInstance3D
			piece.create_tween().tween_method(func(t: float): piece.set_instance_shader_parameter("charring", t), 0.0, 1.0, 0.23)
		burning_wake(effect, wreck, sections[0], size * 1.28, 2)
	else:
		fire_puff(effect, jet * length * 0.34 * reach, length * reach * 0.48, 0.88, first, wreck)
		fire_puff(effect, second * length * 0.28 * reach, length * reach * 0.43, 0.8, breach, wreck)
	for index in 2:
		var wing := sections[index]
		# The intact spar vents from its inboard end. Keep the opposite streak.
		var wake := 0.64
		if wreck.profile.has("second_spar"):
			wake = 0.58
		elif index == 0 and wreck.profile.has("spar"):
			wake = 0.42
		fire_puff(effect, wing.position, length * wake, 0.85, first + 0.04 if index == 0 else breach + 0.08, wreck, wing)
	# Short, staggered cookoffs along the split spine.
	if venting:
		var drive := wreck.torn_drive if wreck.torn_drive != null else sections[1]
		var ignition := lerpf(0.37, 0.33, wreck.patrol_range)
		fire_puff(effect, Vector3.ZERO, length * reach * 1.68, 1.0, ignition, wreck, drive, true)
		return
	for index in range(1, sections.size()):
		var direction := wreck.frame.x if index % 2 == 1 else -wreck.frame.x
		fire_puff(effect, direction * length * 0.16, length * 0.36, 0.75, breach + 0.09 * index, wreck)


static func fire_puff(effect: CombatEffect, offset: Vector3, scale: float, heat: float, delay: float, wreck: Breakup = null, section: MeshInstance3D = null, jet: bool = false) -> void:
	var puff := SectorVisuals.effect_mesh(effect, "glow", "fireball_material", offset, Vector3.ONE * scale)
	puff.set_instance_shader_parameter("seed", randf())
	var billow := jet and wreck != null and wreck.paired_wings
	if billow:
		puff.set_instance_shader_parameter("billow", true)
	if jet and section == null:
		puff.set_instance_shader_parameter("jet", 1.0)
		puff.extra_cull_margin = scale
	puff.set_instance_shader_parameter("heat", heat)
	puff.set_instance_shader_parameter("progress", 0.0)
	# Every puff ends before the root's lifetime, so spent quads stop shading early.
	var lifetime: float
	if wreck != null and wreck.paired_wings:
		var axis := wreck.frame.y if offset.is_zero_approx() else offset.normalized()
		if section != null and not billow:
			axis = section.basis.x.normalized()
		puff.set_instance_shader_parameter("vent_axis", axis)
		puff.set_instance_shader_parameter("compression", 0.08 if billow else (0.84 if delay == 0.0 else 0.68))
		if billow:
			lifetime = 0.43 if section != null else lerpf(0.41, 0.53, wreck.patrol_range)
			offset -= wreck.frame.z * scale * 0.19
			puff.position = offset
		elif section != null:
			puff.set_instance_shader_parameter("wake", true)
			lifetime = 0.98
		else:
			# Depth-tested gas can backlight a rolling shoulder without
			# washing out its broad face on either renderer.
			lifetime = 0.3 if delay == 0.0 else 0.52
			offset -= wreck.frame.z * scale * 0.28
			puff.position = offset
	elif wreck != null:
		puff.set_instance_shader_parameter("vent_axis", wreck.frame.x if offset.is_zero_approx() else offset.normalized())
		lifetime = 0.56 if delay == 0.0 else randf_range(0.68, 0.81)
	else:
		lifetime = randf_range(0.85, 1.05)
	lifetime = minf(lifetime, SectorVisuals.EXPLOSION_DURATION - 0.1 - delay)
	puff.visible = delay <= 0.0
	var tween := puff.create_tween().set_parallel(true)
	if delay > 0.0:
		tween.tween_callback(puff.show).set_delay(delay)
	tween.tween_method(func(value: float): puff.set_instance_shader_parameter("progress", value), 0.0, 1.0, lifetime).set_delay(delay)
	tween.tween_property(puff, "scale", puff.scale * 2.1, lifetime).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# Read motion at draw time like the fragments, including on Low.
	var expansion := 0.45 if billow else (1.82 if jet else (0.72 if wreck != null else 1.2))
	var expand := func(t: float):
		if section != null:
			if billow:
				puff.position = section.position + offset
				return
			if wreck.paired_wings:
				# Keep the wake on the separation axis while each plate tumbles.
				var axis := section.position.slide(wreck.frame.z).normalized()
				puff.set_instance_shader_parameter("vent_axis", axis)
				var root := 0.42
				if wreck.profile.has("second_spar"):
					root = 1.32
				elif wreck.profile.has("spar") and section.mesh == SectorVisuals.effect_resource("fragment_sweep"):
					root = 1.48
				puff.position = section.position - section.basis.x * root - wreck.frame.z * scale * 0.15
				return
			# Follow the inboard edge, including late snapshot drift. Leave
			# cooling gas behind the plate so the metal stays in silhouette.
			puff.position = section.position - section.basis.x * 0.42 - offset * (0.65 * t)
			return
		puff.position = offset * (1.0 + expansion * t)
		if wreck != null:
			puff.position += wreck.drift * (delay + lifetime * 0.42 * t)
	tween.tween_method(expand, 0.0, 1.0, lifetime).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.chain().tween_callback(puff.queue_free)


## Two to four sections and a few faster offcuts, at most eight draws.
static func debris(effect: CombatEffect, size: float, wreck: Breakup) -> Array[MeshInstance3D]:
	var sections: Array[MeshInstance3D] = []
	var rng := wreck.rng
	var parts: Array = wreck.profile["parts"]
	var connected := wreck.paired_wings and wreck.profile.has("spar")
	var banks := connected and wreck.profile.has("second_spar")
	var count := parts.size() + rng.randi_range(3, 4)
	var heavy: bool = wreck.paired_wings and wreck.split == Split.HEAVY
	if banks:
		count = parts.size() + 4
	elif connected and wreck.split == Split.SCOUT and not wreck.reduced and not wreck.rocket:
		# Two shoulders, two tips and a spar leave three draws for gas trails.
		count = parts.size() + 3
	# Sublinear growth keeps boss fragments from sweeping across the entire view.
	var span := minf(size, sqrt(size * 18.0))
	var width := span * float(wreck.profile["width"])
	var reach := span * (0.52 if wreck.reduced else 1.0)
	var mass := smoothstep(8.0, 18.0, size)
	var frame := wreck.frame
	var cross_angle := PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5
	var chip_angle := rng.randf_range(-PI, PI)
	for index in count:
		var large := index < parts.size()
		if connected and (index == parts.size() + 2 or (banks and index == parts.size() + 3)):
			# Each engine bank carries its own half of the split spine.
			var side := index - parts.size() - 2
			attach_spar(effect, wreck, sections[side], wreck.profile["spar" if side == 0 else "second_spar"])
			continue
		if wreck.paired_wings and index >= parts.size() and index < parts.size() + 2:
			# Spend two offcuts on the hooked lower halves, one per wing.
			tear_tip(effect, wreck, sections[index - parts.size()], index - parts.size())
			continue
		var paired := wreck.paired_wings and index < 2
		var shape: String = parts[index] if large else CHIP_SHAPES[rng.randi_range(0, 2)]
		var extent := rng.randf_range(0.10, 0.16)
		var angle := chip_angle + index * 2.4
		if large:
			extent = rng.randf_range(0.31, 0.36) if index < 2 else rng.randf_range(0.22, 0.27)
			angle = (0.0 if index < 2 else cross_angle) + PI * (index % 2)
		angle += rng.randf_range(-0.38, 0.38)
		if paired:
			extent = wreck.profile["extent"]
			angle = PI * index
		var outward := frame * Basis(Vector3.BACK, angle)
		var direction := (outward.x + frame.z * rng.randf_range(-0.26, 0.26)).normalized()
		var start := direction * span * (0.31 if large else 0.11)
		if paired:
			# Adjacent on impact, then two different arcs through the fire.
			start = outward.x * width * 0.26 + frame.z * span * 0.13
		elif wreck.paired_wings and large:
			start = direction * width * 0.08
		var chunk := SectorVisuals.effect_mesh(effect, "fragment_" + shape, "debris_material", start, Vector3.ONE)
		wreck.panels.append(weakref(chunk))
		if large:
			sections.append(chunk)
		var scale := width * extent
		if paired:
			launch_assembly(effect, wreck, chunk, width, index)
			continue
		if heavy and large:
			launch_reactor(effect, wreck, chunk, width, index == 2)
			continue
		# Keep the torn root (-X) inboard. Roll around a slightly canted
		# sight line so the metal still has a broad face as the flash clears.
		var tilt := 0.28 if large else 0.52
		var initial := outward * Basis(Vector3.RIGHT, PI * 0.5 + rng.randf_range(-tilt, tilt))
		var axis := (frame.z + outward.y * rng.randf_range(-tilt, tilt)).normalized()
		var spin := rng.randf_range(1.35, 2.25) * lerpf(1.2, 0.72, mass) if large else rng.randf_range(7.0, 12.0)
		if index % 2 == 1:
			spin = -spin
		if wreck.reduced:
			spin *= 0.18
		var speed := rng.randf_range(3.4, 5.2)
		if large:
			# The first side tears free, while the section carrying the late
			# burn and the deeper keel retain more of the ship's motion.
			match index:
				0: speed = rng.randf_range(2.85, 3.1) if not wreck.reduced else rng.randf_range(2.15, 2.55)
				1: speed = rng.randf_range(0.94, 1.1)
				2: speed = rng.randf_range(0.44, 0.66)
				_: speed = rng.randf_range(1.6, 2.1)
		if wreck.paired_wings and large:
			speed *= 0.54
		var launch := direction * reach * speed * (1.24 if wreck.rocket else 1.0)
		var life := rng.randf_range(1.13, 1.18) if large else rng.randf_range(0.76, 1.0)
		var origin := effect.global_position
		if index < 2 and not wreck.reduced and reserve_plate(effect, chunk):
			life = COASTING_LIFE
		chunk.basis = initial.scaled(Vector3.ONE * scale)
		chunk.set_instance_shader_parameter("seed", rng.randf())
		# One axis per body avoids Euler flips. Only the blast impulse falls
		# off, so the shared hull velocity survives until the metal cools.
		var tumble := func(t: float):
			var age := t * life
			var impulse := age / (1.0 + 0.36 * age)
			var point := origin + start + wreck.drift * age + launch * impulse
			var shrink := 1.0 - smoothstep(0.86 if large else 0.8, 1.0, t)
			var rotation := (Basis(axis, spin * age) * initial).scaled(Vector3.ONE * scale * maxf(0.001, shrink))
			chunk.global_transform = Transform3D(rotation, point)
			chunk.set_instance_shader_parameter("heat", 1.0 - smoothstep(0.34 if large else 0.14, 0.95, t))
		var motion := chunk.create_tween()
		motion.tween_method(tumble, 0.0, 1.0, life)
		motion.tween_callback(chunk.queue_free)
	return sections


## The reactor lid and cradle share their broad lower/upper rail. Run
## the crack across both before the mounts release in opposite directions.
static func launch_reactor(effect: CombatEffect, wreck: Breakup, chunk: MeshInstance3D, width: float, lid: bool) -> void:
	var mount := wreck.frame * Basis(Vector3.RIGHT, PI * 0.5)
	var origin := effect.global_position + wreck.frame.z * width * 0.22
	var size := width * 0.39
	var direction := Vector3(0.39, 1.36, -0.5) if lid else Vector3(-0.2, -1.02, 0.35)
	var release := 0.34 if lid else 0.49
	var strength := 0.32 if wreck.reduced else 1.0
	chunk.set_instance_shader_parameter("reactor", true)
	chunk.set_instance_shader_parameter("seed", wreck.rng.randf())
	var buckle := func(age: float):
		var t := maxf(0.0, age - release) * strength
		var shift := direction * width * (t * t / (t + 0.055))
		var scale := size * maxf(0.001, 1.0 - smoothstep(0.93, 1.18, age))
		var rotate := Basis(Vector3.UP, t * (2.65 if lid else -3.2)) * Basis(Vector3.RIGHT, t * 1.6)
		var basis := (mount * rotate).scaled(Vector3.ONE * scale)
		chunk.global_transform = Transform3D(basis, origin + wreck.drift * age + wreck.frame * shift)
		chunk.set_instance_shader_parameter("fracture", smoothstep(0.0, 0.29, age))
		chunk.set_instance_shader_parameter("heat", 1.0 - smoothstep(0.54, 1.12, age))
	buckle.call(0.0)
	var motion := chunk.create_tween()
	motion.tween_method(buckle, 0.0, 1.18, 1.18)
	motion.tween_callback(chunk.queue_free)


## Use the two long-lived slots for the Scout shoulder and blade, opposing
## Sentinel engines or Heavy armour. Start inside the span of the living ship.
## At range exaggerate the exposed face as it opens under the flash, then
## hold that scale through the roll. No ongoing camera tracking or resizing.
static func launch_assembly(effect: CombatEffect, wreck: Breakup, chunk: MeshInstance3D, width: float, side: int) -> void:
	var split := wreck.split
	var offcut := split == Split.SCOUT and side == 1
	var hook := split == Split.SCOUT and side == 0
	var life := COASTING_LIFE if not wreck.reduced and not offcut and reserve_plate(effect, chunk) else 1.18
	var center := effect.global_position
	var hand := 1.0 if side == 0 else -1.0
	var initial := wreck.frame * Basis(Vector3.BACK, PI * side) * Basis(Vector3.RIGHT, hand * PI * 0.5)
	if offcut:
		initial = wreck.hook_pose.basis.orthonormalized() * Basis(Vector3.BACK, PI)
		chunk.position = wreck.hook_pose.origin + initial.x * width * 0.64
	var origin := center + chunk.position
	var closed := float(wreck.profile["extent"])
	var exposed := lerpf(closed, 0.54 if offcut else wreck.profile["open_extent"], wreck.patrol_range)
	chunk.basis = initial.scaled(Vector3.ONE * width * closed)
	if hook:
		chunk.transform = wreck.hook_pose
	if split == Split.HEAVY:
		chunk.set_instance_shader_parameter("fracture", 0.0)
	chunk.set_instance_shader_parameter("seed", wreck.rng.randf())
	var coast := func(age: float):
		var travel := age * age / ((age + 0.08) * (1.0 + 0.36 * age))
		var turn := age * (0.18 if wreck.reduced else 1.0)
		var offset: Vector3
		var roll: float
		var pitch: float
		if split == Split.SENTINEL:
			# Opposing straight shears. One bank rolls off its top mount,
			# the other tumbles faster as the lower claw comes away.
			offset = Vector3(2.42, 0.33, 0.86) if side == 0 else Vector3(-2.31, -0.37, 0.42)
			offset *= travel
			roll = -0.46 * turn if side == 0 else 1.17 * turn
			pitch = 0.34 * sin(turn * 2.8) if side == 0 else -0.64 * sin(turn * 2.2)
		elif split == Split.HEAVY:
			# The keel buckles before the port mount gives. One slab rises
			# towards the pilot as the opposite side slowly rolls away.
			var released := maxf(age - (0.12 if side == 0 else 0.26), 0.0)
			var glide := released * released / ((released + 0.055) * (1.0 + 0.22 * released))
			offset = Vector3(1.97, 0.61, 0.98) if side == 0 else Vector3(-1.50, -0.32, -0.64)
			offset *= glide
			roll = hand * glide * (0.14 if wreck.reduced else 0.76)
			pitch = hand * 0.62 * sin(glide * 2.25) * (0.18 if wreck.reduced else 1.0)
			chunk.set_instance_shader_parameter("fracture", smoothstep(0.0, 0.09, released))
		elif offcut:
			offset = Vector3(-2.2, -0.46, -0.32) * travel
			roll = -1.52 * turn
			pitch = -0.72 * sin(turn * 3.2)
		else:
			# The Scout's remaining drive lifts the crescent clear, then
			# swings it across the top of the burst as the tip rips away.
			wreck.age = age
			var arc := travel * 1.14
			var kick := (1.0 - exp(-age * 8.0)) * wreck.patrol_range
			offset = Vector3(2.2 * travel + 2.55 * (1.0 - cos(arc)), 3.0 * sin(arc), 0.9 * travel)
			offset += Vector3(1.04, 1.42, 0.24) * kick
			roll = 0.22 * turn + 1.7 * maxf(turn - JOINT_RELEASE, 0.0)
			pitch = 0.41 * sin(turn * 4.1)
		var reach := width * (0.52 if wreck.reduced else 1.0) * (1.24 if wreck.rocket else 1.0)
		var point := wreck.drift * age + wreck.frame * offset * reach
		var opening := smoothstep(0.0, 0.18, age)
		if split == Split.HEAVY:
			opening = smoothstep(0.12 if side == 0 else 0.26, 0.48, age)
		var scale := width * lerpf(closed, exposed, opening)
		var shrink := maxf(0.001, 1.0 - smoothstep(life * 0.9, life, age))
		var basis := Basis(wreck.frame.z, roll) * initial * Basis(Vector3.RIGHT, pitch)
		if hook:
			var seat := wreck.hook_pose
			point += center + seat.origin
			scale = lerpf(seat.basis.x.length(), width * float(exposed), opening)
			basis = Basis(wreck.frame.z, roll) * seat.basis.orthonormalized() * Basis(Vector3.RIGHT, pitch)
		else:
			point += origin
		chunk.global_transform = Transform3D(basis.scaled(Vector3.ONE * scale * shrink), point)
		chunk.set_instance_shader_parameter("heat", 1.0 - smoothstep(0.34, 0.95, age / life))
	var motion := chunk.create_tween()
	motion.tween_method(coast, 0.0, life, life)
	motion.tween_callback(chunk.queue_free)


## Keep at most two draws from a kill in world space after loot appears.
static func reserve_plate(effect: CombatEffect, plate: MeshInstance3D) -> bool:
	if effect.get_tree().get_node_count_in_group("coasting_plates") >= COASTING_LIMIT:
		return false
	plate.add_to_group("coasting_plates")
	plate.create_tween().tween_callback(plate.reparent.bind(effect.get_parent())).set_delay(SectorVisuals.EXPLOSION_DURATION - 0.08)
	return true


## All three shells use the shoulder pivot. The hot centre collapses
## back to the shoulder as the cold blade comes free.
static func attach_spar(effect: CombatEffect, wreck: Breakup, wing: MeshInstance3D, shape: String) -> void:
	var spar := SectorVisuals.effect_mesh(effect, "fragment_" + shape, "debris_material", wing.position, Vector3.ONE)
	wreck.panels.append(weakref(spar))
	spar.basis = wing.basis
	spar.set_instance_shader_parameter("seed", wreck.rng.randf())
	var follow := func(age: float):
		var collapse := smoothstep(JOINT_RELEASE, 1.18, age)
		spar.global_transform = wing.global_transform * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * maxf(0.001, 1.0 - collapse)), Vector3.LEFT * 0.4 * collapse)
		spar.set_instance_shader_parameter("heat", 1.0 - collapse)
	var motion := spar.create_tween()
	motion.tween_method(follow, 0.0, 1.18, 1.18)
	motion.tween_callback(spar.queue_free)


## Initially seated against the shoulder. The lower blade tears away on
## the second burn. Its parent stays under the player's normal effect cap.
static func tear_tip(effect: CombatEffect, wreck: Breakup, wing: MeshInstance3D, side: int) -> void:
	var intact := side == 0 and wreck.profile.has("spar")
	var shape: String = wreck.profile["blade" if intact else "tip"]
	var tip := SectorVisuals.effect_mesh(effect, "fragment_" + shape, "debris_material", wing.position, Vector3.ONE)
	wreck.panels.append(weakref(tip))
	tip.basis = wing.basis
	tip.set_instance_shader_parameter("seed", wreck.rng.randf())
	var release := JOINT_RELEASE if intact else (0.43 if side == 0 else 0.61)
	var life := 1.18 if intact else 1.08
	if intact and not wreck.profile.has("second_spar") and wing.is_in_group("coasting_plates") and reserve_plate(effect, tip):
		life = 2.16
	var peel := func(age: float):
		var t := maxf(0.0, age - release)
		var arc := t * (0.35 if wreck.reduced else 1.0)
		var scale := maxf(0.001, 1.0 - smoothstep(maxf(release, life - 0.18), life, age))
		var separation := Vector3(0.46, 0.32, 2.55) if intact else Vector3(-0.6, 0.12, 1.65)
		tip.global_transform = wing.global_transform * Transform3D(Basis(Vector3.UP, arc * 1.6).scaled(Vector3.ONE * scale), separation * arc)
		tip.set_instance_shader_parameter("heat", scale)
		tip.set_instance_shader_parameter("joint_heat", smoothstep(0.0, 0.04, t) * (1.0 - smoothstep(0.08, 0.5, t)))
	var motion := tip.create_tween()
	motion.tween_method(peel, 0.0, life, life)
	if not wreck.reduced and SectorVisuals.effects_quality(effect) >= 2:
		motion.parallel().tween_callback(shear_sparks.bind(tip)).set_delay(release)
	motion.tween_callback(tip.queue_free)


## A short fan leaves each rotating joint as it shears. Use the existing
## blast pool and let the chips separate from the metal in world space.
static func shear_sparks(tip: MeshInstance3D) -> void:
	var joint := tip.to_global(Vector3(0, 0, tip.mesh.get_aabb().position.z))
	var axis := tip.global_basis.z + tip.global_basis.x * 0.6
	var reach := clampf(tip.global_basis.x.length() * 0.48, 0.7, 1.15)
	var chips := EffectParticles.burst(tip, "blast_sparks", joint, axis, reach, HULL_FLASH, 0.54)
	if chips != null:
		chips.set_instance_shader_parameter("size_scale", 2.4 + reach)


## A short ion flash at each nozzle when boost engages, in the engine's own blue.
## Rate-limited per ship, since remote boost state flickers with snapshot energy.
static func boost_burst(exhaust: ShipExhaust) -> void:
	var ship := exhaust.ship
	if not is_instance_valid(ship) or SectorVisuals.sector_of(ship) == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(exhaust.get_meta("boost_burst_msec", -BOOST_BURST_INTERVAL_MSEC)) < BOOST_BURST_INTERVAL_MSEC:
		return
	exhaust.set_meta("boost_burst_msec", now)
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
		"surge_material": "progress", "wake_material": "progress",
		"glow_material": "opacity", "laser_material": "progress", "fireball_material": "progress",
		"shockwave_material": "progress", "scorch_material": "heat", "streak_material": "tint",
	}
	for surface: String in parts:
		var part := SectorVisuals.effect_mesh(probe, "glow", surface, Vector3.ZERO, Vector3.ONE)
		part.set_instance_shader_parameter(parts[surface], Color.TRANSPARENT if parts[surface] == "tint" else (0.0 if parts[surface] != "progress" else 1.0))
	SectorVisuals.effect_mesh(probe, "shell_high", "pilot_crest_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	for shell in ["shell_low", "shell_high"]:
		SectorVisuals.effect_mesh(probe, shell, "shield_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	SectorVisuals.effect_mesh(probe, "fragment_fin", "fracture_material", Vector3.ZERO, Vector3.ONE * 0.02).set_instance_shader_parameter("progress", 1.0)
	# Spent shards draw black. Debris stays small but not degenerate (see the particles).
	SectorVisuals.effect_mesh(probe, "spall", "spall_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	SectorVisuals.effect_mesh(probe, "shield_shards", "shards_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	# All fragments share one vertex format and material. Cache every shape,
	# but only one has to draw to warm the shader.
	for shape: String in FRAGMENTS:
		SectorVisuals.effect_resource("fragment_" + shape)
	for shape: String in WING_SECTIONS:
		SectorVisuals.effect_resource("fragment_" + shape)
	SectorVisuals.effect_mesh(probe, "fragment_fin", "debris_material", Vector3.ZERO, Vector3.ONE * 0.02).set_instance_shader_parameter("heat", 0.0)
	# Set up like the pool's emitters, which draw the real bursts, at full node scale:
	# Compatibility did not reliably pair a shrunken emitter with the probe's light.
	# Their particles are kept tiny and black instead, and always alive, so every
	# drawn frame includes them.
	for kind in ["sparks", "hit_embers", "hit_debris", "shards", "smoke"]:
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


## X spans one unit from torn root to tip. The XZ outlines wind around
## the origin so even a swept leading edge can use a flat-shaded fan.
const FRAGMENTS := {
	"crescent": {"depth": 0.06, "outline": [
		Vector2(-0.50, -0.07), Vector2(-0.16, -0.23), Vector2(0.20, -0.19),
		Vector2(0.42, 0.03), Vector2(0.50, 0.39), Vector2(0.11, 0.10),
		Vector2(-0.42, 0.19), Vector2(-0.32, 0.02)]},
	"fin": {"depth": 0.055, "outline": [
		Vector2(-0.50, -0.18), Vector2(0.17, -0.16), Vector2(0.50, -0.04),
		Vector2(0.14, 0.17), Vector2(-0.34, 0.24), Vector2(-0.26, 0.02)]},
	"talon": {"depth": 0.08, "outline": [
		Vector2(-0.50, -0.29), Vector2(0.28, -0.19), Vector2(0.50, -0.32),
		Vector2(0.39, 0.10), Vector2(-0.03, 0.27), Vector2(-0.44, 0.19),
		Vector2(-0.30, -0.06)]},
	"wedge": {"depth": 0.09, "outline": [
		Vector2(-0.50, -0.21), Vector2(-0.12, -0.34), Vector2(0.50, 0.07),
		Vector2(0.09, 0.30), Vector2(-0.23, 0.24), Vector2(-0.40, 0.31),
		Vector2(-0.31, -0.04)]},
	"shoulder": {"depth": 0.14, "outline": [
		Vector2(-0.50, -0.31), Vector2(0.18, -0.33), Vector2(0.50, 0.02),
		Vector2(0.40, 0.29), Vector2(0.09, 0.29), Vector2(0.02, 0.16),
		Vector2(-0.39, 0.25), Vector2(-0.27, 0.02)]},
	"keel": {"depth": 0.17, "outline": [
		Vector2(-0.50, -0.23), Vector2(0.47, -0.30), Vector2(0.50, 0.05),
		Vector2(0.23, 0.08), Vector2(0.16, 0.33), Vector2(-0.25, 0.34),
		Vector2(-0.40, 0.13), Vector2(-0.29, -0.02)]},
	"cowl": {"depth": 0.12, "outline": [
		Vector2(-0.48, -0.32), Vector2(-0.21, -0.19), Vector2(0.25, -0.21),
		Vector2(0.52, -0.06), Vector2(0.41, 0.24), Vector2(-0.36, 0.19),
		Vector2(-0.25, -0.06)]},
	"crystal": {"depth": 0.11, "outline": [
		Vector2(-0.50, -0.10), Vector2(-0.14, -0.31), Vector2(0.50, 0.06),
		Vector2(-0.20, 0.32), Vector2(-0.36, 0.11), Vector2(-0.27, 0.02)]},
	"track": {"depth": 0.13, "outline": [
		Vector2(-0.50, -0.25), Vector2(-0.08, -0.25), Vector2(0.05, -0.13),
		Vector2(0.50, -0.13), Vector2(0.50, 0.15), Vector2(0.32, 0.25),
		Vector2(-0.43, 0.25), Vector2(-0.33, 0.05)]},
}


## Front profiles of the runtime GLBs. Each row gives the distance down
## the wing, inboard X and outboard X. Each pair shares its last/first
## row, so the blade and shoulder mate before separating. The scout
## curls back inward, the sentinel has a high fin and the heavy a
## low, armoured shoulder. Loft both faces for the roll past the flash.
const WING_SECTIONS := {
	"sweep": {"depth": 0.14, "rows": [
		Vector3(-0.57, -0.39, -0.18), Vector3(-0.49, -0.34, 0.09),
		Vector3(-0.36, -0.47, 0.28), Vector3(-0.24, -0.51, 0.38),
		Vector3(-0.06, -0.51, 0.46), Vector3(0.06, -0.42, 0.49),
		Vector3(0.14, -0.09, 0.48), Vector3(0.36, 0.05, 0.51)]},
	"sickle": {"depth": 0.14, "rows": [
		Vector3(0.36, 0.05, 0.51), Vector3(0.53, 0.04, 0.48),
		Vector3(0.73, -0.03, 0.40), Vector3(0.91, -0.23, 0.27),
		Vector3(1.03, -0.42, 0.12), Vector3(1.14, -0.44, -0.15),
		Vector3(1.27, -0.57, -0.49)]},
	"bridge": {"depth": 0.16, "cut": true, "rows": [
		Vector3(-0.38, -0.89, -0.39), Vector3(-0.31, -1.24, -0.38),
		Vector3(-0.21, -1.55, -0.37), Vector3(-0.12, -1.46, -0.37),
		Vector3(0.02, -1.60, -0.37), Vector3(0.13, -1.34, -0.47),
		Vector3(0.22, -1.17, -0.93)]},
	"tower": {"depth": 0.15, "rows": [
		Vector3(-0.84, -0.39, 0.02), Vector3(-0.73, -0.44, 0.12),
		Vector3(-0.48, -0.44, 0.14), Vector3(-0.45, -0.39, 0.27),
		Vector3(-0.32, -0.49, 0.27), Vector3(-0.26, -0.49, 0.44),
		Vector3(-0.05, -0.48, 0.44), Vector3(0.03, -0.48, 0.35),
		Vector3(0.14, -0.14, 0.41)]},
	"greave": {"depth": 0.15, "rows": [
		Vector3(0.14, -0.14, 0.41), Vector3(0.32, -0.13, 0.56),
		Vector3(0.59, 0.01, 0.56), Vector3(0.64, 0.17, 0.48),
		Vector3(0.97, 0.19, 0.48), Vector3(1.02, 0.29, 0.46)]},
	"fork": {"depth": 0.17, "cut": true, "rows": [
		Vector3(-0.73, -1.29, -0.97), Vector3(-0.62, -1.35, -0.87),
		Vector3(-0.33, -1.30, -0.87), Vector3(-0.30, -1.35, -0.38),
		Vector3(-0.10, -1.27, -0.38), Vector3(0.04, -1.36, -0.38),
		Vector3(0.14, -1.28, -0.51), Vector3(0.19, -1.23, -0.80)]},
	"intake": {"depth": 0.17, "cut": true, "rows": [
		Vector3(-0.65, -1.36, -1.05), Vector3(-0.54, -1.33, -0.90),
		Vector3(-0.32, -1.30, -0.90), Vector3(-0.28, -1.39, -0.38),
		Vector3(-0.09, -1.26, -0.38), Vector3(0.05, -1.37, -0.38),
		Vector3(0.17, -1.12, -0.47), Vector3(0.20, -1.08, -0.73)]},
	"arch": {"depth": 0.10, "cut": true, "rows": [
		Vector3(-0.77, -0.26, -0.21), Vector3(-0.63, 0.06, 0.33),
		Vector3(-0.46, 0.07, 0.50), Vector3(-0.27, -0.32, 0.47),
		Vector3(-0.15, -0.50, 0.41), Vector3(-0.04, -0.36, 0.49),
		Vector3(0.10, -0.49, 0.50), Vector3(0.17, 0.08, 0.49)]},
	"hook": {"depth": 0.09, "rows": [
		Vector3(0.17, 0.08, 0.49), Vector3(0.41, 0.14, 0.44),
		Vector3(0.67, -0.04, 0.28), Vector3(0.88, -0.07, -0.03)]},
	"stabilizer": {"depth": 0.15, "rows": [
		Vector3(-0.78, -0.39, 0.01), Vector3(-0.66, -0.43, 0.16),
		Vector3(-0.35, -0.43, 0.16), Vector3(-0.31, -0.50, 0.37),
		Vector3(-0.18, -0.49, 0.50), Vector3(-0.06, -0.49, 0.40),
		Vector3(0.08, -0.43, 0.46), Vector3(0.14, 0.01, 0.46)]},
	"claw": {"depth": 0.15, "rows": [
		Vector3(0.14, 0.01, 0.46), Vector3(0.43, 0.07, 0.52),
		Vector3(0.74, 0.25, 0.42), Vector3(0.81, 0.32, 0.39)]},
	"mantle": {"depth": 0.17, "cut": true, "rows": [
		Vector3(-0.38, -0.38, 0.13), Vector3(-0.29, -0.50, 0.32),
		Vector3(-0.16, -0.34, 0.46), Vector3(0.04, -0.47, 0.50),
		Vector3(0.17, -0.31, 0.46), Vector3(0.24, 0.02, 0.42)]},
	"spur": {"depth": 0.13, "rows": [
		Vector3(0.24, 0.02, 0.42), Vector3(0.44, 0.11, 0.43),
		Vector3(0.62, 0.28, 0.36)]},
	"reactor": {"depth": 0.18, "rows": [
		Vector3(-0.42, -0.18, 0.18), Vector3(-0.35, -0.26, 0.26),
		Vector3(-0.22, -0.28, 0.28), Vector3(-0.16, -0.45, 0.45),
		Vector3(-0.08, -0.50, 0.50), Vector3(0.00, -0.48, 0.48)]},
	"cradle": {"depth": 0.18, "rows": [
		Vector3(0.00, -0.48, 0.48), Vector3(0.13, -0.43, 0.43),
		Vector3(0.19, -0.28, 0.28), Vector3(0.36, -0.24, 0.24),
		Vector3(0.42, -0.08, 0.08)]},
}


static func hull_fragment(shape: String) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	if shape == "scout_hook":
		append_wing(tool, WING_SECTIONS["sweep"])
		append_wing(tool, WING_SECTIONS["sickle"])
	elif WING_SECTIONS.has(shape):
		append_wing(tool, WING_SECTIONS[shape])
	else:
		append_fragment(tool, shape)
	tool.generate_normals()
	return tool.commit()


## Loft a closed metal shell with individual raised enamel panels on
## both faces. Vertex alpha tags the shell for the painted debris shader.
static func append_wing(tool: SurfaceTool, section: Dictionary) -> void:
	var rows: Array = section["rows"]
	var depth: float = section["depth"]
	# W runs from the torn edge to the painted rail on both sides.
	# Leave mating surfaces cold until the joint actually fails.
	var previous: Array[Vector4] = []
	# V measures distance from the joint. The second UV tile marks
	# the shells whose inboard rail is a torn edge from frame one.
	var top: float = rows[0].x - (2.0 if section.has("cut") else 0.0)
	for row: Vector3 in rows:
		var rail: Array[Vector4] = [
			Vector4(row.y, depth, row.x, 0), Vector4(row.z, depth, row.x, 1),
			Vector4(row.z, -depth, row.x, 1), Vector4(row.y, -depth, row.x, 0)]
		if previous.is_empty():
			wing_quad(tool, rail[3], rail[2], rail[1], rail[0], Color.BLUE, top)
		else:
			for index in 4:
				var next := (index + 1) % 4
				var a := previous[index]
				var b := previous[next]
				var c := rail[next]
				var d := rail[index]
				if index % 2 == 1:
					wing_quad(tool, a, b, c, d, Color.BLACK, top)
					continue
				var center := (a + b + c + d) * 0.25
				center.y += signf(a.y) * 0.12
				var inner := [a.lerp(center, 0.18), b.lerp(center, 0.18), c.lerp(center, 0.18), d.lerp(center, 0.18)]
				wing_quad(tool, a, b, inner[1], inner[0], Color.BLUE, top)
				wing_quad(tool, b, c, inner[2], inner[1], Color.BLACK, top)
				wing_quad(tool, c, d, inner[3], inner[2], Color.BLACK, top)
				wing_quad(tool, d, a, inner[0], inner[3], Color.BLUE, top)
				wing_quad(tool, inner[0], inner[1], inner[2], inner[3], Color.GREEN, top)
		previous = rail
	wing_quad(tool, previous[0], previous[1], previous[2], previous[3], Color.BLACK, top)


static func wing_quad(tool: SurfaceTool, a: Vector4, b: Vector4, c: Vector4, d: Vector4, finish: Color, top: float) -> void:
	for point: Vector4 in [a, b, c, a, c, d]:
		# The Scout hook turns back across the root's X without sharing the cut.
		var dye := Color.RED if point.x < -0.35 and point.z < 0.3 else finish
		dye.a = 0.0
		tool.set_color(dye)
		tool.set_uv(Vector2(point.w, point.z - top))
		tool.add_vertex(Vector3(point.x, point.y, point.z))


## RGB marks hot fractures, painted armour and bare bevels respectively.
## Pooled chips omit the bevel and use green for the particle shader's shape ID.
static func append_fragment(tool: SurfaceTool, shape: String, chip: int = -1) -> void:
	var outline: Array = FRAGMENTS[shape]["outline"]
	var depth: float = FRAGMENTS[shape]["depth"]
	for index in outline.size():
		var a: Vector2 = outline[index]
		var b: Vector2 = outline[(index + 1) % outline.size()]
		var top_a := Vector3(a.x, depth, a.y)
		var top_b := Vector3(b.x, depth, b.y)
		var low_a := Vector3(a.x, -depth, a.y)
		var low_b := Vector3(b.x, -depth, b.y)
		# Only the final two facets form the jagged break at the inboard end.
		var torn := index >= outline.size() - 2
		tool.set_color(Color(1.0 if torn else 0.0, maxf(chip * 0.5, 0.0), 0.0))
		for point: Vector3 in [top_a, low_a, top_b, top_b, low_a, low_b]:
			tool.add_vertex(point)
		for top in [true, false]:
			var inner_a := top_a if top else low_b
			var inner_b := top_b if top else low_a
			if chip < 0:
				var inset := Vector3(0.89, 1.28, 0.89)
				var outer_a := inner_a
				var outer_b := inner_b
				inner_a *= inset
				inner_b *= inset
				tool.set_color(Color.RED if torn else Color.BLUE)
				for point: Vector3 in [outer_a, outer_b, inner_b, outer_a, inner_b, inner_a]:
					tool.add_vertex(point)
				# The raised ridge continues over surviving plates. Leave the
				# broken end and an exposed strip of machinery dark.
				tool.set_color(Color.BLACK if torn or index == 2 else Color.GREEN)
			else:
				tool.set_color(Color(0.0, chip * 0.5, 0.0))
			tool.add_vertex(Vector3(0.0, inner_a.y * 1.35, 0.0))
			tool.add_vertex(inner_a)
			tool.add_vertex(inner_b)


## Build all three particle shapes into one surface without reading meshes back.
static func fragment_set() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for index in CHIP_SHAPES.size():
		append_fragment(tool, CHIP_SHAPES[index], index)
	tool.generate_normals()
	return tool.commit()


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
