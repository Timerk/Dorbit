class_name ShipVfxState
extends RefCounted
## What CombatVfx remembers about one ship between effects: the last confirmed
## contact, the motion and Scout hook pose a wreck inherits, and the molten
## marks on its hull. Presentation only; nothing here affects simulation.

## No contact: far enough in the past that recent_contact() is false.
const NO_CONTACT := -1000

## Time.get_ticks_msec() of the last confirmed contact.
var hit_msec := NO_CONTACT
## The incoming surface direction of that contact, or zero when unknown.
var hit_direction := Vector3.ZERO
var rocket_hit := false
## Pilots: the contact direction in the hit model's own basis, since a health
## snapshot may arrive after the pilot has turned. Only that model uses it.
var hull_hit_direction := Vector3.ZERO
var hull_hit_model := 0
## The last live motion a breakup inherits, when a death captured it.
var has_drift := false
var drift := Vector3.ZERO
## A Scout's last visible hook pose, when a death captured it.
var has_hook_pose := false
var hook_pose := Transform3D.IDENTITY
## Molten marks on one surface (the pilot's model or the alien itself), the
## tween cooling each one and the mark recycled next. A new model starts empty:
## the marks were its children.
var scorch_surface := 0
var scorch_marks: Array[MeshInstance3D] = []
var scorch_cooling: Array[Tween] = []
var scorch_next := 0


func record_contact(direction: Vector3, rocket: bool) -> void:
	hit_direction = direction
	hit_msec = Time.get_ticks_msec()
	rocket_hit = rocket


func forget_contact() -> void:
	hit_msec = NO_CONTACT


func capture_drift(velocity: Vector3) -> void:
	has_drift = true
	drift = velocity


func capture_hook_pose(pose: Transform3D) -> void:
	has_hook_pose = true
	hook_pose = pose


## The marks on surface, starting a fresh set when the surface changed.
func marks_on(surface: Node3D) -> Array[MeshInstance3D]:
	if surface.get_instance_id() != scorch_surface:
		scorch_surface = surface.get_instance_id()
		scorch_marks = []
		scorch_cooling = []
		scorch_next = 0
	return scorch_marks


## Rescue, respawn and effect resets: forget the contact and wreck motion.
## Molten marks stay attached for the caller to hide.
func clear() -> void:
	hit_direction = Vector3.ZERO
	hit_msec = NO_CONTACT
	rocket_hit = false
	has_drift = false
	drift = Vector3.ZERO
	has_hook_pose = false
	hook_pose = Transform3D.IDENTITY
