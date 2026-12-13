class_name CombatEffect
extends Node3D
## Bounded presentation lifetime, independent of the ship's visibility and combat state.
##
## A steady effect runs on its own clock that advances at most MAX_STEP per frame, so a
## frame hitch cannot skip it. Compatibility compiles a shader on its first draw and
## can stall one frame for longer than a laser lives; on a wall clock that beam would
## end before the next frame was drawn.

const MAX_STEP: float = 1.0 / 15.0

var follow: WeakRef
var steady: bool = false
var age: float = 0.0
var lifetime: float = 0.0
## Per-instance shader parameters animated on the steady clock:
## [instance, parameter, from, to, start, duration, ease_in].
var tracks: Array[Array] = []


## Animates `parameter` on `instance` from `from` to `to` over `duration` seconds of the
## steady clock, starting `start` seconds in. `ease_in` matches SectorVisuals.glow's fade.
func track(instance: GeometryInstance3D, parameter: StringName, from: float, to: float, start: float, duration: float, ease_in: bool = false) -> void:
	tracks.append([instance, parameter, from, to, start, duration, ease_in])
	instance.set_instance_shader_parameter(parameter, from)


func _process(delta: float) -> void:
	if steady:
		age += minf(delta, MAX_STEP)
		for entry in tracks:
			var instance := entry[0] as GeometryInstance3D
			var amount := clampf((age - float(entry[4])) / maxf(float(entry[5]), 0.001), 0.0, 1.0)
			if entry[6]:
				amount *= amount
			instance.set_instance_shader_parameter(entry[1], lerpf(entry[2], entry[3], amount))
		if age >= lifetime:
			queue_free()
	if follow == null:
		if not steady:
			set_process(false)
		return
	var ship := follow.get_ref() as SpaceShip
	if is_instance_valid(ship) and ship.alive and ship.is_visible_in_tree():
		global_position = ship.global_position
	else:
		# Leave the last hit visible at the death location when the ship is hidden or freed.
		follow = null
		if not steady:
			set_process(false)
