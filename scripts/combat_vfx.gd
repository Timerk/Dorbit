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
const SHIELD_CELL_SCALE: float = 7.0 # Hex cells per unit of the shield shader's projected plane.
const SHATTER_CELLS: float = 3.6 # Radius of the shed patch, in cells.
# Shield break flare, as multiples of the shield radius. The glow shader draws its ring
# at 0.85 of the quad's half-size, so 2.35 puts the ring on the bubble's outline.
const BREACH_SIZE: float = 0.75
const BREACH_ENERGY: float = 2.4
const RIM_RING_SIZE: float = 2.35
const SCORCH_MARKS: int = 3 # Molten spots kept per ship, reused oldest first.
const SCORCH_COOLING: float = 2.4
const SHIELD_TINT := Color("65dfff")
const HULL_FLASH := Color("ffaf50")
const FLASH_TINTS: Array[Color] = [Color("ffc46e"), Color("ffd59a"), Color("ffb35a")]
const SHOCKWAVE_DURATION: float = 0.3
const BOOST_BURST_INTERVAL_MSEC: int = 1500
const SHOCKWAVE_MIN_SIZE: float = 4.5 # Rocket blasts and the smallest hulls skip the heat ring.
# Forward+ tonemaps the whole HDR frame with ACES and spreads only very bright
# sources, so additive cores need more energy and lasers a wider halo there.
# Compatibility tonemaps per material and keeps the original tuning.
const CINEMATIC_LASER_GAIN: float = 3.5
const CINEMATIC_LASER_HALO: float = 1.9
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
			surface.set_shader_parameter("tint_saturation", 1.0 if full else COMPATIBILITY_LASER_SATURATION)
			surface.set_shader_parameter("halo_gain", 1.0 if full else COMPATIBILITY_LASER_HALO_GAIN)
			surface.set_shader_parameter("core_white", 1.0 if full else COMPATIBILITY_LASER_CORE_WHITE)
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


static func laser(parent: Node3D, start: Vector3, finish: Vector3, hostile: bool, ammo_type: String) -> void:
	SectorVisuals.sound(parent, "laser", start)
	if start.distance_squared_to(finish) < 0.01:
		return
	var direction := (finish - start).normalized()
	# Use the existing shot endpoints for presentation; no additional combat RPCs.
	var target := SectorVisuals.shot_target(parent, finish)
	var endpoint := finish
	if target != null:
		target.set_meta("visual_hit_direction", -direction)
		target.set_meta("visual_hit_time", Time.get_ticks_msec())
		var contact_radius := SectorVisuals.shield_radius(target) if target.shield > 0.0 else SectorVisuals.hull_contact(target, -direction).length()
		endpoint -= direction * minf(contact_radius, start.distance_to(finish) * 0.5)
	# Steady: the beam is drawn through its whole short life even across a frame hitch.
	var effect := SectorVisuals.feedback_root(parent, start, LASER_DURATION, SectorVisuals.EFFECT_LIMIT, true)
	if effect == null:
		return
	effect.set_meta("laser", true)
	var high := SectorVisuals.effects_quality(parent) > 1
	var color: Color = Color("ff6245") if hostile else Ammunition.TYPES.get(ammo_type, Ammunition.TYPES["x1"])["color"]
	var core := color.lerp(Color.WHITE, 0.35)
	var length := start.distance_to(endpoint)
	# One ribbon carries the white core, coloured falloff, energy noise and bolt head.
	var beam := SectorVisuals.effect_mesh(effect, "glow", "laser_material", (endpoint - start) * 0.5, Vector3((1.2 if high else 0.9) * (CINEMATIC_LASER_HALO if cinematic() else COMPATIBILITY_LASER_HALO), length, 1.0))
	beam.quaternion = Quaternion(Vector3.UP, direction)
	beam.set_instance_shader_parameter("tint", core)
	beam.set_instance_shader_parameter("beam_length", length)
	beam.set_instance_shader_parameter("seed", randf())
	effect.track(beam, "progress", 0.0, 1.0, 0.0, LASER_DURATION)
	# Muzzle flash at the hardpoint.
	var muzzle := steady_glow(effect, direction * 0.3, Vector2.ONE * (2.6 if high else 1.8), color, 0.09)
	muzzle.set_instance_shader_parameter("star", true)
	muzzle.set_instance_shader_parameter("energy", 3.0)
	if high:
		steady_glow(effect, Vector3.ZERO, Vector2.ONE * 4.5, color, 0.06).set_instance_shader_parameter("energy", 0.6)
	# Impact splash once the bolt head arrives.
	var splash := steady_glow(effect, endpoint - start, Vector2.ONE * (2.2 if high else 1.8), color, 0.12)
	splash.set_instance_shader_parameter("star", true)
	splash.set_instance_shader_parameter("energy", 3.5)
	if target != null:
		EffectParticles.burst(parent, "sparks", endpoint, -direction, 0.55, core, 0.45)
		# Hits briefly light the target hull in the beam colour.
		if high:
			SectorVisuals.effect_light(effect, endpoint - start, color, 12.0, 3.0, 0.16)


## SectorVisuals.glow on a steady effect's clock.
static func steady_glow(effect: CombatEffect, location: Vector3, size: Vector2, color: Color, duration: float) -> MeshInstance3D:
	var flash := SectorVisuals.effect_mesh(effect, "glow", "glow_material", location, Vector3(size.x, size.y, 1.0))
	flash.set_instance_shader_parameter("tint", color)
	effect.track(flash, "opacity", 1.0, 0.0, 0.0, duration, true)
	return flash


static func impact(ship: Node3D, location: Vector3, shield_hit: bool, hull_hit: bool, shield_broke: bool = false) -> void:
	# Parent effects to the sector so a destroyed ship cannot hide its final impact.
	var world := ship.get_parent() as Node3D
	if world == null or not (shield_hit or hull_hit):
		return
	SectorVisuals.sound(ship, "hull" if hull_hit else "shield", location)
	var shatter := shield_hit and shield_broke
	var duration := SHATTER_DURATION if shatter else SHIELD_DURATION
	var effect := SectorVisuals.feedback_root(world, location, duration)
	if effect == null:
		return
	if ship is SpaceShip:
		effect.follow = weakref(ship)
	var camera := ship.get_viewport().get_camera_3d()
	var direction := (camera.global_position - location).normalized() if camera != null else Vector3.BACK
	if Time.get_ticks_msec() - int(ship.get_meta("visual_hit_time", -1000)) < 500:
		direction = ship.get_meta("visual_hit_direction", direction)
	var radius := SectorVisuals.shield_radius(ship)
	var quality := SectorVisuals.effects_quality(ship)
	var home := SectorVisuals.sector_of(ship)
	var local_pilot: bool = home != null and home.player == ship
	if shield_hit:
		var pulse := SectorVisuals.effect_mesh(effect, "shell_low" if quality == 1 else "shell_high", "shield_material", Vector3.ZERO, Vector3.ONE * radius * (1.04 if shatter else 1.0))
		pulse.set_instance_shader_parameter("hit_direction", direction)
		pulse.set_instance_shader_parameter("shatter", 1.0 if shatter else 0.0)
		if ship is SpaceShip and ship.max_shield > 0.0:
			pulse.set_instance_shader_parameter("charge", clampf(ship.shield / ship.max_shield, 0.0, 1.0))
		pulse.create_tween().tween_method(func(value: float): pulse.set_instance_shader_parameter("progress", value), 0.0, 1.0, duration)
		if quality > 1 and not shatter:
			var flare := SectorVisuals.glow(effect, direction * radius, Vector2.ONE * 1.8, SHIELD_TINT, 0.14)
			flare.set_instance_shader_parameter("star", true)
			flare.set_instance_shader_parameter("energy", 1.8)
		if shatter:
			shield_break(effect, ship, location, direction, radius, quality)
		elif quality > 1:
			EffectParticles.burst(ship, "shards", location + direction * radius, direction, 0.22, Color.WHITE, 0.2)
		if local_pilot:
			CameraShake.add(ship, 0.45 if shatter else 0.12, null, 120.0, -direction)
	if hull_hit:
		var contact := SectorVisuals.hull_contact(ship, direction)
		var flash := SectorVisuals.glow(effect, contact, Vector2.ONE * 3.0, HULL_FLASH, 0.18)
		flash.set_instance_shader_parameter("star", true)
		flash.set_instance_shader_parameter("energy", 3.0)
		EffectParticles.burst(ship, "sparks", location + contact, direction, 0.75, Color.WHITE, 1.0)
		if quality > 1:
			EffectParticles.burst(ship, "hit_debris", location + contact, direction, 0.22, Color.WHITE, 0.3)
			EffectParticles.burst(ship, "hit_embers", location + contact, direction, 0.35, Color.WHITE, 0.25)
		scorch(ship, contact)
		if local_pilot:
			CameraShake.add(ship, 0.22, null, 120.0, -direction)


## The hit that empties a shield: the hex cells around the impact tear off as shards,
## a white flash and a crackle run across the bubble, then the shot reaches the hull
## in a spray of sparks. Nothing stays on screen afterwards; a 0 shield has no dome.
static func shield_break(effect: CombatEffect, ship: Node3D, location: Vector3, direction: Vector3, radius: float, quality: int) -> void:
	var shards := SectorVisuals.effect_mesh(effect, "shield_shards", "shards_material", Vector3.ZERO, Vector3.ONE)
	shards.name = "ShieldShards"
	shards.basis = shield_frame(direction).scaled(Vector3.ONE * radius * 1.04)
	shards.set_instance_shader_parameter("tint", SHIELD_TINT)
	shards.create_tween().tween_method(func(value: float): shards.set_instance_shader_parameter("progress", value), 0.0, 1.0, SHATTER_DURATION)
	# A short, tight flare at the breach and a cyan ring that flashes round the
	# bubble's outline and spreads. A wide soft bloom over the whole bubble summed
	# with the shards into a white ball that hid the ship, so the centre stays clear.
	var breach := SectorVisuals.glow(effect, direction * radius, Vector2.ONE * radius * BREACH_SIZE, SHIELD_TINT.lerp(Color.WHITE, 0.45), 0.12)
	breach.set_instance_shader_parameter("star", true)
	breach.set_instance_shader_parameter("energy", BREACH_ENERGY)
	var outline := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * radius * RIM_RING_SIZE, SHIELD_TINT, 0.24)
	outline.set_instance_shader_parameter("ring", true)
	outline.set_instance_shader_parameter("energy", 1.1 if cinematic() else 1.4)
	effect.create_tween().tween_property(outline, "scale", outline.scale * 1.3, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	EffectParticles.burst(ship, "shards", location + direction * radius, direction, radius * 0.22, SHIELD_TINT.lerp(Color.WHITE, 0.3), 0.8 if quality > 1 else 0.5)
	if quality > 1:
		SectorVisuals.effect_light(effect, direction * radius, SHIELD_TINT, radius * 5.0, 3.0, 0.3)
	# The shot carries through to the hull a beat later.
	var contact := SectorVisuals.hull_contact(ship, direction)
	var hull := effect.create_tween()
	hull.tween_interval(0.09)
	hull.tween_callback(func():
		var flash := SectorVisuals.glow(effect, contact, Vector2.ONE * 2.6, HULL_FLASH, 0.18)
		flash.set_instance_shader_parameter("star", true)
		flash.set_instance_shader_parameter("energy", 3.0)
		EffectParticles.burst(ship, "sparks", effect.global_position + contact, direction, 0.8, Color.WHITE, 1.0))


## A molten spot that sticks to the hull and cools. Each ship keeps a few marks and
## recycles the oldest, so sustained fire allocates nothing.
static func scorch(ship: Node3D, contact: Vector3) -> void:
	if not ship is SpaceShip or not ship.is_inside_tree():
		return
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
	mark.position = ship.global_basis.inverse() * contact * 0.97
	mark.scale = Vector3.ONE * randf_range(0.8, 1.3)
	mark.set_instance_shader_parameter("seed", randf())
	mark.show()
	var cooling := mark.create_tween()
	cooling.tween_method(func(value: float): mark.set_instance_shader_parameter("heat", value), 1.0, 0.0, SCORCH_COOLING).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	cooling.tween_callback(mark.hide)
	mark.set_meta("cooling", cooling)


static func explosion(parent: Node3D, location: Vector3, diameter: float) -> void:
	SectorVisuals.sound(parent, "destruction", location)
	var effect := SectorVisuals.feedback_root(parent, location, SectorVisuals.EXPLOSION_DURATION, SectorVisuals.DESTRUCTION_LIMIT)
	if effect == null:
		return
	effect.add_to_group("destruction_feedback")
	var size := maxf(diameter, 1.0)
	effect.set_meta("diameter", size)
	blast(effect, parent, location, size, true)
	CameraShake.add(parent, clampf(size / 14.0, 0.25, 0.85), location, 90.0 + size * 10.0)


## Detonation for a rocket. It never joins destruction_feedback, so loot timing is unaffected.
static func rocket_blast(parent: Node3D, location: Vector3, hit: bool) -> void:
	var effect := SectorVisuals.feedback_root(parent, location, 0.9)
	if effect == null:
		return
	if hit:
		blast(effect, parent, location, 3.2, false)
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
	for group in ["transient_feedback", "rocket_trails"]:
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
	for mark: Variant in ship.get_meta("scorch_marks", []):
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


## Multi-stage blast: white-hot flash, rolling fireballs, shockwave, debris, then
## embers and lingering smoke. Randomized so repeated kills do not look identical.
static func blast(effect: CombatEffect, parent: Node3D, location: Vector3, size: float, destruction: bool) -> void:
	var high := SectorVisuals.effects_quality(parent) > 1
	var flash_tint: Color = FLASH_TINTS[randi() % FLASH_TINTS.size()]
	# Stage 1: flash. A blinding core and a wide soft bloom that drops away fast.
	var core := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * 1.3, Color(1.0, 0.93, 0.8), 0.16)
	core.set_instance_shader_parameter("energy", 6.0)
	# ACES and HDR glow on Forward+ spread the soft bloom much wider, so it is kept tighter there.
	var flash := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * (CINEMATIC_FLASH_SCALE if cinematic() else 3.2), flash_tint, 0.45)
	flash.set_instance_shader_parameter("energy", CINEMATIC_FLASH_ENERGY if cinematic() else 2.5)
	effect.create_tween().tween_property(flash, "scale", flash.scale * 1.8, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if high and not cinematic():
		# Compatibility has no HDR bloom to spread the flash into a warm halo, so draw one.
		var halo := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * 5.5, Color(1.0, 0.62, 0.3, 0.28), 0.5)
		halo.set_instance_shader_parameter("energy", 0.5)
		if size >= SHOCKWAVE_MIN_SIZE:
			var rim := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size * 1.5, Color(1.0, 0.72, 0.45, 0.25), 0.4)
			rim.set_instance_shader_parameter("ring", true)
			effect.create_tween().tween_property(rim, "scale", Vector3(size * 4.2, size * 4.2, 1.0), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# Stage 2: overlapping turbulent puffs burn out from white-hot to drifting smoke.
	var puffs := (6 + randi() % 3) if high else 3
	if not destruction:
		puffs = 4 if high else 2
	for index in range(puffs):
		var delay := 0.0 if index == 0 else randf_range(0.0, 0.12)
		var spread := 0.0 if index == 0 else randf_range(0.2, 0.4)
		fire_puff(effect, random_direction() * size * spread, size * randf_range(0.85, 1.25), 1.0 if index == 0 else randf_range(0.6, 0.95), delay)
	# Large hulls break up in a short chain of secondary blasts.
	if destruction and high and size > 8.0:
		for index in range(1 + randi() % 2):
			var offset := random_direction() * size * randf_range(0.35, 0.6)
			var delay := randf_range(0.14, 0.32)
			var pop := SectorVisuals.effect_mesh(effect, "glow", "glow_material", offset, Vector3(size * 1.2, size * 1.2, 1.0))
			pop.set_instance_shader_parameter("tint", flash_tint)
			pop.set_instance_shader_parameter("energy", 3.0)
			pop.set_instance_shader_parameter("opacity", 0.0)
			pop.create_tween().tween_method(func(value: float): pop.set_instance_shader_parameter("opacity", value), 1.0, 0.0, 0.3).set_delay(delay)
			fire_puff(effect, offset, size * randf_range(0.5, 0.7), 0.9, delay)
			EffectParticles.burst(parent, "blast_sparks", location + offset, Vector3.ZERO, size * 0.08, Color.WHITE, 0.5)
	# Stage 3: a heat ring sized to the fireball (about 1.4 times its radius); small
	# kills and rocket blasts skip it. High bends the scene; Low shows a soft ring.
	if size >= SHOCKWAVE_MIN_SIZE and not high:
		var ring := SectorVisuals.glow(effect, Vector3.ZERO, Vector2.ONE * size, Color(1.0, 0.78, 0.55, 0.3), 0.45)
		ring.set_instance_shader_parameter("ring", true)
		effect.create_tween().tween_property(ring, "scale", Vector3(size * 2.8, size * 2.8, 1.0), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	elif size >= SHOCKWAVE_MIN_SIZE:
		var wave := SectorVisuals.effect_mesh(effect, "glow", "shockwave_material", Vector3.ZERO, Vector3.ONE * size * 3.0)
		wave.set_instance_shader_parameter("strength", clampf(size / 10.0, 0.6, 1.0))
		wave.set_instance_shader_parameter("seed", randf())
		var waves := wave.create_tween()
		waves.tween_method(func(value: float): wave.set_instance_shader_parameter("progress", value), 0.0, 1.0, SHOCKWAVE_DURATION)
		waves.tween_callback(wave.queue_free)
	if high:
		# Anamorphic streak across the flash.
		SectorVisuals.glow(effect, Vector3.ZERO, Vector2(size * 5.0, size * 0.2), Color("ffd598"), 0.45).set_instance_shader_parameter("energy", 1.5)
		SectorVisuals.effect_light(effect, Vector3.ZERO, Color("ffa04a"), maxf(size * 6.0, 20.0), 6.0, 0.7)
		if destruction:
			SectorVisuals.debris(effect, size)
	# Stage 4: sparks, burning debris trails, embers and smoke from the pooled emitters.
	var scale := size / 8.0
	EffectParticles.burst(parent, "blast_sparks", location, Vector3.ZERO, scale * 1.4, Color.WHITE, 1.0)
	EffectParticles.burst(parent, "embers", location, Vector3.ZERO, scale * 1.2, Color.WHITE, 1.0)
	EffectParticles.burst(parent, "smoke", location, Vector3.ZERO, scale * 1.5, Color.WHITE, 1.0 if destruction else 0.5)
	if high:
		EffectParticles.burst(parent, "debris", location, Vector3.ZERO, scale * 1.5, Color.WHITE, 1.0 if destruction else 0.4)


static func fire_puff(effect: CombatEffect, offset: Vector3, scale: float, heat: float, delay: float) -> void:
	var puff := SectorVisuals.effect_mesh(effect, "glow", "fireball_material", offset, Vector3.ONE * scale)
	puff.set_instance_shader_parameter("seed", randf())
	puff.set_instance_shader_parameter("heat", heat)
	puff.set_instance_shader_parameter("progress", 0.0)
	# Every puff ends before the root's lifetime, so spent quads stop shading early.
	var lifetime := minf(randf_range(0.85, 1.05), SectorVisuals.EXPLOSION_DURATION - 0.1 - delay)
	puff.visible = delay <= 0.0
	var tween := puff.create_tween().set_parallel(true)
	if delay > 0.0:
		tween.tween_callback(puff.show).set_delay(delay)
	tween.tween_method(func(value: float): puff.set_instance_shader_parameter("progress", value), 0.0, 1.0, lifetime).set_delay(delay)
	tween.tween_property(puff, "scale", puff.scale * 2.1, lifetime).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(puff, "position", offset * 2.2, lifetime).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.chain().tween_callback(puff.queue_free)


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


## Registers the warm-up probe with BrowserWarmup's probe factories, which #178's
## Cinematic renderer adds, so desktop and browser loading passes draw every effect
## material once. Builds without that hook skip it.
static func _static_init() -> void:
	var factories: Variant = (BrowserWarmup as GDScript).get("probe_factories")
	if factories is Array and not (factories as Array).has(build_warm_probe):
		(factories as Array).append(build_warm_probe)


## An invisible probe that draws every combat-effect material and particle shader once,
## so the renderer compiles them while loading instead of stalling on the first hit or
## kill. Each part renders black, transparent or sub-millimetre. The caller adds it to
## the scene in the camera's view and frees it after it has been drawn.
static func build_warm_probe() -> Node3D:
	var probe := Node3D.new()
	probe.name = "CombatEffectsWarmup"
	var parts := {
		"glow_material": "opacity", "laser_material": "progress", "fireball_material": "progress",
		"shockwave_material": "progress", "scorch_material": "heat", "streak_material": "tint",
	}
	for surface: String in parts:
		var part := SectorVisuals.effect_mesh(probe, "glow", surface, Vector3.ZERO, Vector3.ONE)
		part.set_instance_shader_parameter(parts[surface], Color.TRANSPARENT if parts[surface] == "tint" else (0.0 if parts[surface] != "progress" else 1.0))
	for shell in ["shell_low", "shell_high"]:
		SectorVisuals.effect_mesh(probe, shell, "shield_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	# Spent shards draw black. Debris stays small but not degenerate (see the particles).
	SectorVisuals.effect_mesh(probe, "shield_shards", "shards_material", Vector3.ZERO, Vector3.ONE).set_instance_shader_parameter("progress", 1.0)
	for variant in 3:
		SectorVisuals.effect_mesh(probe, "debris_%d" % variant, "debris_material", Vector3.ZERO, Vector3.ONE * 0.02).set_instance_shader_parameter("heat", 0.0)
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


## Irregular, flat-shaded hull fragment: variant 0 is a torn plate, 1 a long shard and
## 2 a thick chunk. Side faces carry COLOR.r = 1, so the debris shader lights the torn
## edges; the broad faces stay dark metal. Built once per variant and shared.
static func hull_fragment(variant: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 + variant * 104729
	var corners: int = [6, 4, 5][variant]
	var stretch: Vector2 = [Vector2(1.0, 0.8), Vector2(1.9, 0.45), Vector2(0.85, 0.75)][variant]
	var thickness: float = [0.12, 0.1, 0.28][variant]
	var outline: Array[Vector2] = []
	for index in corners:
		var angle := TAU * (index + rng.randf_range(-0.3, 0.3)) / corners
		outline.append(Vector2(cos(angle), sin(angle)) * stretch * rng.randf_range(0.45, 0.62))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1) # Flat shading: every face catches light on its own.
	# A slight bend through the middle keeps plates from reading as flat cards.
	var bend := func(point: Vector2, side: float) -> Vector3:
		return Vector3(point.x, side * thickness * 0.5 + absf(point.x) * 0.18 * (1.0 if variant != 2 else 0.0), point.y)
	for side in [1.0, -1.0]:
		tool.set_color(Color(0.0, 0.0, 0.0))
		for index in corners:
			var a: Vector2 = outline[index]
			var b: Vector2 = outline[(index + 1) % corners]
			var points := [bend.call(Vector2.ZERO, side), bend.call(a, side), bend.call(b, side)]
			if side < 0.0:
				points.reverse()
			for point: Vector3 in points:
				tool.add_vertex(point)
	tool.set_color(Color(1.0, 0.0, 0.0))
	for index in corners:
		var a: Vector2 = outline[index]
		var b: Vector2 = outline[(index + 1) % corners]
		var top_a: Vector3 = bend.call(a, 1.0)
		var top_b: Vector3 = bend.call(b, 1.0)
		var low_a: Vector3 = bend.call(a, -1.0)
		var low_b: Vector3 = bend.call(b, -1.0)
		for point: Vector3 in [top_a, low_a, top_b, top_b, low_a, low_b]:
			tool.add_vertex(point)
	tool.generate_normals()
	return tool.commit()


## All three hull_fragment shapes in one mesh for the pooled debris particles, each
## tagged with COLOR.g = shape / 2 so the particle shader keeps one shape per particle.
static func fragment_set() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for variant in 3:
		var arrays := hull_fragment(variant).surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: Variant = arrays[Mesh.ARRAY_INDEX] # Null when the mesh is not indexed.
		var order: Array = range(vertices.size()) if indices == null else Array(indices)
		for index: int in order:
			tool.set_color(Color(colors[index].r, variant * 0.5, 0.0))
			tool.set_normal(normals[index])
			tool.add_vertex(vertices[index])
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
