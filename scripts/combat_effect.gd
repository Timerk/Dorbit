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
var pilot_model: WeakRef
var contact: Node3D
var contact_offset: Vector3
var on_hull: bool
var beam: MeshInstance3D
var muzzle_model: WeakRef
var muzzle_offset: Vector3
var steady: bool = false
var age: float = 0.0
var lifetime: float = 0.0
## A laser beam, as opposed to the other transient feedback.
var laser := false
## An alien's fitted shield and the wave around it, which turn and lean with the hull.
var shells: Array[MeshInstance3D] = []
var shell_scale := 1.0
## Destruction blasts: the blast size, and the wreck a later death
## snapshot may still confirm with the ship's hull and motion.
var diameter := 0.0
var pending_breakup: ShipWreck
## Per-instance shader parameters animated on the steady clock:
## [instance, parameter, from, to, start, duration, ease_in].
var tracks: Array[Array] = []


## Rebuild the span from the two rendered endpoints.
func aim_beam(endpoint: Vector3) -> void:
	var span := endpoint - global_position
	var length := span.length()
	beam.visible = length > 0.001
	if not beam.visible:
		return
	beam.position = span * 0.5
	beam.quaternion = Quaternion(Vector3.UP, span / length)
	beam.scale.y = length
	beam.set_instance_shader_parameter("beam_length", length)


## Hull hits stick to the same point through turns. The spherical shield
## follows the model centre but retains the incoming world direction.
func follow_pilot(pilot: Pilot, offset: Vector3, hull: bool) -> void:
	follow = weakref(pilot)
	pilot_model = weakref(pilot.model)
	on_hull = hull
	contact_offset = pilot.model.global_basis.inverse() * offset if hull else offset
	if beam != null or hull:
		contact = Node3D.new()
		add_child(contact)
		contact.global_position = pilot.model.global_position + offset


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
	if muzzle_model != null:
		var source := muzzle_model.get_ref() as Node3D
		if is_instance_valid(source) and source.is_visible_in_tree():
			global_position = source.to_global(muzzle_offset)
			aim_beam(contact.global_position)
		else:
			muzzle_model = null
	if follow == null:
		if not steady:
			set_process(false)
		return
	var ship := follow.get_ref() as SpaceShip
	var tracking := ship != null and ship.alive and ship.is_visible_in_tree() and not ship.is_queued_for_deletion()
	var model: Node3D
	if tracking and pilot_model != null:
		model = pilot_model.get_ref() as Node3D
		tracking = model != null and model == ship.model and model.is_visible_in_tree() and not model.is_queued_for_deletion()
	if not tracking:
		# Finish at the last visible pose, even if a rescue or model swap follows.
		follow = null
		if not steady:
			set_process(false)
		return
	if beam == null:
		global_position = model.global_position if model != null else ship.global_position
	for shell in shells:
		shell.basis = SectorVisuals.shield_basis(ship as Alien) * Basis.from_scale(Vector3.ONE * shell_scale)
	if is_instance_valid(contact):
		if model != null:
			contact.global_position = model.to_global(contact_offset) if on_hull else model.global_position + contact_offset
		else:
			contact.global_position = ship.global_position + contact_offset
		if beam != null:
			aim_beam(contact.global_position)
