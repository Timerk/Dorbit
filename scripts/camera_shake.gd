class_name CameraShake
extends Node
## Presentation-only chase camera shake and impulse. It offsets the lens
## (h_offset/v_offset) and rolls slightly; the ship, its aim and the simulation never
## move. High effects use full strength, Low half, Off none, scaled by the player's
## camera shake setting. Amplitudes stay small so sustained fights remain comfortable.

const NODE_NAME := "CameraShake"
const MAX_OFFSET: float = 0.22 # Metres of lens offset at full trauma.
const MAX_ROLL: float = 0.012 # Radians (about 0.7 degrees).
const MAX_KICK: float = 0.35
const DECAY: float = 1.8 # Trauma lost per second.
const KICK_DECAY: float = 10.0

var camera: Camera3D
var trauma: float = 0.0
var kick := Vector2.ZERO
var clock: float = 0.0


## Adds trauma to the local pilot's camera. With a world `location`, strength falls
## off over `reach` metres; `push` is a world-space direction that briefly kicks the lens.
static func add(context: Node, amount: float, location: Variant = null, reach: float = 120.0, push: Vector3 = Vector3.ZERO) -> void:
	var sector := SectorVisuals.sector_of(context)
	if sector == null or sector.dedicated_server or not is_instance_valid(sector.player):
		return
	var quality := SectorVisuals.effects_quality(sector)
	var pilot := sector.player
	if quality == 0 or not pilot.render_enabled or not is_instance_valid(pilot.camera):
		return
	var strength := amount * (1.0 if quality > 1 else 0.5) * sector.settings.accessibility.shake
	if location is Vector3:
		var distance := pilot.camera.global_position.distance_to(location)
		strength *= clampf(1.0 - distance / maxf(reach, 1.0), 0.0, 1.0)
	if strength <= 0.001:
		return
	var shake := pilot.camera.get_node_or_null(NODE_NAME) as CameraShake
	if shake == null:
		shake = CameraShake.new()
		shake.name = NODE_NAME
		shake.camera = pilot.camera
		pilot.camera.add_child(shake)
	shake.trauma = minf(1.0, shake.trauma + strength)
	if push.length_squared() > 0.0001:
		var local := pilot.camera.global_basis.inverse() * push.normalized()
		shake.kick += Vector2(local.x, local.y).limit_length(1.0) * minf(strength, 1.0) * MAX_KICK
		shake.kick = shake.kick.limit_length(MAX_KICK)
	shake.set_process(true)


## Returns the lens to rest immediately.
func settle() -> void:
	trauma = 0.0
	kick = Vector2.ZERO
	if is_instance_valid(camera):
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		camera.rotation.z = 0.0
	set_process(false)


func _process(delta: float) -> void:
	if not is_instance_valid(camera):
		return
	clock += delta
	trauma = maxf(0.0, trauma - DECAY * delta)
	kick = kick.lerp(Vector2.ZERO, 1.0 - exp(-KICK_DECAY * delta))
	var shake := trauma * trauma
	# Layered sines give smooth, non-repeating motion without allocating a noise resource.
	var x := sin(clock * 23.0) * 0.6 + sin(clock * 37.0 + 1.7) * 0.4
	var y := sin(clock * 29.0 + 0.6) * 0.6 + sin(clock * 41.0 + 2.9) * 0.4
	var r := sin(clock * 17.0 + 4.1)
	camera.h_offset = x * shake * MAX_OFFSET + kick.x
	camera.v_offset = y * shake * MAX_OFFSET + kick.y
	camera.rotation.z = r * shake * MAX_ROLL
	if trauma <= 0.0 and kick.length_squared() < 0.00001:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		camera.rotation.z = 0.0
		kick = Vector2.ZERO
		set_process(false)
