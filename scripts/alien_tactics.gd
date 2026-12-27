extends RefCounted
## Per-life steering and fire decisions on the authority. All shots still go
## through SpaceShip.try_fire, including its cooldown, arc and obstruction ray.

const RUNNERS := ["Scout", "Shardling", "Husk", "Wisp"]
const GUARDS := ["Heavy", "Warden", "Overlord", "Spireguard", "Bulwark", "Veilcaster"]
const BOSSES := ["Mothership", "Siegebreaker", "Ascendant", "Harbinger"]
# Last Light's defence machines keep their own standoff patterns. See orchard().
const ORCHARD := ["Needle", "Grafter", "Custodian"]
const STANDOFF := 0.75
const CUSTODIAN_WARNING := 2.0
const CUSTODIAN_RELOAD := 2.8
const CUSTODIAN_SHOTS := 3
const RUN_PERIOD := 8.0
const FORMATION_INTERVAL := 0.25

var focus := 0
var clock := 0.0
var formation_due := 0.0
var lane := 0
var wing := 1.0
var screen := Vector3.ZERO
var can_fire := true
var aim := Vector3.ZERO
var phase := 0
var volley := 0
var bearing := Vector3.ZERO
var sweep_axis := Vector3.ZERO
var sidestep := 0.0
var braced := false
var realign := 0.0
var pace := 1.0 # Scales flight speed and fire rate.
var burst_target := 0
var burst_shots := 0


# Share timing only with other attackers of the same pilot. The lowest live
# identity sets the beat. A replacement or hangar launch joins mid-pattern.
func formation(ship: Alien) -> void:
	var sector := ship.get_parent() as Sector
	lane = 0
	screen = Vector3.ZERO
	wing = 1.0 if ship.alien_id % 2 == 0 else -1.0
	if sector == null:
		return
	var leader := ship
	var guard_distance := 320.0
	var members := 0
	var roster: Dictionary = sector.map_rosters.get(ship.map_id, {})
	for id: int in roster:
		var other: Alien = roster[id]
		if not other.available() or not other.engaged or other.tactics.focus != focus:
			continue
		if other.kind == ship.kind:
			members += 1
			if id < ship.alien_id:
				lane += 1
			if id < leader.alien_id:
				leader = other
		elif other.kind in GUARDS or other.kind in BOSSES or other.kind == "Raider":
			var distance := other.position.distance_to(ship.position)
			if distance < guard_distance:
				guard_distance = distance
				screen = other.position - ship.position
	if members > 1:
		wing = 1.0 if lane % 2 == 0 else -1.0
		clock = leader.tactics.clock


func steer(ship: Alien, pilot: Pilot, delta: float) -> Vector3:
	if focus != pilot.get_instance_id():
		focus = pilot.get_instance_id()
		formation_due = 0.0
		sidestep = 0.0
		braced = false
		realign = 0.0
	clock += delta
	var offset := pilot.position - ship.position
	var distance := offset.length()
	if distance < 0.1:
		can_fire = false
		aim = -ship.basis.z
		return ship.basis.x * 10.0
	var forward := offset.normalized()
	var right := forward.cross(Vector3.RIGHT if absf(forward.y) > 0.97 else Vector3.UP).normalized()
	var up := right.cross(forward)
	var lead := pilot.velocity.limit_length(55.0)
	var crossing := lead.slide(forward)
	var reach := ship.laser_range
	aim = forward
	can_fire = true
	if ship.kind in BOSSES:
		return boss(ship, offset, lead, right, up)
	if ship.kind == "Shield Drone":
		# Hold the orbit its home follows at any range. The barrier it feeds stays put.
		return ship.home_position - ship.position
	if ship.kind in ORCHARD:
		return orchard(ship, forward, distance, right, up, delta)
	# Out of range, intercept the pilot instead of orbiting an empty position.
	# Keep the approach narrow against a retreating pilot.
	var approach := forward * maxf(0.0, distance - reach * 0.72)
	var drift := crossing * 0.9
	var side := 1.0 if ship.alien_id % 2 == 0 else -1.0
	if ship.kind in RUNNERS or ship.kind in ["Skirmisher", "Marauder", "Ravager"]:
		formation_due -= delta
		if formation_due <= 0.0:
			formation(ship)
			formation_due = FORMATION_INTERVAL
		side = wing
	# Break a blocked firing line without issuing a second ray query.
	if sidestep > 0.0:
		sidestep -= delta
		return right * side * 75.0 + up * 35.0 + approach * 0.25
	if ship.kind in RUNNERS:
		return run_pass(ship, offset, right, up, crossing)
	if distance > reach:
		braced = false
		return approach + drift
	if ship.kind in GUARDS:
		# Commit to a firing lane during the last half-second of reload.
		# Crossing it close up can force a turn before the next shot.
		if realign > 0.0:
			realign -= delta
			can_fire = false
		elif ship.shot_cooldown > 0.5:
			braced = false
		elif not braced:
			braced = true
			bearing = forward
		elif bearing.dot(forward) < cos(deg_to_rad(12.0)):
			can_fire = false
			braced = false
			realign = 0.35
		else:
			aim = bearing
	match ship.kind:
		"Sentinel":
			# Cut across a strafing pilot's path. Settle once they stop.
			return approach + crossing * 1.6
		"Heavy", "Warden", "Overlord":
			# Defend a patch of space around home. The Warden meets a
			# crossing early, the Overlord occupies its high flank.
			var anchor := ship.home_position - ship.position
			var point := offset - anchor
			var radius := 85.0
			if ship.kind == "Warden":
				point += crossing * 2.0
				radius = 130.0
			elif ship.kind == "Overlord":
				point += up * side * 95.0
				radius = 155.0
			# Stay far enough forward to cover a pilot at the outer edge.
			var post := anchor + point.limit_length(minf(radius, maxf(0.0, point.length() - 55.0)))
			return offset + (post - offset).limit_length(reach - 12.0)
		"Skirmisher":
			return approach + right * side * 65.0 + up * sin(clock * 1.5) * 32.0 - screen.limit_length(30.0)
		"Raider":
			# A broad hook, then reverse across the pilot's wake.
			return approach + right * side * 80.0 * cos(clock * 0.65) - crossing
		"Marauder":
			return forward * maxf(distance - 55.0, 0.0) + crossing * 1.4 - screen.limit_length(32.0)
		"Ravager":
			# Dive on a predictable line and peel away above or below.
			if fmod(clock + lane * 2.0, 6.0) < 4.0:
				return offset + drift
			return up * side * 90.0 + right * 40.0 + screen.limit_length(45.0)
		"Spireguard":
			return approach + up * side * 60.0 + crossing
		"Bulwark":
			return forward * maxf(distance - 105.0, 0.0)
		"Veilcaster":
			return approach + up * 70.0 * cos(clock * 0.55) + right * side * 70.0 * sin(clock * 0.55)
	return approach


func run_pass(ship: Alien, offset: Vector3, right: Vector3, up: Vector3, crossing: Vector3) -> Vector3:
	var distance := offset.length()
	var forward := offset.normalized()
	var beat := fmod(clock + (lane % 4) * RUN_PERIOD * 0.25, RUN_PERIOD)
	var flank := right * wing
	if ship.kind == "Shardling":
		flank = (flank + up * wing).normalized()
	elif ship.kind == "Wisp":
		flank = (up * cos(clock) + right * sin(clock)) * wing
	elif ship.kind == "Husk":
		flank *= 0.3
	if distance > ship.laser_range:
		return forward * (distance - ship.laser_range * 0.65) + crossing + flank * 25.0
	if beat < 4.5:
		var dive := 35.0 if ship.kind == "Husk" else 80.0
		return forward * maxf(distance - dive, 0.0) + crossing + flank * 22.0
	# Cover the guard's exposed side between passes. Without a guard,
	# break across the target instead of retreating straight downrange.
	if beat >= 6.8:
		aim = flank.normalized()
		can_fire = false
	return flank * 85.0 + screen.limit_length(55.0) + forward * maxf(distance - 150.0, 0.0)


# Close to the standoff, but hold rather than retreat when a pilot rushes in.
func orchard(ship: Alien, forward: Vector3, distance: float, right: Vector3, up: Vector3, delta: float) -> Vector3:
	var hold := minf(ship.laser_range * STANDOFF, distance)
	var advance := forward * (distance - hold)
	var side := 1.0 if ship.alien_id % 2 == 0 else -1.0
	# A Grafter without its shield limps and reloads at half rate.
	pace = 0.5 if ship.kind == "Grafter" and ship.shield <= 0.0 else 1.0
	if ship.kind == "Custodian":
		# Cover answers its burst, so it never moves for a better angle.
		return Vector3.ZERO if ship.blooming else advance
	if sidestep > 0.0:
		sidestep -= delta
		return right * side * 75.0 + up * 35.0 + advance * 0.25
	if ship.kind == "Needle":
		# Adjacent slots peel opposite ways. Reverse after a pass to stay inside the leash.
		return advance - right * side * cos(ship.patrol_time * 0.7) * minf(90.0, hold)
	return advance - right * sin(ship.patrol_time * 0.6) * 25.0


# The Custodian opens its petals for two seconds, then fires three shots.
# Returns whether it stays open; Alien.blooming replicates that to pilots.
func burst(ship: Alien, pilot: Pilot) -> bool:
	if not ship.blooming and ship.shot_cooldown > 0.0:
		return false
	# Losing the sight line or switching pilots cancels even a partially fired burst.
	if (ship.blooming and pilot.get_instance_id() != burst_target) or not ship.firing_blocker(pilot).is_empty():
		return false
	if not ship.blooming:
		burst_target = pilot.get_instance_id()
		burst_shots = 0
		ship.shot_cooldown = CUSTODIAN_WARNING
	elif ship.try_fire(pilot):
		burst_shots += 1
		if burst_shots == CUSTODIAN_SHOTS:
			ship.shot_cooldown = CUSTODIAN_RELOAD
			return false
	return true


func warning(kind: String) -> String:
	if phase == 1:
		return "Change course after it leads you." if kind == "Ascendant" else "Strafe after it lines up."
	if phase == 3:
		match kind:
			"Siegebreaker": return "Rapid closing salvos. Break away."
			"Ascendant": return "Pulses alternate axes. Reverse course."
		return "Vertical sweeps. Strafe sideways."
	match kind:
		"Siegebreaker": return "Split salvo. Reverse your strafe."
		"Ascendant": return "High and low pulses. Move sideways."
	return "Sweeping fire. Climb or dive."


# The hull thresholds cannot rewind on shield recharge. A new phase always
# gives the pilot another wind-up. Changing the nearest pilot never re-aims
# an already committed volley.
func boss(ship: Alien, offset: Vector3, lead: Vector3, right: Vector3, up: Vector3) -> Vector3:
	var advance := offset.normalized() * maxf(0.0, offset.length() - ship.laser_range * 0.72)
	if offset.length() > ship.laser_range + 20.0:
		can_fire = false
		bearing = Vector3.ZERO
		return advance
	var stage := 3 if ship.hull <= ship.max_hull * 0.4 else 2 if ship.shield <= 0.0 else 1
	var siege := ship.kind == "Siegebreaker"
	var choir := ship.kind == "Ascendant"
	var wind_up := 1.6 if siege else 1.15
	var duration := 3.2 if siege else 1.65 if choir else 2.3
	var recovery := 1.6 if phase < 3 else 0.85
	if bearing.is_zero_approx() or phase < stage or clock >= wind_up + duration + recovery:
		phase = maxi(phase, stage)
		clock = 0.0
		volley += 1
		var prediction := 0.0
		if choir and (phase == 1 or volley % 2 == 0):
			prediction = 1.25
		elif siege and phase > 1:
			prediction = 1.5
		bearing = (offset + lead * prediction).normalized()
		sweep_axis = up if choir else right
		if phase == 3 and not siege:
			sweep_axis = right if choir and volley % 2 == 0 else up
	var active := clock - wind_up
	var sign_side := 1.0 if volley % 2 == 0 else -1.0
	aim = bearing
	if phase >= 2:
		# Sweeping broadside, split siege salvo, or a second displaced echo.
		var sweep := clampf(active / duration, 0.0, 1.0) * 2.0 - 1.0
		if siege:
			if phase == 3:
				aim = (bearing + sweep_axis * sign_side * (1.0 - absf(sweep)) * 0.22).normalized()
			elif active > duration * 0.5:
				aim = (bearing + sweep_axis * sign_side * 0.22).normalized()
		elif choir:
			aim = (bearing + sweep_axis * sign_side * 0.18 * signf(sweep)).normalized()
		else:
			aim = (bearing + sweep_axis * sign_side * sweep * 0.34).normalized()
	can_fire = active >= 0.0 and active < duration and aim.dot(offset.normalized()) >= cos(deg_to_rad(13.0))
	if offset.length() > ship.laser_range:
		return advance
	if siege:
		return advance if active >= duration else Vector3.ZERO
	return advance + (up if choir else right) * sign_side * 45.0
