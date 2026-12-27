class_name AlienMotion
extends RefCounted
## Client-only attitude and thrust of one alien, inferred from the motion it is drawn
## with. Turning, strafing and climbing lean the model; position, aim, collision and
## replicated state never see it. Lean and response follow the type's speed and size, so
## a new alien needs no tuning here: a Scout snaps over, a Siegebreaker barely stirs.

const IDLE := 0.14 # Throttle of a parked or drifting alien.
const TELEPORT_SPEED := 400.0 # Respawns and corrections reset the tracking.
const MAX_BANK := deg_to_rad(50.0)
const MAX_PITCH := deg_to_rad(16.0)
const FULL_THRUST := 22.0 # Alien steering acceleration in m/s².
const FASTEST := 38.0 # Ordinary speed in m/s at which size alone limits agility.

var agility := 1.0
var speed := 30.0
var throttle := IDLE
var bend := Vector2.ZERO
var bank := 0.0
var pitch := 0.0
var _bank_rate := 0.0
var _pitch_rate := 0.0
var _tracking := false
var _pose := Transform3D.IDENTITY
var _elapsed := 0.0
var _clock := randf() * 20.0
var _velocity := Vector3.ZERO # Local to the alien.
var _surge := 0.0
var _turn := Vector2.ZERO # Yaw to the left and pitch up, rad/s.


func _init(kind: String) -> void:
	speed = Alien.TYPES[kind]["speed"]
	var diameter := SectorVisuals.alien_diameter(kind)
	agility = clampf(speed / FASTEST, 0.0, 1.0) * sqrt(clampf(14.0 / diameter, 0.1, 1.0))


func reset() -> void:
	_tracking = false


## Follows the drawn pose and returns the lean of the model. `still` is the
## reduce-motion setting: the hull stays level while the drives keep working.
func advance(pose: Transform3D, still: bool, delta: float) -> Basis:
	if delta <= 0.0:
		return attitude()
	_elapsed += delta
	if not _tracking or pose.origin.distance_to(_pose.origin) > TELEPORT_SPEED * maxf(_elapsed, 1.0 / Engine.physics_ticks_per_second):
		_tracking = true
		_velocity = Vector3.ZERO
		_surge = 0.0
		_turn = Vector2.ZERO
		_bank_rate = 0.0
		_pitch_rate = 0.0
		bank = 0.0
		pitch = 0.0
		throttle = IDLE
		_pose = pose
		_elapsed = 0.0
	elif not pose.is_equal_approx(_pose) or _elapsed > 0.05:
		# On fast displays most frames repeat the last physics pose; measure across them.
		var frame := pose.basis.orthonormalized()
		var before := _pose.basis.orthonormalized()
		var step := before.inverse() * frame
		var settle := 1.0 - exp(-_elapsed * 9.0)
		var velocity := frame.inverse() * (pose.origin - _pose.origin) / _elapsed
		_surge = lerpf(_surge, (_velocity.z - velocity.z) * settle / _elapsed, settle)
		_velocity = _velocity.lerp(velocity, settle)
		_turn = _turn.lerp(Vector2(step.z.x, -step.z.y) / _elapsed, settle)
		_pose = pose
		_elapsed = 0.0
	_clock += delta
	drive(delta)
	lean(still, delta)
	return attitude()


func attitude() -> Basis:
	# Positive bank lowers the left wing.
	return Basis(Vector3.BACK, bank) * Basis(Vector3.RIGHT, pitch)


func drive(delta: float) -> void:
	var cruise := clampf(maxf(-_velocity.z, _velocity.length() * 0.6) / speed, 0.0, 1.0)
	var burn := clampf(_surge / FULL_THRUST, 0.0, 1.0)
	var target := clampf(IDLE + 0.58 * cruise + 0.5 * burn, 0.0, 1.0)
	var rate := lerpf(1.5, 9.0, agility) if target > throttle else lerpf(0.8, 3.5, agility)
	throttle = lerpf(throttle, target, 1.0 - exp(-delta * rate))
	# Gas keeps going where the nozzle pointed: the tail swings out of a turn.
	var swing := Vector2(-_turn.x, _turn.y) * 0.22 - Vector2(_velocity.x, _velocity.y) / maxf(speed, 1.0) * 0.12
	bend = bend.lerp(swing.limit_length(0.3), 1.0 - exp(-delta * 6.0))


func lean(still: bool, delta: float) -> void:
	var bank_goal := 0.0
	var pitch_goal := 0.0
	if not still:
		var slide := clampf(-_velocity.x / speed, -1.0, 1.0)
		var climb := clampf(_velocity.y / speed, -1.0, 1.0)
		bank_goal = clampf(_turn.x * 0.75 + slide * 0.7, -1.0, 1.0) * MAX_BANK * agility
		pitch_goal = clampf(_turn.y * 0.5 + climb * 0.5 - _surge / FULL_THRUST * 0.35, -1.0, 1.0) * MAX_PITCH * agility
		# Nothing that hovers holds perfectly still.
		bank_goal += sin(_clock * 0.9) * 0.022 * agility
		pitch_goal += sin(_clock * 0.63 + 1.3) * 0.016 * agility
	# A slightly underdamped spring gives the hull weight: it rolls in late and settles.
	var stiffness := lerpf(0.9, 6.5, agility)
	var remaining := minf(delta, 0.25)
	while remaining > 0.0:
		var step := minf(remaining, 1.0 / 60.0)
		_bank_rate += ((bank_goal - bank) * stiffness * stiffness - _bank_rate * 1.7 * stiffness) * step
		_pitch_rate += ((pitch_goal - pitch) * stiffness * stiffness - _pitch_rate * 1.7 * stiffness) * step
		bank += _bank_rate * step
		pitch += _pitch_rate * step
		remaining -= step
