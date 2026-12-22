class_name RocketEffect
extends Node3D
## Cosmetic homing only: never deals damage or infers a hit from collision.

var sector: Sector
var target: WeakRef
var encounter: int
var event_id: String
var speed: float
var bend: Vector3
var age: float = 0.0
var trail: MeshInstance3D
var engine: MeshInstance3D
var smoke: GPUParticles3D

static var _smoke_process: ParticleProcessMaterial
# Every rocket shares its body and nose; a launcher salvo used to build new
# meshes and materials for each one.
static var _body_mesh: BoxMesh
static var _body_surface: StandardMaterial3D
static var _nose_mesh: CylinderMesh
static var _nose_surface: StandardMaterial3D


static func shared_parts() -> void:
	if _body_mesh != null:
		return
	_body_mesh = BoxMesh.new()
	_body_mesh.size = Vector3(0.28, 0.28, 1.5)
	_body_surface = SectorVisuals.material(Color("d9dee5"))
	_nose_mesh = CylinderMesh.new()
	_nose_mesh.top_radius = 0.0
	_nose_mesh.bottom_radius = 0.20
	_nose_mesh.height = 0.65
	_nose_mesh.radial_segments = 6
	_nose_surface = SectorVisuals.material(Color("f4c778"))


static func spawn(parent: Sector, event: Dictionary) -> void:
	if event["count"] > 1 and event.has("id") and parent.audio != null and parent.audio.combat != null:
		parent.audio.combat.track_salvo(event["id"])
	# One ignition per volley, even when visual effects are off or at capacity.
	if event["index"] == 0:
		var local_shot := parent.audio != null and parent.audio.matches_launch(event["origin"], event["count"])
		SectorVisuals.sound(parent, "rocket", event["origin"], {"salvo": event["count"] > 1, "pilot": local_shot})
	if SectorVisuals.effects_quality(parent) == 0:
		return
	var limit := 32 if SectorVisuals.effects_quality(parent) == 1 else SectorVisuals.EFFECT_LIMIT
	if parent.get_tree().get_node_count_in_group("transient_feedback") >= limit:
		return
	var enemy: Alien = parent.aliens.get(event["target"])
	if not is_instance_valid(enemy) or enemy.life != event["life"]:
		return
	var effect := RocketEffect.new()
	effect.sector = parent
	effect.target = weakref(enemy)
	effect.encounter = event["life"]
	effect.event_id = event["id"]
	effect.speed = Ammunition.ROCKETS[event["kind"]]["speed"]
	var angle := TAU * float(event["index"]) / float(event["count"])
	effect.bend = Vector3(cos(angle), sin(angle), 0) * (18.0 if event["count"] > 1 else 0.0)
	parent.add_child(effect)
	effect.global_position = event["origin"]
	# A short flight can resolve before the first rendered frame.
	effect.face_target(enemy.global_position + effect.bend)
	effect.add_to_group("transient_feedback")
	effect.add_to_group("rocket_feedback")
	shared_parts()
	SectorVisuals.mesh(effect, _body_mesh, Vector3.ZERO, _body_surface)
	SectorVisuals.mesh(effect, _nose_mesh, Vector3(0, 0, -1.0), _nose_surface).rotation.x = -PI / 2
	# Bright engine, a hot ion streak and a smoke trail left in world space.
	effect.engine = SectorVisuals.effect_mesh(effect, "glow", "glow_material", Vector3(0, 0, 0.95), Vector3(2.2, 2.2, 1.0))
	effect.engine.set_instance_shader_parameter("tint", Color("ffb36a"))
	effect.engine.set_instance_shader_parameter("star", true)
	effect.engine.set_instance_shader_parameter("energy", 3.5)
	effect.trail = SectorVisuals.effect_mesh(effect, "glow", "glow_material", Vector3(0, 0, 3.4), Vector3(0.55, 5.0, 1.0))
	effect.trail.rotation.x = PI / 2
	effect.trail.set_instance_shader_parameter("beam", true)
	effect.trail.set_instance_shader_parameter("tint", Color("ff8a4a"))
	effect.trail.set_instance_shader_parameter("energy", 2.0)
	effect.smoke = RocketEffect.smoke_trail()
	if SectorVisuals.effects_quality(parent) == 1:
		effect.smoke.amount_ratio = EffectParticles.LOW_RATIO
	effect.add_child(effect.smoke)
	effect.smoke.position = Vector3(0, 0, 1.0)


static func resolve(parent: Sector, id: String, location: Vector3, hit: bool) -> void:
	var salvo := parent.audio != null and parent.audio.combat != null and parent.audio.combat.take_salvo(id)
	SectorVisuals.sound(parent, "rocket_hit" if hit else "rocket_miss", location, {"salvo": salvo})
	var rocket: RocketEffect
	for node: Node in parent.get_tree().get_nodes_in_group("rocket_feedback"):
		if node is RocketEffect and node.sector == parent and node.event_id == id:
			rocket = node
			break
	CombatVfx.rocket_blast(parent, location, hit, rocket)
	if rocket != null:
		rocket.retire()


## A continuous smoke emitter sharing the pooled smoke look. It stays in world space
## and is handed to the sector when the rocket ends, so the trail dissipates naturally.
static func smoke_trail() -> GPUParticles3D:
	if _smoke_process == null:
		_smoke_process = EffectParticles.process_material("smoke").duplicate() as ParticleProcessMaterial
		_smoke_process.direction = Vector3(0, 0, 1)
		_smoke_process.spread = 12.0
		_smoke_process.initial_velocity_min = 0.5
		_smoke_process.initial_velocity_max = 1.5
		_smoke_process.scale_min = 0.18
		_smoke_process.scale_max = 0.32
		_smoke_process.emission_sphere_radius = 0.1
	var particles := GPUParticles3D.new()
	particles.amount = 48
	particles.lifetime = 1.4
	particles.local_coords = false
	particles.process_material = _smoke_process
	particles.draw_pass_1 = EffectParticles.draw_mesh("smoke")
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(-Vector3.ONE * 60.0, Vector3.ONE * 120.0)
	return particles


## Ends the rocket. Its smoke trail detaches and frees itself once the last puff fades.
func retire() -> void:
	if is_instance_valid(smoke) and is_instance_valid(sector) and is_inside_tree():
		var held := smoke.global_transform
		remove_child(smoke)
		sector.add_child(smoke)
		smoke.global_transform = held
		smoke.emitting = false
		smoke.add_to_group("rocket_trails") # Effect resets free detached trails too.
		smoke.create_tween().tween_callback(smoke.queue_free).set_delay(smoke.lifetime + 0.1)
		smoke = null
	queue_free()


func _process(delta: float) -> void:
	age += delta
	var enemy := target.get_ref() as Alien
	if not is_instance_valid(enemy) or not enemy.available() or enemy.life != encounter or age > RocketWeapons.MAX_FLIGHT_TIME + 1:
		retire()
		return
	var destination := enemy.global_position + bend * maxf(0.0, 1.0 - age * 1.5)
	if face_target(destination):
		global_position = global_position.move_toward(destination, speed * delta)
	trail.scale.y = 5.0 * (0.85 + sin(age * 50) * 0.15)
	engine.set_instance_shader_parameter("opacity", 0.8 + sin(age * 73.0) * 0.2)


func face_target(destination: Vector3) -> bool:
	var offset := destination - global_position
	if offset.length_squared() <= 0.01:
		return false
	look_at(destination, Vector3.RIGHT if absf(offset.normalized().dot(Vector3.UP)) > 0.98 else Vector3.UP)
	return true
