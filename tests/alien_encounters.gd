extends SceneTree
## Paired combat experiment. Run in a physics frame so move_and_slide uses
## exactly the server step even when thousands of ticks run without drawing.
const TestProfile := preload("res://tests/test_profile.gd")
const DT := 1.0 / 60.0
const STRATEGIES := ["hold", "rush", "orbit", "kite", "skilled", "skirmish"]
## Reacting pilots fly the orbit or kite course and answer what they can see.
const REACTING := {"skilled": "orbit", "skirmish": "kite"}
# Seconds from a visible commitment to the first changed input, per warning.
const REACTION_MIN := 0.28
const REACTION_MAX := 0.50
# A share of warnings goes unnoticed, as in a busy fight.
const LAPSE := 0.12
const GROUPS := [
	["Scout", "Scout"],
	["Heavy", "Scout", "Sentinel"],
	["Spireguard", "Shardling", "Shardling"],
	["Bulwark", "Husk", "Husk"],
	["Veilcaster", "Wisp", "Wisp"],
]

class RangeSector extends Sector:
	func _ready() -> void:
		# Empty firing range without scenery, networking, rewards or saves.
		set_physics_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)

var arena := RangeSector.new()
var session := FlightSession.new()
var combat := SessionCombat.new()


func _initialize() -> void:
	if TestProfile.guard(self):
		run.call_deferred()


func run() -> void:
	root.add_child(arena)
	session.sector = arena
	combat.session = session
	var args := OS.get_cmdline_user_args()
	await physics_frame
	if args.has("stress"):
		stress()
	else:
		simulate(int(args[0]) if not args.is_empty() else 32)
	combat.free()
	session.free()
	arena.free()
	quit()


func simulate(trials: int) -> void:
	var groups := []
	for kind: String in Alien.TYPES:
		groups.append([kind])
	groups.append_array(GROUPS)
	for kinds: Array in groups:
		for strategy: String in STRATEGIES:
			var wins := 0
			var losses := 0
			var total := Vector3.ZERO
			for i in trials:
				var result := fight(kinds, strategy, 74123 + i)
				wins += int(result.x > 0)
				losses += int(result.x < 0)
				total += result
			print("RESULT,%s,%s,%d,%d,%d,%.3f,%.3f" % ["+".join(kinds), strategy, trials, wins, losses, total.y / trials, total.z / trials])


# Isolate the combat pass at full Sylith occupancy. Keep every ship alive
# throughout. The separate ENet workload measures whole server ticks.
func stress() -> void:
	arena.loot = ResourceLoot.new()
	arena.add_child(arena.loot)
	var map := int(GalaxyGates.info("sylith").map)
	var origin := SectorMaps.origin(map)
	for id in 10:
		var pilot := Pilot.new()
		pilot.map_id = map
		pilot.render_enabled = false
		pilot.max_hull = 100000000
		arena.add_child(pilot)
		session.ships[id + 2] = pilot
	for sector_id: int in SectorMaps.MAPS:
		arena.map_rosters[sector_id] = {}
		var roster: Array = SectorMaps.MAPS[sector_id].aliens
		for i in roster.size():
			var ship := Alien.new()
			ship.kind = roster[i]
			ship.alien_id = sector_id * 100 + i
			ship.map_id = sector_id
			ship.render_enabled = false
			ship.position = SectorMaps.origin(sector_id) + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / roster.size()) * 210.0
			ship.home_position = ship.position
			arena.add_child(ship)
			arena.world_aliens[ship.alien_id] = ship
			arena.map_rosters[sector_id][ship.alien_id] = ship
			if sector_id != map and GalaxyGates.is_arena(sector_id):
				GateRun.dormant(ship)
	var samples: Array[int] = []
	var elapsed := 0
	for tick in 3900:
		# Every ship counts as attacked, so all of them also ready their heavy attack.
		for ship: Alien in arena.map_rosters[map].values():
			ship.last_attacker = session.ships[2 + ship.alien_id % 10]
		for id: int in session.ships:
			var pilot := session.ships[id]
			var radius := Vector3.RIGHT.rotated(Vector3.UP, TAU * id / 10 + tick * DT * 0.4) * 90.0
			pilot.position = origin + radius
			pilot.velocity = Vector3.UP.cross(radius) * 0.4
		var start := Time.get_ticks_usec()
		combat.tick(DT)
		var duration := Time.get_ticks_usec() - start
		if tick >= 300:
			samples.append(duration)
			elapsed += duration
	samples.sort()
	print("COMBAT_US mean=%.1f p50=%d p95=%d p99=%d max=%d" % [float(elapsed) / samples.size(), samples[1799], samples[3419], samples[3563], samples.back()])


func fit(pilot: Pilot, kinds: Array) -> void:
	var kind: String = kinds[0]
	var gear := Equipment.starter()
	if kinds.size() == 1 and kind == "Scout":
		Equipment.apply_stats(pilot, Equipment.stats(gear))
		return
	var tier := float(Alien.TYPES[kind]["hull"])
	var lasers := clampi(roundi(tier / (1200.0 if tier < 10000 else 3500.0)), 2, 15)
	gear = {"revision": 1, "active_ship": "starter", "ships": {"starter": "goliath"}, "items": {}}
	for i in 15:
		var slot := "generator%d" % (i + 1)
		gear.items[slot] = {"model": "sg3n-b02" if i < 13 else "g3n-7900", "ship": "starter", "slot": slot}
		if i < lasers:
			slot = "laser%d" % (i + 1)
			gear.items[slot] = {"model": "lf-3" if tier >= 10000 else "laser", "ship": "starter", "slot": slot}
	Equipment.apply_stats(pilot, Equipment.stats(gear))
	if tier >= 100000 or kinds.size() > 1 and tier >= 30000:
		pilot.ammo_type = "x4" if tier >= 100000 else "x2"
		pilot.ammo[pilot.ammo_type] = 10000


## Reads only what the warnings show: a committed line, its shape and a boss's
## wind-up. It never sees cooldowns, future aim or whether a dodge succeeded.
class Reflexes:
	var rng := RandomNumberGenerator.new()
	var seen: Dictionary[int, int] = {}
	var due: Array[Dictionary] = []
	var course := Vector3.ZERO
	var course_time := 0.0
	var rise := 1.0

	func watch(enemy: Alien, now: float) -> void:
		var vertical := false
		var hold := 0.8
		var mark := 0
		var boss := enemy.tactics.volley > 0 and not enemy.attack.busy()
		if boss:
			mark = -enemy.tactics.volley
			# Cross the sweep instead of running along it.
			vertical = absf(enemy.tactics.sweep_axis.y) < 0.5
			if enemy.tactics.phase == 1:
				vertical = false
			hold = 1.6
		elif enemy.attack.state == Alien.Attacks.LOCKED:
			mark = enemy.attack.sequence
			vertical = Alien.Attacks.info(enemy.kind)["attack"] == Alien.Attacks.FAN
		if mark == 0 or seen.get(enemy.alien_id, 0) == mark:
			return
		seen[enemy.alien_id] = mark
		if rng.randf() < LAPSE:
			return
		due.append({"at": now + rng.randf_range(REACTION_MIN, REACTION_MAX), "vertical": vertical, "hold": hold, "evade": not boss})

	## Returns the evasive input for this tick; `course` replaces the strafe.
	func act(pilot: Pilot, now: float, delta: float) -> bool:
		course_time -= delta
		if due.is_empty() or due[0]["at"] > now:
			return false
		var warning: Dictionary = due.pop_front()
		var drift := pilot.basis.inverse() * pilot.velocity
		if warning["vertical"]:
			rise = -signf(drift.y) if absf(drift.y) > 3.0 else -rise
			course = Vector3(0, rise, 0)
		else:
			# The shot leads the present course, so reverse across it.
			course = Vector3(-signf(drift.x) if absf(drift.x) > 3.0 else 1.0, 0, 0)
		course_time = warning["hold"]
		return warning["evade"]


func fight(kinds: Array, strategy: String, trial: int) -> Vector3:
	var rng := RandomNumberGenerator.new()
	rng.seed = trial
	var pilot := Pilot.new()
	pilot.render_enabled = false
	for map: int in SectorMaps.MAPS:
		if kinds[0] in SectorMaps.MAPS[map]["aliens"]:
			pilot.map_id = map
			break
	var origin := SectorMaps.origin(pilot.map_id) + Vector3(0, 420, 0)
	var roster := {}
	arena.map_rosters[pilot.map_id] = roster
	var enemies: Array[Alien] = []
	for kind: String in kinds:
		var enemy := Alien.new()
		enemy.map_id = pilot.map_id
		enemy.alien_id = pilot.map_id * 100 + SectorMaps.MAPS[pilot.map_id]["aliens"].find(kind)
		while roster.has(enemy.alien_id):
			enemy.alien_id += 1
		roster[enemy.alien_id] = enemy
		enemy.kind = kind
		enemy.render_enabled = false
		enemy.position = origin + Vector3.RIGHT * (0 if enemies.is_empty() else 95 if enemies.size() == 1 else -95)
		enemy.home_position = enemy.position
		enemy.rotation.y = rng.randf_range(-PI, PI)
		enemy.patrol_time = rng.randf_range(0, 30)
		arena.add_child(enemy)
		enemies.append(enemy)
	pilot.position = origin + Vector3(rng.randf_range(-40, 40), rng.randf_range(-60, 60), rng.randf_range(105, 295))
	arena.add_child(pilot)
	session.ships[1] = pilot
	fit(pilot, kinds)
	pilot.reset_health()
	var side := 1.0 if rng.randf() > 0.5 else -1.0
	var elapsed := 0.0
	var outcome := 0
	var reflexes: Reflexes = null
	if REACTING.has(strategy):
		reflexes = Reflexes.new()
		reflexes.rng.seed = trial * 7919
		strategy = REACTING[strategy]
	for tick in 60 * 65:
		var target := enemies[0]
		var offset := target.position - pilot.position
		var distance := offset.length()
		var movement := Vector3.ZERO
		match strategy:
			"rush": movement.z = -clampf((distance - 35.0) / 30.0, 0.0, 1.0)
			"orbit": movement = Vector3(side, 0, (155.0 - distance) / 45.0).limit_length()
			"kite": movement = Vector3(side * 0.35, 0, (285.0 - distance) / 24.0).limit_length()
		var evade := false
		if reflexes != null:
			evade = reflexes.act(pilot, elapsed, DT)
			if reflexes.course_time > 0.0:
				movement = Vector3(reflexes.course.x, reflexes.course.y, movement.z * 0.4).limit_length()
				if reflexes.course.x != 0.0:
					side = reflexes.course.x
		pilot.turn_toward(Basis.looking_at(offset, Vector3.RIGHT if absf(offset.normalized().y) > 0.98 else Vector3.UP).get_euler(), DT)
		pilot.fly_command(DT, movement, false, false, evade)
		arena.tick_radiation(pilot, DT)
		pilot.tick_combat(DT)
		for enemy in enemies:
			enemy.check_retreat(combat.choose_target(enemy))
		pilot.try_fire(target)
		elapsed += DT
		if not target.alive:
			enemies.pop_front()
			if enemies.is_empty():
				outcome = 1
				break
		for enemy in enemies:
			enemy.tick_combat(DT)
			enemy.fly(DT, combat.choose_target(enemy), Sector.STATION_POSITION)
			if reflexes != null:
				reflexes.watch(enemy, elapsed)
		if not pilot.alive:
			outcome = -1
			break
	var damage := 100.0 * (1.0 - (pilot.hull + pilot.shield) / (pilot.max_hull + pilot.max_shield))
	for enemy: Alien in roster.values():
		enemy.free()
	pilot.free()
	return Vector3(outcome, damage, elapsed)
