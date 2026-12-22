class_name WingmanBrain
extends RefCounted
## Wingman decisions shared by the playtest bot (tools/flight_bot.gd) and the
## offline AI wingman (scripts/offline_wingman.gd): escort a leader, attack the
## aliens near it and defend itself. It only chooses; the caller presses the
## returned actions and fires through the ship's own flight and combat code.

# Formation: off the leader's right wing and slightly behind it.
const WING_OFFSET := Vector3(45.0, 0.0, 30.0)
# Engagement band: close in beyond the outer distance, back off inside the inner
# one, and circle the target in between. Both sit inside the starter laser range.
const ENGAGE_OUTER := 230.0
const ENGAGE_INNER := 120.0
const ACTIONS := ["forward", "backward", "strafe_left", "strafe_right", "boost"]

## How far from its leader the wingman looks for aliens.
var engage_radius: float = 400.0
## Formation offset in the leader's frame; see wing_position().
var wing_offset := WING_OFFSET
## Beyond this distance from its wing position the wingman boosts to catch up.
var boost_distance: float = 150.0
## When true, the wingman eases off as it nears its wing position instead of
## arriving at full thrust, so it does not overshoot a slot ahead of the leader.
## The playtest bot keeps its original full-thrust approach.
var arrive: bool = false
var leader: Pilot
var leader_last := Vector3.ZERO
var leader_speed: float = 0.0
## The alien chosen on the last think(); null while escorting or alone.
var enemy: Alien


## Drops the chosen leader, its motion history and the target, as when the
## leader leaves the game.
func forget() -> void:
	leader = null
	leader_last = Vector3.ZERO
	leader_speed = 0.0
	enemy = null


## One decision for `ship`. Steers through `ship.pending_look`, as the mouse
## would, and returns the movement actions to hold this frame. `current` is the
## ship's present target. Without a leader it returns an empty list and leaves
## `leader` null, so the caller chooses what to do alone.
func think(ship: Pilot, ships: Array, aliens: Array, delta: float, current: Alien) -> Array:
	if not is_instance_valid(leader):
		# A leader that left the game is freed; typed calls reject freed objects.
		forget()
	var next := choose_leader(ship, ships, leader)
	if next != leader:
		leader = next
		if leader != null:
			leader_last = leader.position
			leader_speed = 0.0
	if leader == null:
		enemy = null
		return []
	# Remote ships are interpolated, so estimate the leader's speed from positions.
	if delta > 0.0:
		leader_speed = lerpf(leader_speed, leader.position.distance_to(leader_last) / delta, 1.0 - exp(-delta * 4.0))
	leader_last = leader.position
	enemy = choose_enemy(leader.position, aliens, engage_radius, current)
	if enemy == null:
		# Defend itself against an alien that followed it away from the leader.
		enemy = choose_enemy(ship.position, aliens, ship.laser_range)
	if enemy == null:
		if arrive:
			return approach(ship, leader, leader_speed, wing_offset, boost_distance)
		return follow(ship, leader, leader_speed, wing_offset, boost_distance)
	return attack(ship, enemy)


## The nearest launched, living pilot on the ship's map. The current leader is
## kept while it stays eligible, so the wingman does not switch between pilots.
static func choose_leader(player: Pilot, ships: Array, current: Pilot) -> Pilot:
	if eligible_leader(player, current):
		return current
	var nearest: Pilot = null
	for ship: Variant in ships:
		if eligible_leader(player, ship) and (nearest == null or player.position.distance_squared_to(ship.position) < player.position.distance_squared_to(nearest.position)):
			nearest = ship
	return nearest


static func eligible_leader(player: Pilot, ship: Variant) -> bool:
	return is_instance_valid(ship) and ship is Pilot and ship != player and ship.alive \
		and ship.map_id == player.map_id and not ship.get_meta("docked", false)


## The available alien nearest the leader, within the given radius of it. The
## current target is kept until it dies, returns or strays a quarter beyond the
## radius, so the wingman finishes one alien instead of switching as they move.
static func choose_enemy(around: Vector3, aliens: Array, radius: float, current: Alien = null) -> Alien:
	if available_enemy(current) and around.distance_to(current.position) <= radius * 1.25:
		return current
	var nearest: Alien = null
	var best := radius * radius
	for candidate: Variant in aliens:
		if not available_enemy(candidate):
			continue
		var distance: float = around.distance_squared_to(candidate.position)
		if distance <= best:
			nearest = candidate
			best = distance
	return nearest


static func available_enemy(candidate: Variant) -> bool:
	return is_instance_valid(candidate) and candidate is Alien and candidate.alive and candidate.available() \
		and not candidate.get_meta("barrier", false) # The assault's command ship, while its drones shield it.


## Where the wingman holds formation: by default off the leader's right wing, a
## little behind. `offset` is in the leader's frame, with forward along -Z.
static func wing_position(leader_position: Vector3, leader_yaw: float, offset: Vector3 = WING_OFFSET) -> Vector3:
	return leader_position + offset.rotated(Vector3.UP, leader_yaw)


## Flies to the wing position, then turns with the leader and keeps pace with it.
static func follow(ship: Pilot, ahead: Pilot, ahead_speed: float, formation: Vector3 = WING_OFFSET, boost_beyond: float = 150.0) -> Array:
	var offset := wing_position(ahead.position, ahead.rotation.y, formation) - ship.position
	var distance := offset.length()
	if distance > 60.0:
		face(ship, offset)
		return ["forward", "boost"] if distance > boost_beyond else ["forward"]
	face_yaw(ship, ahead.rotation.y)
	ship.pending_look.y = -ship.rotation.x
	if ahead_speed > 3.0 and ship.velocity.length() < ahead_speed + 4.0:
		return ["forward"]
	return []


## Like follow(), but the approach speed falls toward the leader's as the
## wingman nears its slot: thrust only while slower than the closing speed it
## wants, otherwise let flight assist brake.
static func approach(ship: Pilot, ahead: Pilot, ahead_speed: float, formation: Vector3, boost_beyond: float) -> Array:
	var offset := wing_position(ahead.position, ahead.rotation.y, formation) - ship.position
	var distance := offset.length()
	if distance <= 60.0:
		return follow(ship, ahead, ahead_speed, formation, boost_beyond)
	face(ship, offset)
	var wanted := ahead_speed + (distance - 20.0) * 0.5
	var speed := ship.velocity.length()
	if speed >= wanted:
		return []
	return ["forward", "boost"] if distance > boost_beyond and wanted > ship.cruise_speed else ["forward"]


## Faces the target and closes in, backs off or circles it, as a player keeping
## it in range would.
static func attack(ship: Pilot, target: Alien) -> Array:
	var offset := target.position - ship.position
	var distance := offset.length()
	face(ship, offset)
	if distance > ENGAGE_OUTER:
		return ["forward", "boost"] if distance > ENGAGE_OUTER * 2.0 else ["forward"]
	if distance < ENGAGE_INNER:
		return ["backward"]
	return ["strafe_right"]


## Turns the view toward a world-space offset, as the mouse would.
static func face(ship: Pilot, offset: Vector3) -> void:
	# Forward is -Z: yaw θ faces (-sin θ, 0, -cos θ).
	face_yaw(ship, atan2(-offset.x, -offset.z))
	var pitch := atan2(offset.y, Vector2(offset.x, offset.z).length())
	ship.pending_look.y = clampf(pitch, -1.2, 1.2) - ship.rotation.x


static func face_yaw(ship: Pilot, yaw: float) -> void:
	ship.pending_look.x = clampf(wrapf(yaw - ship.rotation.y, -PI, PI), -1.0, 1.0)


## The movement vector a player's keys would give for these actions, matching
## Pilot.read_movement(): strafe on X, forward along -Z.
static func movement(actions: Array) -> Vector3:
	var result := Vector3.ZERO
	if "strafe_left" in actions:
		result.x -= 1.0
	if "strafe_right" in actions:
		result.x += 1.0
	if "forward" in actions:
		result.z -= 1.0
	if "backward" in actions:
		result.z += 1.0
	return result.limit_length()
