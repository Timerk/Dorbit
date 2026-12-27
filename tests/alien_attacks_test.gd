extends "res://tests/alien_encounters.gd"
## Telegraphed attacks and the evasive burst on the authority: every attack is
## announced, commits before it launches, misses a pilot who changes course and
## stops at solid cover. Clients only draw them.

const Attacks := Alien.Attacks

var failures := 0
var checks := 0
var pilot := Pilot.new()
var events: Array[Dictionary] = []
var bystander: Pilot


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func run() -> void:
	root.add_child(arena)
	session.sector = arena
	combat.session = session
	pilot.render_enabled = false
	arena.add_child(pilot)
	arena.map_rosters[0] = {}
	await physics_frame
	roster()
	timing()
	steady_courses()
	dodging()
	charge()
	pursuit()
	await cover()
	fairness()
	burst()
	warnings()
	arena.free()
	combat.free()
	session.free()
	print("Alien attacks: %d passed, %d failed" % [checks - failures, failures])
	quit(int(failures > 0))


func spawn(kind: String, distance: float) -> Alien:
	pilot.max_hull = 10000000.0
	pilot.max_shield = 0.0
	pilot.reset_health()
	pilot.velocity = Vector3.ZERO
	pilot.sim_rotation = Vector3.ZERO
	pilot.rotation = Vector3.ZERO
	pilot.energy = 100.0
	var enemy := Alien.new()
	enemy.render_enabled = false
	enemy.kind = kind
	enemy.alien_id = 1
	enemy.map_id = pilot.map_id
	enemy.position = SectorMaps.origin(pilot.map_id) + Vector3(0, 400, 0)
	enemy.home_position = enemy.position
	arena.map_rosters[pilot.map_id][1] = enemy
	arena.add_child(enemy)
	pilot.position = enemy.position + Vector3.FORWARD * distance
	enemy.last_attacker = pilot
	events.clear()
	enemy.attacked.connect(func(event: Dictionary, marked: Pilot) -> void: events.append(event.merged({"marked": marked})))
	return enemy


func retire(enemy: Alien) -> void:
	arena.map_rosters[pilot.map_id].clear()
	enemy.free()


func step(enemy: Alien, target: Pilot = pilot) -> void:
	enemy.tick_combat(DT)
	enemy.fly(DT, target, Vector3.ZERO)


## Flies until the attack reaches `stage` or ten seconds pass; returns the ticks used.
func until(enemy: Alien, stage: String, target: Pilot = pilot) -> int:
	for tick in 600:
		if stages().has(stage):
			return tick
		step(enemy, target)
	return -1


func stages() -> Array:
	return events.map(func(event: Dictionary) -> String: return event["stage"])


func roster() -> void:
	for kind: String in Alien.TYPES:
		var info := Attacks.info(kind)
		if info.is_empty():
			check(kind in ["Shardling", "Shield Drone"] or kind in Alien.Tactics.ORCHARD, "%s has a telegraphed attack" % kind)
			continue
		check(info["wind_up"] + Attacks.LOCK >= 1.2, "%s warns for at least 1.2 seconds" % kind)
		check(info["reach"] > 285.0, "%s threatens a pilot kiting beyond its lasers" % kind)


func timing() -> void:
	var heavy := spawn("Heavy", 180.0)
	check(until(heavy, "wind") >= 0, "A Heavy winds up")
	var shots := [0]
	heavy.fired.connect(func(_start: Vector3, _finish: Vector3, _hostile: bool) -> void: shots[0] += 1)
	var winding := until(heavy, "lock") * DT
	check(absf(winding - Attacks.info("Heavy")["wind_up"]) < 0.05, "The wind-up lasts as long as announced (%.2f s)" % winding)
	var lock: Dictionary = events[-1]
	var place := heavy.position
	check(lock["directions"].size() == 3 and lock["origin"].is_equal_approx(place), "The lock commits three lines from where the Heavy holds")
	var hull := pilot.hull
	for tick in int(Attacks.LOCK / DT) - 2:
		step(heavy)
	check(pilot.hull == hull and heavy.attack.bolts.is_empty() and heavy.position.distance_to(place) < 0.5, "Nothing launches before the lock runs out")
	# Damage lands right after the report, inside the same call.
	var struck := [0.0]
	for tick in 200:
		if stages().has("hit"):
			break
		var held := pilot.hull
		step(heavy)
		struck[0] = held - pilot.hull
	check(stages().has("hit") and pilot.hull < hull, "A pilot who holds still is hit")
	check(is_equal_approx(struck[0], heavy.laser_damage * float(Attacks.info("Heavy")["damage"])), "One bolt lands with its damage (%.1f)" % struck[0])
	for tick in 60:
		step(heavy)
	check(stages().count("hit") == 1, "A fan hits each pilot once at most")
	check(shots[0] == 0 or not heavy.attack.busy(), "Lasers pause during the attack")
	retire(heavy)


## Aim has to be good enough that only a change of course avoids an attack.
func steady_courses() -> void:
	var cruise := pilot.cruise_speed
	for entry: Array in [["Scout", 41.0], ["Sentinel", 41.0], ["Heavy", 41.0], ["Marauder", 90.0], ["Warden", 90.0], ["Ravager", 90.0], ["Overlord", 90.0]]:
		for course: String in ["straight", "circle"]:
			for distance: float in [110.0, 190.0]:
				var enemy := spawn(entry[0], distance)
				pilot.cruise_speed = entry[1]
				var facing := Basis.looking_at(enemy.position - pilot.position).get_euler()
				for tick in 600:
					if stages().has("hit") or stages().count("wind") > 1:
						break
					if course == "circle":
						facing = Basis.looking_at(enemy.position - pilot.position).get_euler()
					pilot.simulate_input(DT, Vector3.RIGHT, false, facing)
					step(enemy)
				check(stages().has("hit"), "The %s hits a pilot flying a steady %s from %.0f m at %.0f m/s" % [entry[0], course, distance, entry[1]])
				retire(enemy)
	# A Scout also catches a starter ship that backs away while shooting.
	var scout := spawn("Scout", 150.0)
	pilot.cruise_speed = 41.0
	for tick in 600:
		if stages().has("hit") or stages().count("wind") > 1:
			break
		scout.time_since_hit = 0.0
		pilot.simulate_input(DT, Vector3.BACK, false, Basis.looking_at(scout.position - pilot.position).get_euler())
		step(scout)
	check(stages().has("hit"), "A charge reaches a pilot who only backs away")
	retire(scout)
	pilot.cruise_speed = cruise


func dodging() -> void:
	for kind: String in ["Sentinel", "Heavy", "Scout"]:
		var enemy := spawn(kind, 180.0)
		until(enemy, "lock")
		var side := Vector3.UP if kind == "Heavy" else Vector3.RIGHT
		# A 0.3 s reaction, then one burst.
		var struck := false
		for tick in 150:
			pilot.simulate_input(DT, side if tick >= 18 else Vector3.ZERO, false, Vector3.ZERO, false, tick >= 18 and tick < 24)
			step(enemy)
			struck = struck or stages().has("hit")
			if enemy.attack.state in [Attacks.IDLE, Attacks.WIND_UP] and enemy.attack.bolts.is_empty():
				break
		check(not struck, "A burst after a 0.3 s reaction avoids the %s" % kind)
		retire(enemy)


func charge() -> void:
	var scout := spawn("Scout", 150.0)
	until(scout, "lock")
	var from := scout.position
	while scout.attack.state == Attacks.LOCKED:
		step(scout)
	check(scout.attack.charging(), "The Scout charges after its lock")
	while scout.attack.charging():
		step(scout)
	check(scout.position.distance_to(from) > 120.0 and stages().count("hit") == 1, "The charge flies through a pilot who stays and hits once")
	check(scout.position.distance_to(scout.home_position) < scout.tuning()["leash"], "The charge ends inside the leash")
	retire(scout)


## A hunting alien arrives at pursuit speed, often beyond its leash.
func pursuit() -> void:
	for past_leash: bool in [false, true]:
		var enemy := spawn("Scout", 270.0)
		if past_leash:
			enemy.home_position = enemy.position + Vector3.BACK * (float(enemy.tuning()["leash"]) + 60.0)
		enemy.time_since_hit = 0.0
		enemy.velocity = Vector3.FORWARD * float(enemy.tuning()["pursuit"])
		enemy.attack.cooldown = 0.0
		check(until(enemy, "lock") >= 0, "A hunting Scout attacks %s its leash" % ("past" if past_leash else "inside"))
		var held := enemy.position
		for tick in 60:
			if enemy.attack.charging():
				break
			step(enemy)
		check(enemy.attack.charging() and enemy.position.distance_to(held) < 1.0, "A pursuer has stopped by the time its line is drawn")
		retire(enemy)


func cover() -> void:
	for kind: String in ["Sentinel", "Scout"]:
		var enemy := spawn(kind, 200.0)
		until(enemy, "lock")
		# Cover between the two after the commitment: only solids decide.
		var rock := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = SphereShape3D.new()
		shape.shape.radius = 20.0
		rock.add_child(shape)
		rock.collision_layer = 1
		arena.add_child(rock)
		rock.position = enemy.position + Vector3.FORWARD * 100.0
		await physics_frame
		await physics_frame
		var hull := pilot.hull
		check(until(enemy, "blocked") >= 0 and pilot.hull == hull, "A rock stops the %s" % kind)
		if kind == "Scout":
			step(enemy)
			check(enemy.attack.state == Attacks.RECOVERING and enemy.attack.clock < -2.0, "A Scout that rams a rock is stunned")
		enemy.reset_encounter()
		events.clear()
		enemy.last_attacker = pilot
		enemy.position = enemy.home_position
		enemy.look_at(pilot.position)
		enemy.attack.cooldown = 0.0
		for tick in 45: # Before it can move around the rock.
			step(enemy)
		check(not stages().has("wind"), "A %s does not wind up against a pilot in cover" % kind)
		rock.free()
		await physics_frame
		retire(enemy)


func fairness() -> void:
	# Death and lost targets cancel a wind-up; nothing outlives the shooter.
	var sentinel := spawn("Sentinel", 180.0)
	until(sentinel, "wind")
	pilot.set_meta("docked", true)
	var life := sentinel.life
	step(sentinel, null)
	pilot.set_meta("docked", false)
	# The new life also ends the warning on every client.
	check(not sentinel.attack.busy() and sentinel.life > life, "Losing the pilot cancels the attack")
	retire(sentinel)
	sentinel = spawn("Sentinel", 250.0)
	until(sentinel, "lock")
	for tick in 60:
		if sentinel.attack.bolts.is_empty():
			step(sentinel)
	pilot.set_meta("docked", true)
	var hull := pilot.hull
	for tick in 120:
		step(sentinel, null)
	check(pilot.hull == hull, "A bolt passes a pilot who docked")
	pilot.set_meta("docked", false)
	sentinel.reset_encounter()
	check(sentinel.attack.bolts.is_empty() and not sentinel.attack.busy(), "A new life starts without old bolts")
	retire(sentinel)
	# One wind-up per pilot at a time.
	var first := spawn("Sentinel", 180.0)
	var second := Alien.new()
	second.render_enabled = false
	second.kind = "Sentinel"
	second.alien_id = 2
	second.map_id = pilot.map_id
	second.position = first.position + Vector3.RIGHT * 60.0
	second.home_position = second.position
	second.last_attacker = pilot
	arena.map_rosters[pilot.map_id][2] = second
	arena.add_child(second)
	var together := false
	for tick in 900:
		step(first)
		step(second)
		together = together or (first.attack.aiming() and second.attack.aiming())
	check(not together and second.attack.sequence > 0, "Two Sentinels take turns aiming at one pilot")
	second.free()
	retire(first)
	# A pilot beyond every laser is answered sooner.
	var near := spawn("Sentinel", 180.0)
	var near_ticks := until(near, "wind")
	retire(near)
	var far := spawn("Sentinel", 247.0)
	var far_ticks := until(far, "wind")
	check(far_ticks >= 0 and far_ticks < near_ticks, "Staying out of laser range draws the long weapon sooner (%d and %d ticks)" % [far_ticks, near_ticks])
	retire(far)
	# Someone who only passes by is given time to leave.
	near = spawn("Sentinel", 180.0)
	near.last_attacker = null
	var passing := until(near, "wind")
	check(passing * DT > 5.0, "An alien nobody has attacked waits (%.1f s)" % (passing * DT))
	retire(near)


func burst() -> void:
	pilot.reset_health()
	pilot.velocity = Vector3.ZERO
	pilot.energy = 100.0
	var start := pilot.position
	pilot.simulate_input(DT, Vector3.LEFT, false, Vector3.ZERO, false, true)
	check(pilot.velocity.x < -Pilot.EVADE_GAIN and pilot.energy < 100.0 - Pilot.EVADE_ENERGY + 1.0, "The burst slides along the held strafe and costs boost")
	for tick in Pilot.EVADE_TICKS:
		pilot.simulate_input(DT, Vector3.ZERO, false, Vector3.ZERO, false, true)
	check(start.distance_to(pilot.position) > 20.0, "The burst clears an attack's width (%.0f m)" % start.distance_to(pilot.position))
	check(not pilot.evade_available(), "Holding the key does not repeat it")
	for tick in Pilot.EVADE_COOLDOWN:
		pilot.simulate_input(DT, Vector3.ZERO, false, Vector3.ZERO)
	check(pilot.evade_available(), "The burst is ready again after its cooldown")
	pilot.energy = Pilot.EVADE_ENERGY - 5.0
	pilot.simulate_input(DT, Vector3.ZERO, false, Vector3.ZERO, false, true)
	check(pilot.evade_ticks == 0, "It needs enough boost energy")
	pilot.energy = 100.0
	pilot.simulate_input(DT, Vector3.FORWARD, false, Vector3.ZERO, false, true)
	check(pilot.velocity.x > Pilot.EVADE_GAIN, "Without a strafe it goes to starboard, not along the line of fire")


func warnings() -> void:
	# Clients draw attacks from events alone and never damage anyone.
	var enemy := spawn("Heavy", 200.0)
	arena.player = pilot
	arena.session = session
	arena.world_aliens = {1: enemy}
	var hull := pilot.hull
	var event := {"alien": 1, "life": enemy.life, "kind": "Heavy", "id": 9, "target": 1}
	AttackWarning.present(arena, event.merged({"stage": "wind", "time": 1.2}))
	check(arena.attack_warnings.size() == 1, "A wind-up is drawn")
	var warning: AttackWarning = arena.attack_warnings.values()[0]
	check(warning.on_me and warning.threatens(pilot) and warning.progress() == 0.0, "The warning marks the pilot it is aimed at")
	AttackWarning.present(arena, event.merged({"stage": "lock", "origin": enemy.position, "directions": PackedVector3Array([Vector3.FORWARD, Vector3.UP]), "travel": 300.0}), 0.1)
	check(warning.locked and warning.heads.size() == 2 and warning.prompt() == "CLIMB OR DIVE", "The lock draws each committed line and says how to dodge")
	for tick in 180:
		warning._process(DT)
	check(pilot.hull == hull and warning.fading >= 0.0, "Drawn bolts never deal damage and expire at their range")
	AttackWarning.present(arena, event.merged({"id": 10, "stage": "wind", "time": 1.2}))
	AttackWarning.present(arena, event.merged({"id": 10, "stage": "cancel"}))
	check(not (arena.attack_warnings.values()[-1] as AttackWarning).threatens(pilot), "A cancelled attack stops warning")
	AttackWarning.reset(arena)
	check(arena.attack_warnings.is_empty(), "A jump clears every warning")
	arena.dedicated_server = true
	AttackWarning.present(arena, event.merged({"id": 11, "stage": "wind", "time": 1.2}))
	check(arena.attack_warnings.is_empty(), "Dedicated servers create no visuals")
	arena.dedicated_server = false
	retire(enemy)
