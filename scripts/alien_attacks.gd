extends RefCounted
## One alien's telegraphed attack on the authority: a wind-up that tracks the
## pilot, a lock that commits to a direction, then travelling bolts or a charge.
## Nothing re-aims after the lock, so a course change or an evasive burst avoids
## it and solid cover stops it. Lasers pause from the wind-up to the recovery.
##
## `reported` carries every stage to the presentation; see AttackWarning.
## Clients draw attacks from those events and never decide a hit.

signal reported(event: Dictionary, target: Pilot)

enum { IDLE, WIND_UP, LOCKED, CHARGING, RECOVERING }

const LANCE := "lance"
const FAN := "fan"
const CHARGE := "charge"
## Seconds between the committed aim and the launch.
const LOCK := 0.4
const RECOVERY := 0.6
## Metres an attack flies on past the point where it expects to meet the pilot.
const OVERRUN := 70.0
## An attack begun within reach follows a pilot backing away this much farther.
const FOLLOW := 120.0
## Seconds a pilot's present change of speed is expected to continue.
const SURGE := 0.5
## Seconds a charge that struck solid cover leaves its ship stunned.
const STUN := 2.5
const FIRST_DELAY := 1.5
## A pilot sitting beyond an alien's lasers draws its long weapon this much sooner.
const LONG_RANGE_HASTE := 2.0
## Until someone damages this alien, its weapon readies at this rate: traffic
## passing a guard meets its lasers, seldom its heaviest shot.
const UNPROVOKED := 0.25
## Bolts leave room between neighbours, so slipping through a fan is possible.
const FAN_SPREAD := 0.12
## Bosses use their long guns only against pilots outside the reach of their phases.
const KINDS := {
	"Scout": {"attack": CHARGE, "damage": 10.0, "wind_up": 0.9, "speed": 195.0, "reach": 300.0, "radius": 7.0, "cooldown": 6.0},
	"Sentinel": {"attack": LANCE, "damage": 5.0, "wind_up": 1.0, "speed": 340.0, "reach": 345.0, "radius": 7.0, "cooldown": 5.5},
	"Heavy": {"attack": FAN, "damage": 5.0, "wind_up": 1.2, "speed": 250.0, "reach": 345.0, "radius": 8.0, "cooldown": 6.0, "bolts": 3},
	"Skirmisher": {"attack": CHARGE, "damage": 8.0, "wind_up": 0.8, "speed": 200.0, "reach": 300.0, "radius": 8.0, "cooldown": 6.0},
	"Raider": {"attack": LANCE, "damage": 3.5, "wind_up": 0.9, "speed": 340.0, "reach": 345.0, "radius": 7.0, "cooldown": 6.0, "shots": 2},
	"Marauder": {"attack": CHARGE, "damage": 6.0, "wind_up": 1.0, "speed": 215.0, "reach": 320.0, "radius": 11.0, "cooldown": 6.5},
	"Warden": {"attack": FAN, "damage": 5.0, "wind_up": 1.1, "speed": 270.0, "reach": 345.0, "radius": 8.0, "cooldown": 6.0, "bolts": 3},
	"Ravager": {"attack": CHARGE, "damage": 6.0, "wind_up": 0.9, "speed": 225.0, "reach": 320.0, "radius": 14.0, "cooldown": 6.0},
	"Overlord": {"attack": FAN, "damage": 4.5, "wind_up": 1.1, "speed": 280.0, "reach": 350.0, "radius": 8.0, "cooldown": 5.5, "bolts": 5},
	"Mothership": {"attack": LANCE, "damage": 4.0, "wind_up": 1.1, "speed": 340.0, "reach": 360.0, "radius": 9.0, "cooldown": 6.0, "shots": 2, "long_only": true},
	"Harbinger": {"attack": LANCE, "damage": 4.0, "wind_up": 1.1, "speed": 340.0, "reach": 360.0, "radius": 9.0, "cooldown": 6.0, "shots": 2, "long_only": true},
	"Spireguard": {"attack": LANCE, "damage": 5.0, "wind_up": 1.0, "speed": 340.0, "reach": 345.0, "radius": 7.0, "cooldown": 6.0},
	"Husk": {"attack": CHARGE, "damage": 6.0, "wind_up": 0.8, "speed": 200.0, "reach": 320.0, "radius": 8.0, "cooldown": 6.0},
	"Bulwark": {"attack": FAN, "damage": 5.0, "wind_up": 1.2, "speed": 250.0, "reach": 345.0, "radius": 8.0, "cooldown": 6.0, "bolts": 3},
	"Siegebreaker": {"attack": FAN, "damage": 4.5, "wind_up": 1.4, "speed": 260.0, "reach": 370.0, "radius": 10.0, "cooldown": 6.0, "bolts": 5, "long_only": true},
	"Wisp": {"attack": CHARGE, "damage": 6.0, "wind_up": 0.8, "speed": 210.0, "reach": 320.0, "radius": 8.0, "cooldown": 6.0},
	"Veilcaster": {"attack": LANCE, "damage": 3.0, "wind_up": 1.0, "speed": 340.0, "reach": 350.0, "radius": 8.0, "cooldown": 6.0, "shots": 2},
	"Ascendant": {"attack": LANCE, "damage": 4.0, "wind_up": 1.1, "speed": 350.0, "reach": 370.0, "radius": 9.0, "cooldown": 6.0, "shots": 3, "long_only": true},
}

var state := IDLE
var clock := 0.0
var cooldown := FIRST_DELAY
var shots_left := 0
var sequence := 0
var target: WeakRef
var aim := Vector3.ZERO
## Smoothed change of the pilot's course while winding up; see lead().
var course := Vector3.ZERO
var bend := Vector3.ZERO
## Committed directions, origin and range of the current attack.
var directions: Array[Vector3] = []
var origin := Vector3.ZERO
var travel := 0.0
var struck := false
## Bolts in flight: {attack, index, position, direction, left, victims}.
var bolts: Array[Dictionary] = []


static func info(kind: String) -> Dictionary:
	return KINDS.get(kind, {})


## Lasers wait while an attack is in progress and until its recovery ends.
func busy() -> bool:
	return state != IDLE


## The ship holds still to aim, so its committed line stays where it was shown.
func aiming() -> bool:
	return state in [WIND_UP, LOCKED]


func charging() -> bool:
	return state == CHARGING


## Winding up or locked on `pilot`: other attackers hold theirs until it launches.
func threatens(pilot: Pilot) -> bool:
	return aiming() and target != null and target.get_ref() == pilot


## Losing the pilot drops an attack that has not launched. Bolts keep flying.
func idle(ship: Alien, delta: float) -> void:
	if not bolts.is_empty():
		fly_bolts(ship, delta)
	if state in [IDLE, RECOVERING]:
		return
	if aiming():
		report(ship, {"stage": "cancel"})
	finish(ship, RECOVERY)


func tick(ship: Alien, pilot: Pilot, delta: float) -> void:
	if not bolts.is_empty():
		fly_bolts(ship, delta)
	var data: Dictionary = KINDS.get(ship.kind, {})
	if data.is_empty():
		return
	clock += delta
	match state:
		IDLE:
			# A dispatched interceptor's grace period also holds this weapon.
			if ship.shot_cooldown > ship.laser_interval:
				return
			var distance := ship.position.distance_to(pilot.position)
			var pace := LONG_RANGE_HASTE if distance > ship.laser_range else 1.0
			cooldown -= delta * (pace if is_instance_valid(ship.last_attacker) else UNPROVOKED)
			if cooldown <= 0.0 and not begin(ship, pilot, data, distance):
				cooldown = 0.25
		WIND_UP:
			# A nearer pilot never inherits a wind-up aimed at someone else.
			var marked := target.get_ref() as Pilot
			if marked not in pilots(ship):
				idle(ship, 0.0)
				return
			if delta > 0.0:
				bend = bend.lerp(((marked.velocity - course) / delta).limit_length(45.0), 1.0 - exp(-delta / 0.2))
				course = marked.velocity
			aim = lead(ship, marked, data)
			if clock >= wind_up(data):
				commit(ship, marked, data)
		LOCKED:
			if clock >= LOCK:
				launch(ship, data)
		CHARGING:
			charge(ship, data, delta)
		RECOVERING:
			if clock >= 0.0:
				state = IDLE


## Follow-up shots of a volley only need a short second aim.
func wind_up(data: Dictionary) -> float:
	return float(data["wind_up"]) if shots_left == int(data.get("shots", 1)) else 0.45


func begin(ship: Alien, pilot: Pilot, data: Dictionary, distance: float) -> bool:
	if distance > float(data["reach"]) - 15.0 or distance < 25.0 or ship.tactics.sidestep > 0.0:
		return false
	if data.get("long_only", false) and distance <= ship.laser_range:
		return false
	var line := (pilot.position - ship.position) / distance
	if -ship.basis.z.dot(line) < 0.7:
		return false
	if data["attack"] == CHARGE and room(ship, line) < 45.0:
		return false
	var sector := ship.get_parent() as Sector
	if sector != null:
		# One wind-up per pilot at a time keeps every warning readable.
		for other: Alien in sector.map_rosters.get(ship.map_id, {}).values():
			if other != ship and other.alive and other.attack.threatens(pilot):
				return false
	if blocked(ship, ship.position, pilot.position):
		return false
	target = weakref(pilot)
	shots_left = data.get("shots", 1)
	wind(ship, data)
	return true


func wind(ship: Alien, data: Dictionary) -> void:
	state = WIND_UP
	clock = 0.0
	bend = Vector3.ZERO
	course = (target.get_ref() as Pilot).velocity
	sequence += 1
	report(ship, {"stage": "wind", "time": wind_up(data)})


## Aim where the attack and the pilot meet if the pilot holds this course,
## including a steady circle. Any change after the lock spoils the prediction.
func lead(ship: Alien, pilot: Pilot, data: Dictionary) -> Vector3:
	return (meeting(ship, pilot, data) - ship.position).normalized()


func meeting(ship: Alien, pilot: Pilot, data: Dictionary) -> Vector3:
	var point := pilot.position
	# The flight time depends on the meeting point; a few rounds settle both.
	for step in 6:
		point = pilot.position + drift(pilot, LOCK + minf(ship.position.distance_to(point), float(data["reach"]) + FOLLOW) / float(data["speed"]))
	return point


## How far the pilot travels in `time` on its present course: a turn continues
## as an arc, and a change of speed carries on briefly within the ship's limits.
func drift(pilot: Pilot, time: float) -> Vector3:
	var top := pilot.boost_speed if pilot.boosting else pilot.cruise_speed
	var heading := pilot.velocity.limit_length(top)
	var speed := heading.length()
	if speed < 12.0:
		return (heading + bend * SURGE).limit_length(top) * time
	var along := heading / speed
	var turn := bend.slide(along)
	var pace := clampf(speed + bend.dot(along) * SURGE, -top, top)
	var rate := turn.length() / speed
	var angle := rate * time
	if angle < 0.05:
		return along * pace * time
	angle = minf(angle, PI * 0.5)
	return (along * sin(angle) + turn.normalized() * (1.0 - cos(angle))) * pace * time / angle


func commit(ship: Alien, pilot: Pilot, data: Dictionary) -> void:
	state = LOCKED
	clock = 0.0
	struck = false
	aim = lead(ship, pilot, data)
	origin = ship.position
	var span := minf(ship.position.distance_to(meeting(ship, pilot, data)) + OVERRUN, float(data["reach"]) + FOLLOW)
	travel = maxf(span, float(data["reach"]))
	directions = [aim]
	match data["attack"]:
		CHARGE:
			travel = minf(room(ship, aim), span)
		FAN:
			# Spread along the horizon, so climbing or diving clears every bolt.
			var across := aim.cross(Vector3.UP if absf(aim.y) < 0.97 else Vector3.RIGHT).normalized()
			directions.clear()
			var count: int = data["bolts"]
			for index in count:
				directions.append(aim.rotated(across.cross(aim).normalized(), (index - (count - 1) * 0.5) * FAN_SPREAD))
	report(ship, {"stage": "lock", "origin": origin, "directions": PackedVector3Array(directions), "travel": travel})


func launch(ship: Alien, data: Dictionary) -> void:
	clock = 0.0
	shots_left -= 1
	if data["attack"] == CHARGE:
		state = CHARGING
		origin = ship.position
		# Slip past hulls instead of shoving them. Rocks still stop it.
		ship.collision_mask = 1
		return
	var victims: Array[Pilot] = [] # Shared by the volley: each pilot takes one hit at most.
	for index in directions.size():
		bolts.append({"attack": sequence, "index": index, "position": origin, "direction": directions[index], "left": travel, "victims": victims})
	var pilot := target.get_ref() as Pilot
	if shots_left > 0 and is_instance_valid(pilot) and pilot.alive:
		wind(ship, data)
	else:
		finish(ship, RECOVERY)


## Distance a charge can cover along `direction` before the alien must turn home.
## That limit is farther out while it hunts a pilot. Coasting to a stop counts.
func room(ship: Alien, direction: Vector3) -> float:
	var reach := ship.tether() - 25.0 - ship.leash_margin()
	var offset := ship.position - ship.home_position
	var along := offset.dot(direction)
	return maxf(0.0, -along + sqrt(maxf(0.0, along * along + reach * reach - offset.length_squared())))


## Called in place of tactical steering, before the ship moves.
func charge(ship: Alien, data: Dictionary, delta: float) -> void:
	var speed: float = data["speed"]
	var from := ship.position
	ship.velocity = aim * speed
	if not struck:
		for pilot in pilots(ship):
			if passes(from, from + ship.velocity * delta, pilot.position, data["radius"]):
				struck = true
				hit(ship, pilot, data, 0, pilot.position)
	if clock >= travel / speed:
		ship.velocity = aim * float(ship.tuning()["speed"])
		finish(ship, RECOVERY)


## After the move: a charge that ran into a rock or the station is stunned.
func moved(ship: Alien) -> void:
	if state == CHARGING and ship.get_slide_collision_count() > 0:
		report(ship, {"stage": "blocked", "index": 0, "at": ship.position})
		ship.velocity = Vector3.ZERO
		finish(ship, STUN)


func finish(ship: Alien, pause: float) -> void:
	state = RECOVERING
	clock = -pause
	cooldown = KINDS[ship.kind]["cooldown"]
	ship.collision_mask = 3


func fly_bolts(ship: Alien, delta: float) -> void:
	var data: Dictionary = KINDS[ship.kind]
	for slot in range(bolts.size() - 1, -1, -1):
		var bolt := bolts[slot]
		var from: Vector3 = bolt["position"]
		var to: Vector3 = from + bolt["direction"] * float(data["speed"]) * delta
		var wall := obstruction(ship, from, to)
		if not wall.is_empty():
			to = wall["position"]
		bolt["position"] = to
		bolt["left"] -= float(data["speed"]) * delta
		var victim: Pilot
		for pilot in pilots(ship):
			if pilot not in bolt["victims"] and passes(from, to, pilot.position, data["radius"]):
				victim = pilot
				bolt["victims"].append(pilot)
				break
		if victim != null:
			bolts.remove_at(slot) # Retire before damage callbacks; never hit twice.
			hit(ship, victim, data, bolt["index"], victim.position, bolt["attack"])
		elif not wall.is_empty():
			bolts.remove_at(slot)
			report(ship, {"stage": "blocked", "index": bolt["index"], "at": to, "id": bolt["attack"]})
		elif bolt["left"] <= 0.0:
			bolts.remove_at(slot)


func hit(ship: Alien, pilot: Pilot, data: Dictionary, index: int, at: Vector3, id: int = -1) -> void:
	report(ship, {"stage": "hit", "index": index, "at": at, "id": sequence if id < 0 else id}, pilot)
	pilot.take_damage(ship.laser_damage * float(data["damage"]), ship)


static func passes(from: Vector3, to: Vector3, point: Vector3, radius: float) -> bool:
	return Geometry3D.get_closest_point_to_segment(point, from, to).distance_squared_to(point) <= radius * radius


## Anyone in the way can be hit, except docked pilots, those under protection and
## recruits a station assault leaves alone.
func pilots(ship: Alien) -> Array[Pilot]:
	var result: Array[Pilot] = []
	var sector := ship.get_parent() as Sector
	var candidates: Array = []
	if sector != null and is_instance_valid(sector.session) and not sector.session.ships.is_empty():
		candidates = sector.session.ships.values()
		if sector.wingman != null and sector.wingman.server() and sector.wingman.targetable():
			candidates.append(sector.wingman.ship)
	elif target != null:
		candidates = [target.get_ref()]
	for pilot: Pilot in candidates:
		if is_instance_valid(pilot) and pilot.alive and pilot.map_id == ship.map_id and not pilot.get_meta("docked", false) and not SectorMaps.protected(pilot) and not bystander(ship, pilot):
			result.append(pilot)
	return result


## Station attackers spare recruits, unless this one shot first.
func bystander(ship: Alien, pilot: Pilot) -> bool:
	if not StationAssault.owns(ship) or pilot == ship.last_attacker or pilot.has_meta("bot"):
		return false
	var sector := ship.get_parent() as Sector
	return sector != null and is_instance_valid(sector.session) and not sector.session.combat.assault.defends(pilot)


static func obstruction(ship: Alien, from: Vector3, to: Vector3) -> Dictionary:
	if from.is_equal_approx(to):
		return {}
	var origin_offset := ship.global_position - ship.position
	var query := PhysicsRayQueryParameters3D.create(from + origin_offset, to + origin_offset, 1)
	return ship.get_world_3d().direct_space_state.intersect_ray(query)


static func blocked(ship: Alien, from: Vector3, to: Vector3) -> bool:
	return not obstruction(ship, from, to).is_empty()


func report(ship: Alien, data: Dictionary, pilot: Pilot = null) -> void:
	data.merge({"alien": ship.alien_id, "life": ship.life, "kind": ship.kind, "id": sequence})
	if pilot == null and target != null:
		pilot = target.get_ref() as Pilot
	reported.emit(data, pilot)
