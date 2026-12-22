class_name EffectParticles
extends Node3D
## Pooled one-shot GPU particle bursts for combat presentation. Each sector that
## renders gets one pool; bursts reuse its emitters, so steady fighting allocates no
## particle nodes, buffers or materials. Dedicated servers never create one.
## Frequent hit bursts and long-lived destruction bursts use separate slots, so rapid
## fire can never cut off a kill's lingering embers, debris or smoke.

const SPARK_SHADER := preload("res://shaders/combat_spark.gdshader")
const SMOKE_SHADER := preload("res://shaders/combat_smoke.gdshader")
const DEBRIS_SHADER := preload("res://shaders/debris_particle.gdshader")
const POOL_NAME := "EffectParticles"
# Kind: look it shares ("look"), emitters in the pool, particles per burst at High, lifetime.
# Hit kinds serve lasers and hull hits; blast kinds serve explosions and rockets only.
const KINDS := {
	"sparks": {"look": "sparks", "emitters": 12, "amount": 28, "lifetime": 0.55},
	"hit_embers": {"look": "embers", "emitters": 4, "amount": 40, "lifetime": 2.2},
	"hit_debris": {"look": "debris", "emitters": 4, "amount": 10, "lifetime": 1.8},
	"shards": {"look": "shards", "emitters": 4, "amount": 36, "lifetime": 0.8},
	"blast_sparks": {"look": "sparks", "emitters": 6, "amount": 28, "lifetime": 0.55},
	"embers": {"look": "embers", "emitters": 6, "amount": 40, "lifetime": 2.2},
	"debris": {"look": "debris", "emitters": 6, "amount": 18, "lifetime": 2.6},
	"smoke": {"look": "smoke", "emitters": 6, "amount": 20, "lifetime": 3.4},
	# Burning trails of wreck sections. These run until halt(), see stream().
	"wake": {"look": "wake", "emitters": 10, "amount": 44, "lifetime": 1.5},
}
const LOW_RATIO: float = 0.4
const STREAMING: int = 1 << 60 # Start time of a running stream: never finished.

static var _process_materials: Dictionary[String, ParticleProcessMaterial] = {}
static var _draw_meshes: Dictionary[String, Mesh] = {}

var emitters: Dictionary[String, Array] = {}
var next_index: Dictionary[String, int] = {}
var started: Dictionary[String, PackedInt64Array] = {} # Burst start, msec, per slot.


## The pool for this sector, created on first use. Returns null when effects are off
## or the sector is a dedicated server.
static func pool(context: Node) -> EffectParticles:
	var sector := SectorVisuals.sector_of(context)
	if sector == null or sector.dedicated_server or SectorVisuals.effects_quality(sector) == 0:
		return null
	var existing := sector.get_node_or_null(POOL_NAME) as EffectParticles
	if existing != null:
		return existing
	var created := EffectParticles.new()
	created.name = POOL_NAME
	sector.add_child(created)
	return created


## Emits one burst. `direction` orients the spray (zero for omnidirectional), `size`
## scales speed, spread distance and particle size together.
static func burst(context: Node, kind: String, location: Vector3, direction: Vector3, size: float, tint: Color = Color.WHITE, ratio: float = 1.0) -> GPUParticles3D:
	var particles := pool(context)
	if particles == null:
		return null
	return particles.emit(kind, location, direction, size, tint, ratio * (LOW_RATIO if SectorVisuals.effects_quality(context) == 1 else 1.0))


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	for kind: String in KINDS:
		var list: Array[GPUParticles3D] = []
		for index in range(int(KINDS[kind]["emitters"])):
			list.append(_emitter(kind))
		emitters[kind] = list
		next_index[kind] = 0
		var starts := PackedInt64Array()
		starts.resize(list.size())
		starts.fill(-1000000)
		started[kind] = starts


func emit(kind: String, location: Vector3, direction: Vector3, size: float, tint: Color, ratio: float) -> GPUParticles3D:
	var list: Array = emitters[kind]
	var index := slot(kind)
	next_index[kind] = (index + 1) % list.size()
	started[kind][index] = Time.get_ticks_msec()
	var emitter := list[index] as GPUParticles3D
	var up := direction.normalized() if direction.length_squared() > 0.0001 else Vector3.UP
	var side := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var right := up.cross(side).normalized()
	var basis := Basis(right, up, right.cross(up)).scaled(Vector3.ONE * maxf(size, 0.05))
	emitter.global_transform = Transform3D(basis, location)
	emitter.amount_ratio = clampf(ratio, 0.05, 1.0)
	emitter.set_instance_shader_parameter("tint", tint)
	if not KINDS[kind]["look"] in ["smoke", "wake"]:
		emitter.set_instance_shader_parameter("size_scale", maxf(size, 0.05))
	emitter.restart()
	return emitter


## Starts a continuous emitter that the caller moves along. Null when all are in use:
## a missing trail is less visible than one cut off halfway.
static func stream(context: Node, kind: String, location: Vector3, size: float) -> GPUParticles3D:
	var particles := pool(context)
	if particles == null:
		return null
	var index := particles.slot(kind)
	if particles.started[kind][index] > Time.get_ticks_msec() - int(float(KINDS[kind]["lifetime"]) * 1000.0):
		return null
	particles.next_index[kind] = (index + 1) % int(KINDS[kind]["emitters"])
	particles.started[kind][index] = STREAMING
	var emitter := particles.emitters[kind][index] as GPUParticles3D
	emitter.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), location)
	emitter.one_shot = false
	emitter.set_meta("slot", index)
	emitter.set_meta("kind", kind)
	emitter.restart()
	return emitter


## Stops a stream; its last particles finish before the slot is used again.
static func halt(emitter: GPUParticles3D) -> void:
	if not is_instance_valid(emitter) or not emitter.has_meta("slot"):
		return
	emitter.emitting = false
	var particles := emitter.get_parent() as EffectParticles
	if particles != null:
		particles.started[emitter.get_meta("kind")][emitter.get_meta("slot")] = Time.get_ticks_msec()


## A finished slot when one exists (searching from the oldest), otherwise the oldest.
func slot(kind: String) -> int:
	var count: int = emitters[kind].size()
	var first: int = next_index[kind]
	var finished_before := Time.get_ticks_msec() - int(float(KINDS[kind]["lifetime"]) * 1000.0)
	var starts := started[kind]
	var oldest := first
	for offset in range(count):
		var index := (first + offset) % count
		if starts[index] <= finished_before:
			return index
		if starts[index] < starts[oldest]:
			oldest = index
	return oldest


func _emitter(kind: String) -> GPUParticles3D:
	var emitter := configured(kind)
	emitter.name = kind.capitalize() + str(get_child_count())
	add_child(emitter)
	return emitter


## A pool emitter for `kind`, not yet in the tree. CombatVfx's warm-up probe draws
## these too: Compatibility compiles a separate shader variant for particles drawn
## in world or local space, so a probe emitter set up differently left the pool's
## variants (lit by an effect light, for one) to compile mid-fight.
static func configured(kind: String) -> GPUParticles3D:
	var emitter := GPUParticles3D.new()
	emitter.amount = int(KINDS[kind]["amount"])
	emitter.lifetime = float(KINDS[kind]["lifetime"])
	emitter.one_shot = true
	emitter.emitting = false
	var look: String = KINDS[kind]["look"]
	emitter.explosiveness = 0.0 if look == "wake" else (0.75 if look == "smoke" else 0.92)
	emitter.randomness = 0.6
	emitter.local_coords = false
	# A fixed step: with a variable step, Compatibility (and so the browser build) drops
	# every particle of a long burst after about half a second, so explosions lost their
	# lingering embers, debris trails and smoke there. Interpolation keeps motion smooth.
	emitter.fixed_fps = 60
	emitter.interpolate = true
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.visibility_aabb = AABB(-Vector3.ONE * 40.0, Vector3.ONE * 80.0)
	emitter.process_material = process_material(look)
	emitter.draw_pass_1 = draw_mesh(look)
	return emitter


static func process_material(kind: String) -> ParticleProcessMaterial:
	if _process_materials.has(kind):
		return _process_materials[kind]
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.gravity = Vector3.ZERO
	process.direction = Vector3.UP
	var ramp := Gradient.new()
	var scale := Curve.new()
	scale.max_value = 2.0
	match kind:
		"sparks":
			process.emission_sphere_radius = 0.15
			process.spread = 34.0
			process.lifetime_randomness = 0.45
			process.initial_velocity_min = 6.0
			process.initial_velocity_max = 19.0
			process.damping_min = 10.0
			process.damping_max = 22.0
			process.scale_min = 0.45
			process.scale_max = 1.2
			process.particle_flag_align_y = true
			ramp.set_color(0, Color(1.0, 0.95, 0.8, 1.0))
			ramp.add_point(0.35, Color(1.0, 0.62, 0.22, 1.0))
			ramp.set_color(ramp.get_point_count() - 1, Color(0.9, 0.18, 0.02, 0.0))
			scale.add_point(Vector2(0, 1))
			scale.add_point(Vector2(1, 0.25))
		"shards":
			process.emission_sphere_radius = 0.4
			process.spread = 180.0
			process.initial_velocity_min = 5.0
			process.initial_velocity_max = 16.0
			process.damping_min = 4.0
			process.damping_max = 10.0
			process.scale_min = 0.5
			process.scale_max = 1.1
			process.particle_flag_align_y = true
			ramp.set_color(0, Color(0.85, 0.97, 1.0, 1.0))
			ramp.add_point(0.4, Color(0.35, 0.75, 1.0, 0.8))
			ramp.set_color(ramp.get_point_count() - 1, Color(0.1, 0.3, 1.0, 0.0))
			scale.add_point(Vector2(0, 1))
			scale.add_point(Vector2(1, 0.4))
		"embers":
			process.emission_sphere_radius = 0.35
			process.spread = 180.0
			process.initial_velocity_min = 0.8
			process.initial_velocity_max = 5.5
			process.damping_min = 0.8
			process.damping_max = 2.5
			process.scale_min = 0.12
			process.scale_max = 0.3
			# Round dots need no velocity alignment. Damping brings embers to a stop, and
			# aligning to a zero velocity collapses them on Compatibility (OpenGL).
			process.particle_flag_align_y = false
			ramp.set_color(0, Color(1.0, 0.9, 0.6, 1.0))
			ramp.add_point(0.25, Color(1.0, 0.55, 0.15, 1.0))
			ramp.add_point(0.7, Color(0.8, 0.2, 0.03, 0.7))
			ramp.set_color(ramp.get_point_count() - 1, Color(0.4, 0.05, 0.0, 0.0))
			scale.add_point(Vector2(0, 1))
			scale.add_point(Vector2(1, 0.5))
		"debris":
			# Charred hull chunks tumble out and drift; debris_particle.gdshader spins them
			# and cools their glowing torn edges.
			process.emission_sphere_radius = 0.3
			process.spread = 180.0
			process.initial_velocity_min = 3.0
			process.initial_velocity_max = 10.0
			process.damping_min = 0.4
			process.damping_max = 1.4
			process.scale_min = 0.35
			process.scale_max = 0.9
			process.particle_flag_align_y = false
			ramp.set_color(0, Color.WHITE)
			ramp.set_color(ramp.get_point_count() - 1, Color.WHITE)
			# Full size until late, then a quick shrink so chunks leave without popping.
			scale.add_point(Vector2(0, 1))
			scale.add_point(Vector2(0.82, 1))
			scale.add_point(Vector2(1, 0))
		"smoke":
			# Red carries heat to the smoke shader; alpha is opacity. Puffs billow out fast,
			# then hang and slowly spread while they thin.
			process.emission_sphere_radius = 0.6
			process.spread = 180.0
			process.initial_velocity_min = 0.6
			process.initial_velocity_max = 2.8
			process.damping_min = 0.3
			process.damping_max = 0.8
			process.scale_min = 0.55
			process.scale_max = 1.0
			process.angle_min = -180.0
			process.angle_max = 180.0
			process.angular_velocity_min = -18.0
			process.angular_velocity_max = 18.0
			ramp.set_color(0, Color(1.0, 0.0, 0.0, 0.0))
			ramp.add_point(0.03, Color(0.9, 0.0, 0.0, 0.8))
			ramp.add_point(0.12, Color(0.12, 0.0, 0.0, 0.8))
			ramp.add_point(0.22, Color(0.0, 0.0, 0.0, 0.72))
			ramp.add_point(0.5, Color(0.0, 0.0, 0.0, 0.55))
			ramp.set_color(ramp.get_point_count() - 1, Color(0.0, 0.0, 0.0, 0.0))
			scale.add_point(Vector2(0, 0.7))
			scale.add_point(Vector2(0.25, 1.45))
			scale.add_point(Vector2(1, 2.1))
		"wake":
			# Fire at the torn edge, then smoke left hanging along the flight path.
			process.emission_sphere_radius = 0.35
			process.spread = 180.0
			process.initial_velocity_min = 0.1
			process.initial_velocity_max = 0.9
			process.damping_min = 0.3
			process.damping_max = 0.8
			process.scale_min = 0.5
			process.scale_max = 0.9
			process.angle_min = -180.0
			process.angle_max = 180.0
			process.angular_velocity_min = -30.0
			process.angular_velocity_max = 30.0
			ramp.set_color(0, Color(1.0, 0.0, 0.0, 0.0))
			ramp.add_point(0.04, Color(1.0, 0.0, 0.0, 0.85))
			ramp.add_point(0.16, Color(0.75, 0.0, 0.0, 0.75))
			ramp.add_point(0.34, Color(0.0, 0.0, 0.0, 0.5))
			ramp.set_color(ramp.get_point_count() - 1, Color(0.0, 0.0, 0.0, 0.0))
			scale.add_point(Vector2(0, 0.45))
			scale.add_point(Vector2(0.3, 1.0))
			scale.add_point(Vector2(1, 1.9))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture
	var scale_texture := CurveTexture.new()
	scale_texture.curve = scale
	process.scale_curve = scale_texture
	_process_materials[kind] = process
	return process


static func draw_mesh(kind: String) -> Mesh:
	if _draw_meshes.has(kind):
		return _draw_meshes[kind]
	if kind == "wake":
		return draw_mesh("smoke")
	var surface := ShaderMaterial.new()
	if kind == "debris":
		# Real tumbling hull chunks, not glowing streaks that read as laser bolts.
		var fragments := DestructionVfx.fragment_set()
		surface.shader = DEBRIS_SHADER
		CombatVfx.tune_material("debris_look", surface)
		fragments.surface_set_material(0, surface)
		_draw_meshes[kind] = fragments
		return fragments
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	if kind == "smoke":
		surface.shader = SMOKE_SHADER
		CombatVfx.tune_material("smoke_look", surface)
		quad.size = Vector2.ONE * 3.4
	else:
		surface.shader = SPARK_SHADER
		surface.render_priority = 1
		var shape: Vector2 = {"sparks": Vector2(0.11, 1.0), "shards": Vector2(0.14, 0.9), "embers": Vector2(1.0, 1.5)}[kind]
		surface.set_shader_parameter("streak_width", shape.x)
		surface.set_shader_parameter("streak_length", shape.y)
		surface.set_shader_parameter("round_shape", kind == "embers")
		surface.set_shader_parameter("spark", kind == "sparks")
		surface.set_shader_parameter("energy", 2.5 if kind == "sparks" else 3.0)
		CombatVfx.tune_material("spark_look", surface)
	quad.material = surface
	_draw_meshes[kind] = quad
	return quad
