class_name DestructionVfx
extends RefCounted
## Ship destruction: when each blast happens, how it looks, and the reconciliation of a
## reliable destruction cue with a later death snapshot. ShipWreck moves the pieces and
## HullFracture cuts them from the ship's own model. Cosmetic like the rest of
## CombatVfx, which keeps the shot, hit, shield and rocket effects.

const WRECK_TOLERANCE: float = 0.01
const SHOCKWAVE_DURATION: float = 0.58
const FLASH_TINTS: Array[Color] = [Color("ffc46e"), Color("ffd59a"), Color("ffb35a")]
const CHIP_SHAPES := ["fin", "wedge", "keel"]
const HOOK_WIDTH := 0.645 # The Scout's wingspan as a share of its diagonal.


## The loft's +Y is the painted face and +Z points down the blade.
## Mount on the port side, facing out of the Scout's -Z nose.
static func scout_mount(reach: float) -> Transform3D:
	var width := float(Alien.VISUAL_DIAMETERS["Scout"]) * HOOK_WIDTH
	var face := Basis(Vector3.LEFT, Vector3.FORWARD, Vector3.DOWN)
	return Transform3D(face.scaled(Vector3.ONE * width * lerpf(0.33, 0.46, reach)), Vector3(-0.32, 0.09, -0.23) * width)


static func explosion(parent: Node3D, location: Vector3, diameter: float, victim: SpaceShip = null) -> void:
	SectorVisuals.sound(parent, "destruction", location, {
		"diameter": diameter, "kind": victim.kind if victim is Alien else "",
		"pilot": victim != null and parent is Sector and victim == parent.player,
	})
	# The root times the loot. The wreck beside it takes as long as it needs.
	var effect := SectorVisuals.feedback_root(parent, location, SectorVisuals.EXPLOSION_DURATION, SectorVisuals.DESTRUCTION_LIMIT)
	if effect == null:
		return
	effect.add_to_group("destruction_feedback")
	var size := maxf(diameter, 1.0)
	effect.diameter = size
	var sector := SectorVisuals.sector_of(parent)
	var reduced := sector != null and sector.settings.reduce_motion
	var wreck := ShipWreck.spawn(parent, location, size, SectorVisuals.effects_quality(parent), reduced)
	if victim == null:
		effect.pending_breakup = wreck
	else:
		confirm(wreck, victim, victim.vfx.drift if victim.vfx.has_drift else victim.velocity)
	match wreck.scale_class:
		ShipWreck.Scale.FIGHTER: fighter_kill(wreck)
		ShipWreck.Scale.HEAVY: heavy_kill(wreck)
		_: boss_kill(wreck)
	wreck.advance(0.0)


## Hand a dead ship's hull and last motion to its wreck.
static func confirm(wreck: ShipWreck, victim: SpaceShip, speed: Vector3) -> void:
	var hit := Vector3.ZERO
	var rocket := false
	# Replicated contact and death messages don't identify the killing
	# shot. A lost or late laser must never promote an earlier rocket.
	if victim.simulation_authority and not victim.alive and CombatVfx.recent_contact(victim):
		rocket = victim.vfx.rocket_hit
		hit = victim.vfx.hit_direction
	var hull := victim.vfx.hull if victim.vfx.hull != null else HullFracture.of(victim)
	wreck.adopt(hull, inherited_motion(speed, wreck.span, hit, wreck.reduced), hit, rocket)


## What the wreck keeps of the ship's flight, plus the push of the final shot.
static func inherited_motion(speed: Vector3, size: float, hit: Vector3 = Vector3.ZERO, reduced: bool = false) -> Vector3:
	var drift := (speed * 0.55).limit_length(size * 1.1) - hit * minf(size * 0.38, 9.0)
	return drift * 0.35 if reduced else drift


## Capture the last visible pose and motion before a lethal snapshot moves the ship.
## If the reliable cue arrived first, its fire is already burning around this hull.
static func snapshot_death(ship: SpaceShip, point: Vector3, buffer: SnapshotBuffer) -> void:
	var speed := ship.velocity
	if buffer != null and buffer.samples.size() >= 2:
		speed = buffer.slope(buffer.samples.size() - 1) * ServerClock.TICK_RATE
	ship.vfx.capture_drift(speed)
	if SectorVisuals.effects_quality(ship) > 0:
		ship.vfx.hull = HullFracture.of(ship)
	var size := SectorVisuals.destruction_size(ship)
	var pending: CombatEffect
	for effect: CombatEffect in ship.get_tree().get_nodes_in_group("destruction_feedback"):
		if effect.get_parent() != ship.get_parent() or effect.is_queued_for_deletion() or effect.pending_breakup == null:
			continue
		if point.distance_to(effect.global_position) <= WRECK_TOLERANCE and is_equal_approx(size, effect.diameter):
			if pending != null:
				return
			pending = effect
	if pending != null:
		if is_instance_valid(pending.pending_breakup):
			confirm(pending.pending_breakup, ship, speed)
		pending.pending_breakup = null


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


## A cue can precede its victim. A unique catalog diameter still gives the
## sound its faction timbre.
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


# --- Choreography -------------------------------------------------------------------

## Fast and sharp: the hull is gone within a frame or two of the last hit, then one or
## two of the pieces cook off on their way out.
static func fighter_kill(wreck: ShipWreck) -> void:
	var rng := wreck.rng
	wreck.break_time = 0.05
	wreck.end_time = rng.randf_range(2.6, 3.3)
	wreck.schedule(0.0, func() -> void:
		flash(wreck, wreck.origin, wreck.span * 1.5, 1.0, 0.11)
		wreck.light(wreck.origin, 7.0, maxf(wreck.span * 6.0, 24.0), 0.75))
	wreck.schedule(wreck.break_time, func() -> void: main_blast(wreck, 0.78, 3, 1.0))
	wreck.schedule(rng.randf_range(0.2, 0.38), func() -> void: wreck.cook_off(true, rng.randf_range(0.26, 0.36)))
	if rng.randf() < 0.65:
		wreck.schedule(rng.randf_range(0.5, 0.85), func() -> void: wreck.cook_off(rng.randf() < 0.5, rng.randf_range(0.18, 0.27)))


## Internal detonations walk through the hull faster and faster until it lets go.
static func heavy_kill(wreck: ShipWreck) -> void:
	var rng := wreck.rng
	var bulk := inverse_lerp(16.0, ShipWreck.BOSS_SIZE, wreck.span)
	wreck.break_time = lerpf(0.34, 0.95, bulk) * rng.randf_range(0.88, 1.15)
	wreck.end_time = wreck.break_time + lerpf(3.4, 5.0, bulk)
	var pops := roundi(lerpf(3.0, 6.0, bulk)) if wreck.quality > 1 else 2
	run_of_pops(wreck, pops, wreck.break_time * 0.9, lerpf(0.21, 0.14, bulk))
	wreck.schedule(wreck.break_time, func() -> void: main_blast(wreck, 0.60, 4, 1.0))
	var late := 2 + rng.randi_range(0, 1) + roundi(bulk) if wreck.quality > 1 else 1
	for index in late:
		var time := wreck.break_time + lerpf(0.28, 1.7 + bulk, (index + rng.randf()) / late)
		wreck.schedule(time, func() -> void: wreck.cook_off(index < 2, rng.randf_range(0.13, 0.2)))


## A set piece in three parts: explosions run the length of the ship, the core fails,
## and the sections drift apart while fires still find fuel in them.
static func boss_kill(wreck: ShipWreck) -> void:
	var rng := wreck.rng
	wreck.break_time = rng.randf_range(2.5, 3.0)
	wreck.end_time = wreck.break_time + rng.randf_range(7.0, 8.0)
	run_of_pops(wreck, 18 if wreck.quality > 1 else 6, wreck.break_time * 0.9, 0.125)
	# A breath of rising light before the core goes.
	wreck.schedule(wreck.break_time - 0.38, func() -> void: core_failing(wreck, 0.38))
	wreck.schedule(wreck.break_time, func() -> void: main_blast(wreck, 0.52, 6, 1.0))
	wreck.schedule(wreck.break_time + 0.3, func() -> void: ring(wreck, wreck.origin, wreck.span * 2.2, 0.5, 1.1))
	var late := 7 if wreck.quality > 1 else 3
	for index in late:
		var time := wreck.break_time + lerpf(0.5, 4.6, (index + rng.randf()) / late)
		wreck.schedule(time, func() -> void: wreck.cook_off(index % 2 == 0, rng.randf_range(0.10, 0.17)))


## Explosions along the hull, closer together towards the end.
static func run_of_pops(wreck: ShipWreck, count: int, duration: float, strength: float) -> void:
	var rng := wreck.rng
	var end := 1.0 if rng.randf() < 0.5 else -1.0
	for index in count:
		var part := index / maxf(count - 1.0, 1.0)
		var time := duration * pow(part, 0.72) + (rng.randf_range(0.0, 0.05) if index > 0 else 0.0)
		var along := end * lerpf(1.0, -0.9, fposmod(part * 1.7, 1.0)) + rng.randf_range(-0.25, 0.25)
		var size := strength * rng.randf_range(0.75, 1.15) * lerpf(0.8, 1.25, part)
		wreck.schedule(time, func() -> void:
			wreck.pop(wreck.spot(along), size)
			if not wreck.reduced:
				CameraShake.add(wreck, clampf(wreck.span * size * 0.02, 0.05, 0.3), wreck.origin, 80.0 + wreck.span * 6.0))


## The moment the hull lets go: flash, pressure ring, one body of fire and the lobes
## that burst out of it along the pieces, sparks, embers and scraps.
static func main_blast(wreck: ShipWreck, girth: float, lobes: int, heat: float) -> void:
	var at := wreck.origin
	var span := wreck.span
	var high := wreck.quality > 1
	girth *= wreck.presence()
	wreck.release()
	flash(wreck, at, span * 1.8, lerpf(0.8, 0.4, smoothstep(10.0, 40.0, span)), 0.13)
	if span >= CombatVfx.SHOCKWAVE_MIN_SIZE:
		ring(wreck, at, span * lerpf(4.4, 2.6, smoothstep(12.0, 60.0, span)), clampf(span / 10.0, 0.6, 1.0) * 0.32,
			SHOCKWAVE_DURATION * lerpf(1.0, 2.0, smoothstep(20.0, 80.0, span)))
	var pace := lerpf(1.0, 2.7, smoothstep(8.0, 90.0, span))
	wreck.fire(at, span * girth, 1.9 * pace, 1.25 * heat, 0.36)
	for index in lobes if high else 1:
		var out := wreck.random_axis()
		if index < wreck.sections.size():
			var toward := wreck.sections[index].position - at
			if toward.length_squared() > 0.01:
				out = (toward.normalized() + wreck.random_axis() * 0.35).normalized()
		var radius := span * girth * wreck.rng.randf_range(0.48, 0.72)
		wreck.fire(at + out * span * girth * 0.5, radius, 1.5 * pace * wreck.rng.randf_range(0.85, 1.2), 1.15 * heat, 0.42,
			out * span * wreck.rng.randf_range(0.7, 1.3) / pace, out * wreck.rng.randf_range(0.3, 0.9))
	wreck.light(at, 8.0, maxf(span * 5.0, 26.0), 0.9 * pace)
	var scale := span / 8.0
	var side := -wreck.hit if not wreck.hit.is_zero_approx() else wreck.random_axis()
	spray(wreck, at, side, span * 0.34, 0.6 if wreck.reduced else 1.0)
	spray(wreck, at, -side + wreck.random_axis(), span * 0.34, 0.6 if wreck.reduced else 1.0)
	var embers := EffectParticles.burst(wreck, "embers", at, Vector3.ZERO, minf(scale * 1.6, 8.0), Color.WHITE, 1.0)
	if embers != null:
		embers.set_instance_shader_parameter("size_scale", clampf(scale, 0.9, 2.4))
	if high and not wreck.reduced:
		EffectParticles.burst(wreck, "debris", at, Vector3.ZERO, minf(scale * 1.3, 5.0), Color.WHITE, 1.0)
	if not wreck.reduced:
		CameraShake.add(wreck, clampf(span / 14.0, 0.25, 0.85), at, 90.0 + span * 8.0)


static func core_failing(wreck: ShipWreck, duration: float) -> void:
	var core := SectorVisuals.glow(wreck, wreck.to_local(wreck.origin), Vector2.ONE * wreck.span * 0.5, Color("ffdcb0"), duration)
	core.set_instance_shader_parameter("star", true)
	var swell := core.create_tween()
	var strength := 1.5 if wreck.reduced else 5.0
	swell.tween_method(func(t: float) -> void:
		core.set_instance_shader_parameter("energy", strength * t * t)
		core.scale = Vector3.ONE * wreck.span * lerpf(1.3, 0.35, t), 0.0, 1.0, duration)
	swell.tween_callback(core.queue_free)


# --- Building blocks ----------------------------------------------------------------

## A white core inside a warm halo. Both are gone before the eye settles on them.
static func flash(parent: Node3D, at: Vector3, size: float, strength: float, duration: float) -> void:
	var calm := parent is ShipWreck and (parent as ShipWreck).reduced
	var point := parent.to_local(at)
	var core := SectorVisuals.glow(parent, point, Vector2.ONE * size * 0.5, Color(1.0, 0.93, 0.8), duration * 0.8)
	core.set_instance_shader_parameter("energy", strength * (2.0 if calm else 6.0))
	core.create_tween().tween_callback(core.queue_free).set_delay(duration * 0.8)
	var halo := SectorVisuals.glow(parent, point, Vector2.ONE * size * (0.85 if CombatVfx.cinematic() else 1.1),
		FLASH_TINTS[randi() % FLASH_TINTS.size()], duration * 1.6)
	halo.set_instance_shader_parameter("energy", strength * (0.4 if calm else 0.9))
	halo.create_tween().tween_callback(halo.queue_free).set_delay(duration * 1.6)


## High bends the scene behind an expanding front; Low and reduced motion fade a ring.
static func ring(wreck: ShipWreck, at: Vector3, size: float, strength: float, duration: float) -> void:
	if wreck.quality < 2 or wreck.reduced:
		var soft := SectorVisuals.glow(wreck, wreck.to_local(at), Vector2.ONE * size * 0.25, Color(1.0, 0.82, 0.66, 0.10), duration)
		soft.set_instance_shader_parameter("ring", true)
		var grow := soft.create_tween()
		grow.tween_property(soft, "scale", Vector3(size * 0.7, size * 0.7, 1.0), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		grow.tween_callback(soft.queue_free)
		return
	var wave := SectorVisuals.effect_mesh(wreck, "glow", "shockwave_material", wreck.to_local(at), Vector3.ONE * size)
	wave.set_instance_shader_parameter("strength", strength)
	wave.set_instance_shader_parameter("seed", randf())
	var waves := wave.create_tween()
	waves.tween_method(func(value: float) -> void: wave.set_instance_shader_parameter("progress", value), 0.0, 1.0, duration)
	waves.tween_callback(wave.queue_free)


## One ray-marched ball of fire that cools into smoke. `fuel` is the share of its life
## that burns. `vent` points along a jet; its length squeezes the ball around it.
static func gas(parent: Node3D, at: Vector3, radius: float, life: float, heat: float, fuel: float, quality: int, sun: Vector3, vent: Vector3 = Vector3.ZERO, smoke: float = 1.0) -> MeshInstance3D:
	var ball := SectorVisuals.effect_mesh(parent, "glow", "volume_material", Vector3.ZERO, Vector3.ONE * radius)
	ball.global_position = at
	ball.extra_cull_margin = radius * 2.0
	ball.set_instance_shader_parameter("seed", randf())
	ball.set_instance_shader_parameter("heat", heat)
	ball.set_instance_shader_parameter("fuel", fuel)
	ball.set_instance_shader_parameter("smoke", smoke)
	ball.set_instance_shader_parameter("jet", vent)
	ball.set_instance_shader_parameter("sun", sun)
	ball.set_instance_shader_parameter("samples", 7 if quality < 2 else (14 if CombatVfx.cinematic() else 10))
	ball.set_instance_shader_parameter("progress", 0.0)
	var burn := ball.create_tween()
	burn.tween_method(func(t: float) -> void: ball.set_instance_shader_parameter("progress", t), 0.0, 1.0, life)
	burn.tween_callback(ball.queue_free)
	return ball


## Tiling cauliflower noise for the gas, generated once on a worker thread.
static func billow_noise() -> NoiseTexture3D:
	var noise := FastNoiseLite.new()
	noise.seed = 306
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	noise.frequency = 0.0275
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.45
	var texture := NoiseTexture3D.new()
	texture.width = 128
	texture.height = 128
	texture.depth = 128
	texture.seamless = true
	texture.invert = true
	texture.noise = noise
	return texture


## Sparks sized for the lens: subpixel streaks would vanish at combat range.
static func spray(context: Node3D, at: Vector3, direction: Vector3, reach: float, ratio: float) -> void:
	var sparks := EffectParticles.burst(context, "blast_sparks", at, direction, reach, CombatVfx.HULL_FLASH, ratio)
	if sparks == null:
		return
	var camera := context.get_viewport().get_camera_3d()
	var distance := camera.global_position.distance_to(at) if camera != null else 0.0
	sparks.set_instance_shader_parameter("size_scale", maxf(minf(reach, 3.0), distance * 0.03))


## Detonation without a ship, for rockets. `effect` owns everything it draws.
static func blast(effect: CombatEffect, parent: Node3D, location: Vector3, size: float, normal: Vector3 = Vector3.ZERO) -> void:
	var quality := SectorVisuals.effects_quality(parent)
	var sun := sunlight(parent)
	flash(effect, location, size * 2.0, 0.8, 0.12)
	gas(effect, location, size * 0.8, 0.85, 1.2, 0.5, quality, sun)
	if quality > 1:
		for index in 2:
			var out := (CombatVfx.random_direction() + normal * 0.6).normalized()
			gas(effect, location + out * size * 0.45, size * randf_range(0.4, 0.55), randf_range(0.6, 0.8), 1.1, 0.5, quality, sun, out * 0.5)
		SectorVisuals.effect_light(effect, Vector3.ZERO, Color("ffa04a"), maxf(size * 6.0, 20.0), 6.0, 0.7)
	var scale := size / 8.0
	EffectParticles.burst(parent, "blast_sparks", location, normal, scale * 1.65, CombatVfx.HULL_FLASH, 1.0)
	EffectParticles.burst(parent, "embers", location, Vector3.ZERO, scale * 1.2, Color.WHITE, 1.0)
	EffectParticles.burst(parent, "smoke", location, Vector3.ZERO, scale * 1.5, Color.WHITE, 0.5)
	if quality > 1:
		EffectParticles.burst(parent, "debris", location, Vector3.ZERO, scale * 1.5, Color.WHITE, 0.4)


## Direction towards the sector's sun, which shades the smoke.
static func sunlight(context: Node) -> Vector3:
	var sector := SectorVisuals.sector_of(context)
	var star := sector.get_node_or_null("Sun") as DirectionalLight3D if sector != null else null
	return star.global_basis.z.normalized() if star != null else Vector3(0.42, 0.53, 0.74)


# --- Shared metal shapes ------------------------------------------------------------

## X spans one unit from torn root to tip. The XZ outlines wind around
## the origin so even a swept leading edge can use a flat-shaded fan.
const FRAGMENTS := {
	"fin": {"depth": 0.055, "outline": [
		Vector2(-0.50, -0.18), Vector2(0.17, -0.16), Vector2(0.50, -0.04),
		Vector2(0.14, 0.17), Vector2(-0.34, 0.24), Vector2(-0.26, 0.02)]},
	"wedge": {"depth": 0.09, "outline": [
		Vector2(-0.50, -0.21), Vector2(-0.12, -0.34), Vector2(0.50, 0.07),
		Vector2(0.09, 0.30), Vector2(-0.23, 0.24), Vector2(-0.40, 0.31),
		Vector2(-0.31, -0.04)]},
	"keel": {"depth": 0.17, "outline": [
		Vector2(-0.50, -0.23), Vector2(0.47, -0.30), Vector2(0.50, 0.05),
		Vector2(0.23, 0.08), Vector2(0.16, 0.33), Vector2(-0.25, 0.34),
		Vector2(-0.40, 0.13), Vector2(-0.29, -0.02)]},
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
}


static func hull_fragment(shape: String) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	if shape == "scout_hook":
		append_wing(tool, WING_SECTIONS["sweep"])
		append_wing(tool, WING_SECTIONS["sickle"])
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
	# V measures distance from the joint.
	var top: float = rows[0].x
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
