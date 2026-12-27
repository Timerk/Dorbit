extends "res://tests/alien_encounters.gd"

var failures := 0
var pilot := Pilot.new()


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func spawn(kind: String, id: int) -> Alien:
	var enemy := Alien.new()
	enemy.render_enabled = false
	enemy.kind = kind
	enemy.alien_id = id
	enemy.map_id = pilot.map_id
	enemy.position = SectorMaps.origin(pilot.map_id) + Vector3(0, 400, 0)
	enemy.home_position = enemy.position
	arena.map_rosters[pilot.map_id][id] = enemy
	arena.add_child(enemy)
	return enemy


func run() -> void:
	root.add_child(arena)
	session.sector = arena
	combat.session = session
	pilot.render_enabled = false
	arena.add_child(pilot)
	pilot.max_hull = 10000000
	pilot.reset_health()
	arena.map_rosters[0] = {}
	await physics_frame
	interceptor()
	scouts()
	perimeter()
	resume()
	pursuit()
	cover()
	for gate: String in GalaxyGates.ORDER:
		var info := GalaxyGates.info(gate)
		pilot.map_id = info.map
		arena.map_rosters[pilot.map_id] = {}
		pattern(info.boss)
	pilot.map_id = 0
	arena.map_rosters[0] = {}
	pattern("Harbinger")
	shield_drone()
	pilot.map_id = SectorMaps.LAST_LIGHT
	arena.map_rosters[pilot.map_id] = {}
	needles()
	grafter()
	custodian()
	arena.free()
	combat.free()
	session.free()
	print("Alien tactics: %d failures" % failures)
	quit(int(failures > 0))


func scouts() -> void:
	var first := spawn("Scout", 1)
	var second := spawn("Scout", 2)
	pilot.position = first.position + Vector3.FORWARD * 150
	first.position.x -= 20.0
	second.position.x += 20.0
	for tick in 180:
		for ship in [first, second]:
			ship.tick_combat(DT)
			ship.fly(DT, pilot, Vector3.ZERO)
	check(first.tactics.lane == 0 and second.tactics.lane == 1, "Scouts share a target and stagger passes")
	check(first.tactics.wing == -second.tactics.wing and absf(first.tactics.clock - second.tactics.clock) < 0.05, "Scouts take opposite wings on the same clock")
	check(first.velocity.dot(Vector3.FORWARD) > second.velocity.dot(Vector3.FORWARD), "Second Scout peels off before the first")
	first.take_damage(100000.0, pilot)
	for tick in 20:
		second.fly(DT, pilot, Vector3.ZERO)
	check(second.tactics.lane == 0, "Survivor takes the lead")
	second.fly(DT, null, Vector3.ZERO)
	check(second.tactics.focus == 0 and second.tactics.clock == 0.0, "Retreat forgets the formation")


# Campaign dispatches keep their grace period, attack alone and withdraw.
func interceptor() -> void:
	var scout := spawn("Scout", 5)
	scout.interceptor = true
	pilot.position = scout.position + Vector3.FORWARD * 195
	combat.intercepts.deploy(scout, scout.position, "first_contact/0", 4.0)
	var life := scout.life
	for tick in 234:
		scout.tick_combat(DT)
		scout.fly(DT, pilot, Vector3.ZERO)
	check(pilot.hull == pilot.max_hull and scout.engaged and scout.tactics.lane == 0, "A tutorial Scout approaches alone and holds fire for four seconds")
	for tick in 60:
		scout.tick_combat(DT)
		scout.fly(DT, pilot, Vector3.ZERO)
	check(pilot.hull < pilot.max_hull and scout.available() and scout.life == life, "Then it attacks without leaving its dispatch point")
	pilot.position = scout.position + Vector3.FORWARD * 900
	session.ships[1] = pilot
	scout.fly(DT, combat.choose_target(scout), Vector3.ZERO)
	session.ships.clear()
	check(scout.returning, "A Scout that loses its pilot withdraws")
	combat.intercepts.assignments.clear()
	arena.map_rosters[pilot.map_id].erase(5)
	scout.free()
	pilot.reset_health()


func perimeter() -> void:
	var heavy := spawn("Heavy", 4)
	heavy.attack.cooldown = INF # Movement only; a wind-up would hold it still.
	pilot.position = heavy.position + Vector3.FORWARD * 210
	for tick in 600:
		heavy.fly(DT, pilot, Vector3.ZERO)
	check(absf(heavy.position.distance_to(heavy.home_position) - 85.0) < 3.0, "Heavy holds its perimeter")
	pilot.position = heavy.home_position + Vector3.RIGHT * 120
	for tick in 240:
		heavy.fly(DT, pilot, Vector3.ZERO)
	check(heavy.position.x > 20 and heavy.position.distance_to(heavy.home_position) < 90, "Heavy rotates to protect the threatened flank")
	var sentinel := spawn("Sentinel", 3)
	pilot.position = sentinel.position + Vector3.UP * 150.0
	pilot.velocity = Vector3.RIGHT * 40
	sentinel.fly(DT, pilot, Vector3.ZERO)
	check(sentinel.velocity.x > 0 and sentinel.basis.is_finite(), "Sentinel intercepts even at the pole")
	pilot.velocity = Vector3.ZERO
	pilot.position = sentinel.position
	sentinel.fly(DT, pilot, Vector3.ZERO)
	check(sentinel.velocity.is_finite() and not sentinel.tactics.can_fire, "Coincident contacts separate without taking a shot")
	var skirmisher := spawn("Skirmisher", 5)
	skirmisher.position.x += 200.0
	pilot.position = skirmisher.position + Vector3.FORWARD * 110
	for tick in 300:
		skirmisher.fly(DT, pilot, Vector3.ZERO)
	check(skirmisher.life == 0, "A flank maneuver cannot clear contributions at the leash")


# A return ends at the leash, so pilots can resume the fight on the way home,
# and an alien shot from beyond its range hunts the pilot instead of waiting.
func resume() -> void:
	var scout := spawn("Scout", 7)
	var leash := float(scout.tuning()["leash"])
	scout.position = scout.home_position + Vector3.FORWARD * (leash + 5.0)
	scout.check_retreat(null)
	check(scout.returning and scout.life == 1, "Crossing the leash starts a return")
	var ticks := 0
	while scout.returning and ticks < 600:
		scout.fly(DT, null, Vector3.ZERO)
		ticks += 1
	check(not scout.returning and scout.available() and scout.position.distance_to(scout.home_position) > leash * 0.5, "The return ends back inside the leash, well before home")
	pilot.position = scout.position + Vector3.FORWARD * 300.0
	scout.take_damage(10.0, pilot)
	scout.fly(DT, pilot, Vector3.ZERO)
	check(scout.engaged and scout.last_attacker == pilot and scout.shield < scout.max_shield, "A long shot re-engages the alien on its way home")
	pilot.position = scout.home_position + Vector3.FORWARD * (leash + 300.0)
	scout.position = scout.home_position + Vector3.FORWARD * (leash - 20.0)
	scout.time_since_hit = Alien.CHASE_MEMORY
	for tick in 900:
		scout.tick_combat(DT)
		scout.fly(DT, pilot, Vector3.ZERO)
	check(scout.engaged and scout.life == 1 and scout.position.distance_to(scout.home_position) < leash, "Without fresh hits an alien waits at its leash instead of returning")
	scout.take_damage(10.0, pilot)
	for tick in 360:
		scout.tick_combat(DT)
		scout.fly(DT, pilot, Vector3.ZERO)
	check(scout.engaged and scout.life == 1 and scout.position.distance_to(pilot.position) < scout.laser_range, "An alien hit from beyond its range closes in past its leash")
	var shield := scout.shield
	scout.take_damage(10.0, pilot)
	check(scout.position.distance_to(scout.home_position) > leash and scout.shield < shield, "and stays vulnerable while it hunts")
	pilot.position = scout.home_position + Vector3.FORWARD * (leash + 900.0)
	for tick in 360:
		scout.tick_combat(DT)
		scout.fly(DT, pilot, Vector3.ZERO)
	check(scout.returning and scout.life == 2, "Breaking contact ends the hunt")
	scout.position = scout.home_position
	scout.fly(DT, null, Vector3.ZERO)
	pilot.position = scout.position + Vector3.FORWARD * 290.0
	for tick in 2400:
		if scout.returning:
			break
		if tick % 45 == 0:
			scout.take_damage(1.0, pilot)
		scout.hull = scout.max_hull
		pilot.position = scout.position + Vector3.FORWARD * 290.0
		scout.tick_combat(DT)
		scout.fly(DT, pilot, Vector3.ZERO)
	var pulled := scout.position.distance_to(scout.home_position)
	check(scout.returning and pulled >= leash * 1.9 and pulled <= leash * 2.1, "A hunt gives up at twice the leash (%.0f m)" % pulled)
	scout.free()


func pursuit() -> void:
	for kind in ["Scout", "Sentinel", "Heavy"]:
		arena.map_rosters[pilot.map_id].clear()
		var enemy := spawn(kind, 8)
		var stats := enemy.tuning()
		enemy.attack.cooldown = INF # Aiming stops the ship; alien_attacks_test covers that.
		enemy.max_hull = 1000000.0
		enemy.hull = enemy.max_hull
		pilot.position = enemy.position + Vector3.FORWARD * (float(stats["detection"]) - 5.0)
		var fastest := 0.0
		for tick in 60:
			enemy.fly(DT, pilot, Vector3.ZERO)
			fastest = maxf(fastest, enemy.velocity.length())
		check(fastest <= float(stats["speed"]) + 0.1, kind + " closes at its ordinary speed until it is hit")
		for tick in 180:
			pilot.position = enemy.position + Vector3.FORWARD * 300.0
			if tick % 45 == 0:
				enemy.take_damage(1.0, pilot)
			enemy.tick_combat(DT)
			enemy.fly(DT, pilot, Vector3.ZERO)
		check(absf(enemy.velocity.length() - float(stats["pursuit"])) < 0.5, kind + " sprints at a pilot firing from beyond its range")
		pilot.position = enemy.position + Vector3.FORWARD * enemy.laser_range * 0.8
		for tick in 120:
			pilot.position = enemy.position + Vector3.FORWARD * enemy.laser_range * 0.8
			enemy.tick_combat(DT)
			enemy.fly(DT, pilot, Vector3.ZERO)
		check(enemy.velocity.length() <= float(stats["speed"]) + 0.1, kind + " drops back to its ordinary speed within range")
		enemy.free()
	arena.map_rosters[pilot.map_id].clear()


func cover() -> void:
	var guard := spawn("Sentinel", 6)
	guard.position.y += 300
	guard.home_position = guard.position
	pilot.position = guard.position + Vector3.FORWARD * 140
	var rock := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	shape.shape.radius = 6.0
	rock.add_child(shape)
	rock.position = guard.position + Vector3.FORWARD * 70
	arena.add_child(rock)
	var before := pilot.hull
	guard.fly(DT, pilot, Vector3.ZERO)
	check(guard.tactics.sidestep > 0.0 and pilot.hull == before, "Cover blocks damage and triggers a change of angle")
	for tick in 150:
		guard.tick_combat(DT)
		guard.fly(DT, pilot, Vector3.ZERO)
	check(pilot.hull < before, "Moving clear restores a valid shot")
	guard.simulation_authority = false
	var position := guard.position
	guard.fly(1.0, pilot, Vector3.ZERO)
	check(guard.position == position, "Replicas do not steer")
	rock.free()


# A drone that chased its attacker would drag its barrier link away.
func shield_drone() -> void:
	var drone := spawn("Shield Drone", 2)
	drone.home_position = drone.position + Vector3(0, 0, 30)
	pilot.position = drone.position + Vector3(0, 0, -170)
	pilot.reset_health()
	var home := drone.home_position
	for tick in 300:
		drone.tick_combat(DT)
		drone.fly(DT, pilot, Vector3.ZERO)
	check(drone.engaged and drone.position.distance_to(home) < 5.0, "A shield drone holds its orbit while engaged")
	pilot.position = drone.position + Vector3(0, 0, -150)
	for tick in 180:
		drone.tick_combat(DT)
		drone.fly(DT, pilot, Vector3.ZERO)
	check(pilot.hull < pilot.max_hull, "A shield drone still returns fire")


func pattern(kind: String) -> void:
	var boss := spawn(kind, 1)
	pilot.position = boss.position + Vector3.FORWARD * 180
	for stage in range(1, 4):
		if stage == 2:
			boss.shield = 0.0
			boss.time_since_hit = 0.0
		if stage == 3:
			boss.hull = boss.max_hull * 0.35
		var initial := pilot.hull
		for tick in 60:
			boss.tick_combat(DT)
			boss.fly(DT, pilot, Vector3.ZERO)
		check(boss.tactics.phase == stage and initial == pilot.hull, "%s winds up in phase %d" % [kind, stage])
		for tick in 120:
			boss.tick_combat(DT)
			boss.fly(DT, pilot, Vector3.ZERO)
		check(pilot.hull < initial, "%s punishes holding in phase %d" % [kind, stage])
		var volley := boss.tactics.volley
		for tick in (114 if kind == "Siegebreaker" else 36):
			boss.tick_combat(DT)
			boss.fly(DT, pilot, Vector3.ZERO)
		check(not boss.tactics.can_fire and boss.tactics.volley == volley, "%s pauses between salvos" % kind)
		if stage == 2:
			boss.shield = boss.max_shield
			boss.fly(DT, pilot, Vector3.ZERO)
			check(boss.tactics.phase == 2, "Recharging shields cannot rewind the pattern")
	boss.reset_encounter()
	check(boss.tactics.phase == 0, "New life resets the pattern")
	boss.fly(DT, pilot, Vector3.ZERO)
	var before := pilot.hull
	pilot.position = boss.position + Vector3.RIGHT * 150
	for tick in 180:
		boss.tick_combat(DT)
		boss.fly(DT, pilot, Vector3.ZERO)
	check(pilot.hull == before, "%s cannot track a sidestep through its volley" % kind)


func step(ship: Alien, ticks: int, target: Pilot = pilot) -> void:
	for tick in ticks:
		ship.tick_combat(DT)
		ship.fly(DT, target, Vector3.ZERO)


func retire(ship: Alien) -> void:
	arena.map_rosters[ship.map_id].erase(ship.alien_id)
	ship.free()
	pilot.velocity = Vector3.ZERO
	pilot.reset_health()


func needles() -> void:
	var pair: Array[Alien] = [spawn("Needle", 700), spawn("Needle", 701)]
	pilot.position = pair[0].position + Vector3.FORWARD * 195.0
	var reach := [Vector2.ZERO, Vector2.ZERO] # Furthest left and right of the line of approach.
	var opposed := 0
	for tick in 60 * 10:
		for index in 2:
			step(pair[index], 1)
			var side := pair[index].position.x - pair[index].home_position.x
			reach[index] = Vector2(minf(reach[index].x, side), maxf(reach[index].y, side))
		if (pair[0].position.x - pair[0].home_position.x) * (pair[1].position.x - pair[1].home_position.x) < 0.0:
			opposed += 1
	for index in 2:
		check(reach[index].x < -45.0 and reach[index].y > 45.0, "Needle %d sweeps to one flank, then reverses to the other" % index)
		check(pair[index].life == 0 and pair[index].available(), "A Needle sweep stays inside the leash")
	check(opposed > 540, "Two Needles work opposite flanks")
	check(pilot.hull < pilot.max_hull, "Needles fire while they sweep")
	check(pair[0].position.distance_to(pilot.position) > 100.0, "Needles hold off instead of ramming")
	for ship in pair:
		retire(ship)


func grafter() -> void:
	var speeds: Array[float] = []
	var volleys: Array[int] = []
	for bare: bool in [false, true]:
		var ship := spawn("Grafter", 702)
		pilot.position = ship.position + Vector3.FORWARD * 260.0
		var shots := [0]
		ship.fired.connect(func(_from: Vector3, _to: Vector3, _hostile: bool) -> void: shots[0] += 1)
		if bare:
			ship.shield = 0.0
		var top := 0.0
		for tick in 60 * 4:
			ship.time_since_hit = 0.0 # Keep the shield from recharging.
			step(ship, 1)
			top = maxf(top, ship.velocity.length())
		speeds.append(top)
		volleys.append(shots[0])
		if bare:
			ship.shield = 1.0
			step(ship, 60)
			check(ship.velocity.length() > 12.0, "A recharging Grafter gets its speed back")
		retire(ship)
	check(is_equal_approx(speeds[0], 16.0) and is_equal_approx(speeds[1], 8.0), "Breaking the shield halves the Grafter's speed")
	check(volleys[0] == 5 and volleys[1] == 3, "Breaking the shield halves the Grafter's fire rate")
	var guard := spawn("Grafter", 703)
	pilot.position = guard.position + Vector3.FORWARD * 180.0
	var rock := boulder(guard.position + Vector3.FORWARD * 90.0)
	step(guard, 1)
	check(guard.tactics.sidestep > 0.0 and pilot.hull == pilot.max_hull, "A blocked Grafter looks for another angle")
	rock.free()
	retire(guard)


func boulder(at: Vector3) -> StaticBody3D:
	var rock := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	shape.shape.radius = 6.0
	rock.add_child(shape)
	rock.position = at
	arena.add_child(rock)
	return rock


func custodian() -> void:
	var ship := spawn("Custodian", 704)
	var home := ship.position
	pilot.position = home + Vector3.FORWARD * 240.0
	var shots: Array[int] = []
	var clock := [0]
	ship.fired.connect(func(_from: Vector3, _to: Vector3, _hostile: bool) -> void: shots.append(clock[0]))
	step(ship, 1)
	check(ship.blooming, "Custodian warns as soon as it has a shot")
	step(ship, 30) # It may coast to a stop first.
	var post := ship.position
	for tick in range(31, 60 * 6):
		clock[0] = tick
		step(ship, 1)
		if ship.blooming:
			check(ship.position.is_equal_approx(post), "Custodian stands still from warning to last shot")
		else:
			check(shots.size() == 3, "Custodian closes after exactly three shots")
			break
	check(shots.size() == 3 and absi(shots[0] - 120) <= 1, "The first shot comes two seconds after the warning")
	check(shots.size() == 3 and absi(shots[2] - shots[0] - 48) <= 2, "The burst keeps its 0.4 second beat")
	var closed := 0
	while not ship.blooming and closed < 600:
		closed += 1
		step(ship, 1)
	check(absi(closed - 168) <= 1 and shots.size() == 3, "A 2.8 second reload separates the warnings")

	# Each cancel rule, one shot into the burst.
	var other := Pilot.new()
	other.render_enabled = false
	other.map_id = pilot.map_id
	other.position = pilot.position + Vector3.RIGHT * 20.0
	arena.add_child(other)
	for rule: String in ["cover", "range", "another pilot"]:
		pilot.position = ship.position + Vector3.FORWARD * 200.0
		pilot.reset_health()
		ship.reset_encounter()
		shots.clear()
		while shots.is_empty() and clock[0] < 10000:
			clock[0] += 1
			step(ship, 1)
		check(ship.blooming and shots.size() == 1, "Custodian is mid-burst before losing its target to " + rule)
		var rock: StaticBody3D
		var target := pilot
		match rule:
			"cover": rock = boulder(ship.position + Vector3.FORWARD * 90.0)
			"range": pilot.position = ship.position + Vector3.FORWARD * 300.0
			"another pilot": target = other
		var held := ship.position
		step(ship, 1, target)
		check(not ship.blooming, "Custodian closes when it loses its target to " + rule)
		check(ship.tactics.sidestep == 0.0, "Custodian never hunts for an angle around " + rule)
		if rule == "cover":
			step(ship, 120)
			check(shots.size() == 1 and ship.position.distance_to(held) < 1.0, "Cover keeps a Custodian silent and in place")
			rock.free()
		elif rule == "range":
			pilot.position = ship.position + Vector3.FORWARD * 200.0
		for tick in 110:
			step(ship, 1, target)
		check(shots.size() == 1, "A new two-second warning follows losing a target to " + rule)
		for tick in 60:
			step(ship, 1, target)
		check(shots.size() > 1, "Custodian fires again after that warning")
	other.free()

	# The leash margin may not drag an open Custodian home.
	ship.reset_encounter()
	ship.position = home + Vector3.FORWARD * (float(ship.tuning()["leash"]) - 1.0)
	pilot.position = ship.position + Vector3.FORWARD * 200.0
	pilot.reset_health()
	var edge := ship.position
	step(ship, 100)
	check(ship.blooming and ship.position.distance_to(edge) < 0.1, "Custodian holds its burst at the edge of its leash")
	var life := ship.life
	step(ship, 1, null)
	pilot.position = home + Vector3.FORWARD * 3000.0
	pilot.alive = false
	step(ship, 1, null)
	check(ship.returning and not ship.blooming and ship.life == life + 1, "Retreat closes the petals")
	pilot.alive = true
	retire(ship)
