class_name StationAssault
extends RefCounted
## Server-owned recurring assault on Outpost 01. A warning deploys three defense
## emitters outside the station's protected zone. Alien waves follow marked lanes
## to them, some hunting pilots and some bombarding the emitters, and a command
## ship ends the event. Attackers never enter the protected zone, so docking,
## repair, launch and the introductory chapters keep working throughout.
## The run is session state; a server restart drops it without payment.
## Every number here is a provisional playtesting value.

const BOSS := "Harbinger"
const DRONE := "Shield Drone"
## Attackers use their own M1 identities, away from patrols and interceptors.
const FIRST_SLOT := 20
const POOL := {BOSS: 1, DRONE: 6, "Heavy": 3, "Sentinel": 6, "Scout": 9}

const FIRST_DELAY := 1200.0
const RECURRENCE := 3600.0
const WARNING := 180.0
const PREVIEW_WARNING := 30.0
## Extra time after the countdown for a pilot to launch before the fleet leaves.
const HOLD := 60.0
const INTERVAL := 15.0
const AFTERMATH := 20.0
## How long an assault waits, frozen, when its last eligible pilot disconnects.
const ABANDON := 120.0
const SETBACK := 600.0

## Pilots near the outpost count toward a wave's size, up to the cap.
const DEFENSE_RADIUS := 1500.0
const PILOT_CAP := 5
## Unit types scale by half their base count per extra pilot; the boss's
## durability scales faster because only its health stands between the pilots.
const UNIT_SCALE := 0.5
const BOSS_SCALE := 0.75

const WAVES: Array[Dictionary] = [
	{"title": "SCOUT SCREEN", "weight": 0.15, "lanes": 1, "units": {"Scout": 3}},
	{"title": "SENTINEL PUSH", "weight": 0.2, "lanes": 2, "units": {"Sentinel": 2, "Scout": 2}},
	{"title": "HEAVY ESCALATION", "weight": 0.25, "lanes": 2, "units": {"Heavy": 1, "Sentinel": 1, "Scout": 2}},
	{"title": "COMMAND SHIP", "weight": 0.4, "lanes": 1, "units": {BOSS: 1, "Sentinel": 1}},
]
const DRONES := 3

## Emitters sit farther out than any attacker's reach into the protected zone.
const EMITTERS: Array[Dictionary] = [
	{"name": "ALPHA", "position": Vector3(-40, 190, -290), "outward": Vector3(0.1, 0.5, -0.86)},
	{"name": "BRAVO", "position": Vector3(330, 60, 60), "outward": Vector3(0.97, 0.15, 0.18)},
	{"name": "CHARLIE", "position": Vector3(-390, 20, 110), "outward": Vector3(-0.95, 0.1, 0.3)},
]
const INTEGRITY := 1200.0
## Share of full integrity a surviving emitter recovers after each wave.
const FIELD_REPAIR := 0.25
## Integrity per second while bombarding, for a wave sized for one pilot.
const SIEGE := {"Scout": 1.5, "Sentinel": 5.0, "Heavy": 12.0, BOSS: 8.0}
const VOLLEY := 2.0
## A wave left standing presses harder, so an ignored assault still ends.
const PATIENCE := 240.0
const PRESSURE := 30.0
const LANCE_INTERVAL := 5.0
## Attackers hold this far outside their emitter and may chase within the tether.
const HOLD_DISTANCE := 150.0
const TETHER := 460.0
## Attackers keep their own anchor at least this far from the outpost.
const STATION_CLEARANCE := 300.0

const REWARD := {"credits": 60000, "research": 4, "x4": 5000}
## Credit share paid when the outpost loses its emitters or the fleet withdraws.
const DEFEAT_SHARE := 0.25
## A wave is credited for this fraction of one pilot's even share of its health.
const CONTRIBUTION := 0.25

const REPAIR_RADIUS := 70.0
const REPAIR_SPEED := 15.0
const REPAIR_SECONDS := 6.0

# The owning SessionCombat. Typed as Node because the RPC compatibility test
# recompiles SessionCombat's source without its class_name.
var combat: Node
# "": idle; warning; fighting; interval; then victory, defeat or withdrawn.
var phase := ""
var clock := 0.0
# Eligible online time until the next warning.
var timer := FIRST_DELAY
var wave := -1
var pilots := 1
var empty_clock := 0.0
var held := 0.0
var integrity: Array[float] = []
var order: Array[int] = []
var lanes: Array[int] = []
# Current attackers by alien ID: alien, lane, role, offset and last seen health.
var units: Dictionary[int, Dictionary] = {}
var boss_stage := 0
var announced_phase := 1
var lance_clock := 0.0
var wave_clock := 0.0
var wave_health := 0.0
# Contribution, keyed by persistent pilot identity.
var dealt: Dictionary[String, float] = {}
var credited: Dictionary[String, Array] = {}
var payouts: Dictionary[String, String] = {}
# Notices for contributors who were offline when the event was paid.
var absent: Dictionary[String, String] = {}
# Preview pilots may defend before their story unlocks the event.
var volunteers: Dictionary[String, bool] = {}
var setback := 0.0
var repaired: Array[float] = [0.0, 0.0, 0.0]
var publish_clock := 0.0
var spawn_clock := 0.0
# Eligible ships this tick, for SessionCombat.choose_target.
var defenders: Dictionary[Pilot, int] = {}
var rng := RandomNumberGenerator.new()


func _init(owner: Node) -> void:
	combat = owner
	rng.randomize()


# --- Shared by server and client ---------------------------------------------

## The alien type of an attacker slot, or "" for any other identity.
static func slot_kind(id: int) -> String:
	var index := id - FIRST_SLOT
	if index < 0:
		return ""
	for kind: String in POOL:
		if index < int(POOL[kind]):
			return kind
		index -= int(POOL[kind])
	return ""


static func owns(alien: Alien) -> bool:
	return alien.map_id == 0 and alien.alien_id >= FIRST_SLOT


static func slots(kind: String) -> Array[int]:
	var result: Array[int] = []
	var id := FIRST_SLOT
	for other: String in POOL:
		for index in int(POOL[other]):
			if other == kind:
				result.append(id)
			id += 1
	return result


## The flagship is unique; other attackers count within their own kind.
static func contact_name(enemy: Alien) -> String:
	if not owns(enemy):
		return "%s %d" % [enemy.kind, enemy.alien_id % 100 + 1]
	return enemy.kind if enemy.kind == BOSS else "%s %d" % [enemy.kind, slots(enemy.kind).find(enemy.alien_id) + 1]


static func create_slot(sector: Sector, id: int) -> Alien:
	var enemy := sector.create_alien(0, id, slot_kind(id))
	enemy.simulation_authority = sector.dedicated_server
	enemy.damaged.connect(sector.session.combat.record_damage)
	GateRun.dormant(enemy)
	return enemy


static func clear_slots(sector: Sector) -> void:
	for enemy: Alien in sector.world_aliens.values():
		if not owns(enemy):
			continue
		if sector.target == enemy:
			sector.select_target(null)
		if sector.wingman != null and sector.wingman.brain.enemy == enemy:
			sector.wingman.brain.enemy = null
		sector.world_aliens.erase(enemy.alien_id)
		sector.map_rosters[0].erase(enemy.alien_id)
		sector.aliens.erase(enemy.alien_id)
		GateRun.dormant(enemy)
		enemy.queue_free()


static func unit_scale(count: int) -> float:
	return 1.0 + UNIT_SCALE * (clampi(count, 1, PILOT_CAP) - 1)


static func boss_scale(count: int) -> float:
	return 1.0 + BOSS_SCALE * (clampi(count, 1, PILOT_CAP) - 1)


static func wave_counts(index: int, count: int) -> Dictionary:
	var result := {}
	for kind: String in WAVES[index]["units"]:
		var base: int = WAVES[index]["units"][kind]
		result[kind] = 1 if kind == BOSS else mini(POOL[kind], roundi(base * unit_scale(count)))
	return result


static func drone_count(count: int) -> int:
	return mini(POOL[DRONE], roundi(DRONES * unit_scale(count)))


static func reward_for(share: float, won: bool) -> Dictionary:
	if share <= 0.0:
		return {}
	if not won:
		return {"credits": roundi(REWARD["credits"] * share * DEFEAT_SHARE), "research": 0, "x4": 0, "item": ""}
	return {"credits": roundi(REWARD["credits"] * share), "research": maxi(1, roundi(REWARD["research"] * share)),
		"x4": roundi(REWARD["x4"] * share), "item": ""}


static func reward_text(reward: Dictionary) -> String:
	var text := "+%s CR" % StationShop.credits_text(reward["credits"])
	if int(reward["research"]) > 0:
		text += ", +%d RP" % reward["research"]
	if int(reward["x4"]) > 0:
		text += ", +%s Pulse IV" % StationShop.credits_text(reward["x4"])
	return text


## Seconds left in a published countdown, counted locally from its receipt.
static func countdown(state: Dictionary, field: String = "countdown") -> float:
	var seconds := float(state.get(field, -1.0))
	if seconds < 0.0 or state.get("frozen", false):
		return seconds
	return maxf(0.0, seconds - (Time.get_ticks_msec() - int(state.get("received", 0))) / 1000.0)


## Whether this pilot takes part. Recruits still in the introductory chapters
## see the ships but get no event interface, warnings or music.
static func involved(state: Dictionary) -> bool:
	return state.get("active", false) and not state.get("recruit", true)


## One line for the station console, or "" when nothing is happening.
static func notice(state: Dictionary) -> String:
	if not involved(state):
		return ""
	match state["phase"]:
		"warning":
			return "Outpost 01 comes under attack in %s. Resupply, then launch to defend the emitters." % clock_text(countdown(state))
		"fighting", "interval":
			return "Outpost 01 is under attack. Wave %d of %d. Launch to defend the emitters." % [maxi(1, state["wave"]), WAVES.size()]
	return ""


static func clock_text(seconds: float) -> String:
	var whole := ceili(maxf(0.0, seconds))
	return "%d:%02d" % [whole / 60, whole % 60]


# --- Server state -------------------------------------------------------------

func sector() -> Sector:
	return combat.session.sector


func key(id: int) -> String:
	return combat.session.pilot_ids.get(id, "peer%d" % id)


func active() -> bool:
	return not phase.is_empty()


func reset() -> void:
	clear_slots(sector())
	setback = 0.0
	stop()
	timer = FIRST_DELAY
	absent.clear()


## Ends a run and frees its attackers. Their identities stay reserved.
func stop() -> void:
	phase = ""
	clock = 0.0
	wave = -1
	held = 0.0
	empty_clock = 0.0
	boss_stage = 0
	units.clear()
	lanes.clear()
	dealt.clear()
	credited.clear()
	payouts.clear()
	# A preview pilot also gets to repair what they lost.
	if setback <= 0.0:
		volunteers.clear()
	defenders.clear()


## Pilots who finished or skipped the introductory chapters defend the outpost.
func eligible(id: int) -> bool:
	var pilot_id := key(id)
	var pilot: Dictionary = combat.session.store.pilots.get(pilot_id, {})
	return volunteers.has(pilot_id) or (not pilot.is_empty()
		and int(Story.state(pilot["equipment"])["step"]) >= Story.chapter_start(2))


func hunts(alien: Alien) -> bool:
	return units.has(alien.alien_id) and units[alien.alien_id]["role"] in ["hunter", "flagship"]


func defends(ship: Pilot) -> bool:
	return defenders.has(ship)


func in_defense(ship: Pilot) -> bool:
	return ship.map_id == 0 and not ship.get_meta("docked", false) and ship.position.distance_to(Sector.STATION_POSITION) <= DEFENSE_RADIUS


## Pilots whose presence sizes the next wave.
func participants() -> int:
	var count := 0
	for ship: Pilot in defenders:
		if in_defense(ship):
			count += 1
	return count


func open_blocker() -> String:
	return "An assault on Outpost 01 is already under way." if active() else ""


## `volunteer` is a preview pilot who may defend before their story allows it.
func start(warning: float = WARNING, volunteer: String = "") -> void:
	setback = 0.0
	stop()
	if not volunteer.is_empty():
		volunteers[volunteer] = true
	phase = "warning"
	clock = warning
	integrity.assign([INTEGRITY, INTEGRITY, INTEGRITY])
	choose_lanes()
	refresh_defenders()
	publish()
	for id: int in combat.records:
		if eligible(id):
			combat.message(id, "Alien fleet inbound to Outpost 01. First wave in %s." % clock_text(warning))
		else:
			combat.message(id, "Alien fleet inbound. Defense pilots will handle it. Attackers leave recruits alone, so carry on.")


## Attack the least crowded approaches first, so patrols rarely join a wave.
func choose_lanes() -> void:
	order.assign([0, 1, 2])
	for index in range(2, 0, -1):
		var other := rng.randi_range(0, index)
		var held_lane := order[index]
		order[index] = order[other]
		order[other] = held_lane
	var crowd: Array[int] = [0, 0, 0]
	for alien: Alien in sector().map_rosters[0].values():
		if alien.alive and not owns(alien):
			for lane in EMITTERS.size():
				if alien.home_position.distance_to(EMITTERS[lane]["position"]) < 450.0:
					crowd[lane] += 1
	var shuffled := order.duplicate()
	order.sort_custom(func(a: int, b: int) -> bool:
		return shuffled.find(a) < shuffled.find(b) if crowd[a] == crowd[b] else crowd[a] < crowd[b])


## The wave's marked lanes: a rotating choice among emitters still online.
func wave_lanes(index: int) -> Array[int]:
	var first: int = [0, 1, 0, 2][index]
	var result: Array[int] = []
	for step in order.size():
		var lane := order[(first + step) % order.size()]
		if integrity[lane] > 0.0 and result.size() < int(WAVES[index]["lanes"]):
			result.append(lane)
	return result


func refresh_defenders() -> void:
	defenders.clear()
	for id: int in combat.session.ships:
		if eligible(id):
			defenders[combat.session.ships[id]] = id


func tick(delta: float) -> void:
	if not sector().dedicated_server:
		return
	refresh_defenders()
	if setback > 0.0 and not active():
		tick_setback(delta)
	if not active():
		# Personal progress commissions the shared defenses, so read the shared state.
		if sector().construction[0] >= 2 and not defenders.is_empty() and not combat.gate.active:
			timer -= delta
			if timer <= 0.0:
				start()
		return
	if phase in ["victory", "defeat", "withdrawn"]:
		clock -= delta
		if clock <= 0.0:
			close()
		return
	if defenders.is_empty():
		# Nobody who defends is online: no damage, no progress, then no event.
		if empty_clock == 0.0:
			publish()
		empty_clock += delta
		if empty_clock >= ABANDON:
			finish_event("withdrawn")
		return
	if empty_clock > 0.0:
		empty_clock = 0.0
		publish()
	match phase:
		"warning": tick_warning(delta)
		"interval":
			clock -= delta
			if clock <= 0.0:
				start_wave(wave + 1)
		"fighting": tick_fight(delta)


func tick_warning(delta: float) -> void:
	# Spread scene work for the attackers over the countdown.
	spawn_clock += delta
	if spawn_clock >= 0.25:
		spawn_clock = 0.0
		prepare_slot()
	if clock > 0.0:
		clock = maxf(0.0, clock - delta)
		return
	if participants() > 0:
		start_wave(0)
		return
	if held == 0.0:
		for ship: Pilot in defenders:
			combat.message(defenders[ship], "The attackers are here and nobody is defending. Launch within %d seconds or they pass by." % int(HOLD))
		held += delta
		publish()
	held += delta
	if held >= HOLD:
		finish_event("withdrawn")


func prepare_slot() -> void:
	var expected := clampi(defenders.size(), 1, PILOT_CAP)
	for kind: String in POOL:
		var needed := drone_count(expected) if kind == DRONE else 0
		for index in WAVES.size():
			needed = maxi(needed, int(wave_counts(index, expected).get(kind, 0)))
		for id in slots(kind).slice(0, needed):
			if not sector().world_aliens.has(id):
				create_slot(sector(), id)
				return


func start_wave(index: int) -> void:
	wave = index
	phase = "fighting"
	clock = 0.0
	# The wave keeps this size however many pilots join or leave during it.
	pilots = clampi(participants(), 1, PILOT_CAP)
	lanes = wave_lanes(index)
	units.clear()
	dealt.clear()
	wave_health = 0.0
	wave_clock = 0.0
	lance_clock = 0.0
	boss_stage = 0
	announced_phase = 1
	var counts := wave_counts(index, pilots)
	var parts: PackedStringArray = []
	var names: PackedStringArray = []
	for lane in lanes:
		names.append(EMITTERS[lane]["name"])
	for kind: String in counts:
		for number in int(counts[kind]):
			var role := "siege"
			if kind == BOSS:
				role = "flagship"
			elif (kind == "Scout" and number % 3 != 0) or counts.has(BOSS):
				role = "hunter"
			deploy(slots(kind)[number], lanes[number % lanes.size()], role, number)
		parts.append("%d %s%s" % [counts[kind], kind, "s" if counts[kind] != 1 else ""])
	if counts.has(BOSS):
		boss_stage = 1
		var boss := flagship()
		boss.max_hull = float(boss.tuning()["hull"]) * boss_scale(pilots)
		boss.max_shield = float(boss.tuning()["shield"]) * boss_scale(pilots)
		boss.shield_absorption = 1.0
		boss.reset_health()
	for id: int in units:
		remember_health(id)
		wave_health += units[id]["health"]
	broadcast("Wave %d of %d on %s: %s." % [wave + 1, WAVES.size(), " and ".join(names), ", ".join(parts)])
	publish()


func remember_health(id: int) -> void:
	var alien: Alien = units[id]["alien"]
	units[id]["health"] = alien.hull + alien.shield


func deploy(id: int, lane: int, role: String, number: int) -> Alien:
	var alien: Alien = sector().world_aliens.get(id)
	if alien == null:
		alien = create_slot(sector(), id)
	var outward: Vector3 = EMITTERS[lane]["outward"].normalized()
	var across := outward.cross(Vector3.UP).normalized()
	var above := across.cross(outward)
	var column := (number % 5 + 1) / 2 * (1 if number % 2 == 0 else -1)
	var offset := across * column * 38.0 + above * (floori(number / 5.0) * 34.0 + (18.0 if alien.kind == "Scout" else -14.0))
	if role == "flagship":
		offset = Vector3.ZERO
	# Slower hulls enter closer in, so a wave arrives together.
	var approach := clampf(float(alien.tuning()["speed"]) * 18.0, 260.0, 540.0)
	var point: Vector3 = EMITTERS[lane]["position"] + outward * (HOLD_DISTANCE + approach) + offset
	place(alien, point, EMITTERS[lane]["position"])
	units[id] = {"alien": alien, "lane": lane, "role": role, "offset": offset + outward * HOLD_DISTANCE, "health": 0.0, "volley": 1.0 + number * 0.3}
	return alien


func place(alien: Alien, point: Vector3, facing: Vector3) -> void:
	alien.home_position = point
	alien.position = point
	alien.patrol_time = 0.0
	alien.returning = false
	alien.reset_encounter()
	alien.look_at(facing, Vector3.UP if absf(point.direction_to(facing).y) < 0.95 else Vector3.RIGHT)


func flagship() -> Alien:
	for unit: Dictionary in units.values():
		if unit["role"] == "flagship":
			return unit["alien"]
	return null


func remaining() -> int:
	var count := 0
	for unit: Dictionary in units.values():
		if unit["alien"].alive:
			count += 1
	return count


func drones_left() -> int:
	var count := 0
	for unit: Dictionary in units.values():
		if unit["role"] == "drone" and unit["alien"].alive:
			count += 1
	return count


func tick_fight(delta: float) -> void:
	wave_clock += delta
	tick_flagship(delta)
	for id: int in units:
		if units[id]["alien"].alive:
			steer(units[id], delta)
		remember_health(id)
	if integrity.max() <= 0.0:
		finish_event("defeat")
		return
	if remaining() == 0:
		clear_wave()
		return
	publish_clock += delta
	if publish_clock >= 0.5:
		publish()


## The barrier phases never rely on timing: shield down, drones down, hull down.
func tick_flagship(delta: float) -> void:
	var boss := flagship()
	if boss == null or not boss.alive:
		return
	# Damage dealt to the command ship lasts between sorties.
	boss.time_since_hit = 0.0
	if boss_stage == 1 and boss.shield <= 0.0:
		boss_stage = 2
		boss.shield = boss.max_shield
		boss.set_meta("barrier", true)
		for index in drone_count(pilots):
			var id := slots(DRONE)[index]
			var drone := deploy(id, units[boss.alien_id]["lane"], "drone", index)
			place(drone, boss.position + orbit(index, drone.patrol_time), boss.position)
			remember_health(id)
			wave_health += units[id]["health"]
		broadcast("The Harbinger raises a barrier. Destroy the shield drones feeding it.")
		publish()
	elif boss_stage == 2:
		boss.shield = boss.max_shield
		if drones_left() == 0:
			boss_stage = 3
			boss.set_meta("barrier", false)
			boss.shield_absorption = 0.0
			broadcast("Barrier down. The Harbinger's hull is exposed.")
			publish()
	if boss_stage == 3:
		boss.shield = 0.0
	# Its laser pattern changes with its condition; see AlienTactics.boss.
	if boss.tactics.phase > announced_phase and boss_stage != 2:
		announced_phase = boss.tactics.phase
		broadcast("%s: %s" % [BOSS, boss.tactics.warning(BOSS)])
	# Its siege lance threatens the emitter whatever its lasers are doing.
	lance_clock += delta
	var lane := target_lane(units[boss.alien_id])
	if lane >= 0 and lance_clock >= LANCE_INTERVAL and boss.position.distance_to(EMITTERS[lane]["position"]) <= boss.laser_range:
		lance_clock = 0.0
		bombard(boss, lane, float(SIEGE[BOSS]) * LANCE_INTERVAL)


func orbit(index: int, time: float) -> Vector3:
	return Vector3(1, 0.25, 0).normalized().rotated(Vector3.UP, index * TAU / drone_count(pilots) + time * 0.35) * 85.0


## The lane's own emitter while it stands, then the nearest one online.
func target_lane(unit: Dictionary) -> int:
	if integrity[unit["lane"]] > 0.0:
		return unit["lane"]
	var best := -1
	for lane in EMITTERS.size():
		if integrity[lane] > 0.0 and (best < 0 or unit["alien"].position.distance_squared_to(EMITTERS[lane]["position"]) < unit["alien"].position.distance_squared_to(EMITTERS[best]["position"])):
			best = lane
	return best


## Attackers fly themselves; the assault only moves the home they patrol. This
## runs after Alien.fly, whose own rules decide engagement, aim and retreat.
func steer(unit: Dictionary, delta: float) -> void:
	var alien: Alien = unit["alien"]
	var lane := target_lane(unit)
	if lane < 0:
		return
	var emitter: Vector3 = EMITTERS[lane]["position"]
	var goal := emitter + (unit["offset"] as Vector3)
	if lane != unit["lane"]:
		goal = emitter + EMITTERS[lane]["outward"].normalized() * HOLD_DISTANCE + (unit["offset"] as Vector3) * 0.3
	var speed := float(alien.tuning()["speed"])
	# A broken pursuit resumes the attack instead of an invulnerable trip home.
	if alien.returning:
		alien.returning = false
		alien.home_position = alien.position.move_toward(goal, minf(speed, float(alien.tuning()["leash"]) * 0.5))
	alien.recovery_time = 0.0
	if unit["role"] == "drone":
		var boss := flagship()
		if boss != null and boss.alive:
			alien.home_position = boss.position + orbit(slots(DRONE).find(alien.alien_id), alien.patrol_time)
		return
	if alien.engaged:
		# Follow a fight around the emitter without letting pilots lead it away.
		if alien.position.distance_to(alien.home_position) > 100.0:
			alien.home_position = alien.home_position.move_toward(anchor(alien.position, emitter), speed * delta)
		return
	if unit["role"] == "hunter":
		var prey := nearest_defender(alien.position, emitter)
		if prey != null:
			goal = anchor(prey.position, emitter)
	alien.home_position = alien.home_position.move_toward(goal, speed * 0.9 * delta)
	# An attacker held up by a rock stays inside its leash, where shots still count.
	alien.home_position = alien.position + (alien.home_position - alien.position).limit_length(float(alien.tuning()["leash"]) * 0.5)
	if alien.position.distance_to(emitter) > alien.laser_range:
		return
	var line := alien.position.direction_to(emitter)
	alien.global_basis = alien.global_basis.slerp(Basis.looking_at(line, Vector3.UP if absf(line.y) < 0.95 else Vector3.RIGHT), minf(1.0, delta * 8.0)).orthonormalized()
	unit["volley"] -= delta
	if unit["volley"] <= 0.0 and unit["role"] != "flagship":
		unit["volley"] = VOLLEY
		bombard(alien, lane, float(SIEGE[alien.kind]) * VOLLEY)


## A chase stays near its emitter and clear of the protected zone.
func anchor(point: Vector3, emitter: Vector3) -> Vector3:
	point = emitter + (point - emitter).limit_length(TETHER)
	var offset := point - Sector.STATION_POSITION
	return point if offset.length() >= STATION_CLEARANCE else Sector.STATION_POSITION + offset.normalized() * STATION_CLEARANCE


func nearest_defender(from: Vector3, emitter: Vector3) -> Pilot:
	var best: Pilot = null
	for ship: Pilot in defenders:
		if not ship.alive or not in_defense(ship) or SectorMaps.protected(ship) or ship.position.distance_to(emitter) > TETHER * 1.5:
			continue
		if best == null or ship.position.distance_squared_to(from) < best.position.distance_squared_to(from):
			best = ship
	return best


func pressure() -> float:
	return 1.0 + maxf(0.0, wave_clock - PATIENCE) / PRESSURE


func bombard(alien: Alien, lane: int, amount: float) -> void:
	alien.fired.emit(alien.global_position - alien.global_basis.z * 3.0, EMITTERS[lane]["position"], true)
	# Bigger groups face more attackers, not a faster siege.
	integrity[lane] = maxf(0.0, integrity[lane] - amount * pressure() / unit_scale(pilots))
	if integrity[lane] <= 0.0:
		combat.session.map_event("show_explosion", [EMITTERS[lane]["position"], 30.0], 0)
		var standing := integrity.filter(func(value: float) -> bool: return value > 0.0).size()
		broadcast("Emitter %s is offline. %s" % [EMITTERS[lane]["name"], "%d left." % standing if standing > 0 else "The defense line has fallen."])
		publish()


## Called for every hit on an alien. `id` is null for the offline AI wingman.
func damaged(alien: Alien, id: Variant) -> void:
	if not units.has(alien.alien_id):
		return
	var unit := units[alien.alien_id]
	var amount := float(unit["health"]) - alien.hull - alien.shield
	unit["health"] = alien.hull + alien.shield
	# Shots into the raised barrier achieve nothing and earn nothing.
	if id == null or amount <= 0.0 or (unit["role"] == "flagship" and boss_stage == 2):
		return
	# Recruits keep ordinary bounties; an event payout would skip their first upgrades.
	if not eligible(id):
		return
	dealt[key(id)] = dealt.get(key(id), 0.0) + amount


func clear_wave() -> void:
	var needed := wave_health / pilots * CONTRIBUTION
	for pilot_id: String in dealt:
		if dealt[pilot_id] >= needed:
			if not credited.has(pilot_id):
				credited[pilot_id] = []
			credited[pilot_id].append(wave)
	if wave >= WAVES.size() - 1:
		finish_event("victory")
		return
	for lane in integrity.size():
		if integrity[lane] > 0.0:
			integrity[lane] = minf(INTEGRITY, integrity[lane] + INTEGRITY * FIELD_REPAIR)
	phase = "interval"
	clock = INTERVAL
	for ship: Pilot in defenders:
		var id := defenders[ship]
		combat.message(id, "Wave %d repelled%s. Next wave in %d seconds." % [wave + 1,
			", contribution logged" if credited.get(key(id), []).has(wave) else "", int(INTERVAL)])
	# The coming wave's directions are marked while pilots regroup.
	lanes = wave_lanes(wave + 1)
	publish()


## Pays every contributor in one saved transaction, including those offline.
func finish_event(outcome: String) -> void:
	for unit: Dictionary in units.values():
		if unit["alien"].alive:
			GateRun.dormant(unit["alien"])
	units.clear()
	phase = outcome
	clock = AFTERMATH
	timer = RECURRENCE
	lanes.clear()
	var session: FlightSession = combat.session
	var rewards := {}
	for pilot_id: String in credited:
		var share := 0.0
		for index: int in credited[pilot_id]:
			share += float(WAVES[index]["weight"])
		if session.store.pilots.has(pilot_id):
			rewards[pilot_id] = reward_for(share, outcome == "victory")
			payouts[pilot_id] = reward_text(rewards[pilot_id])
	if not rewards.is_empty() and not session.store.reward_gate(rewards):
		session.stop_for_save_failure()
		return
	if outcome == "defeat":
		setback = SETBACK
		repaired.assign([0.0, 0.0, 0.0])
	var headline: String = {"victory": "Outpost 01 held. The command ship is destroyed.",
		"defeat": "The defense line fell. The Outpost relay is jammed until its emitters are repaired.",
		"withdrawn": "The alien fleet moved on. Outpost 01 is unharmed."}[outcome]
	var online: Array[String] = []
	for id: int in combat.records:
		var pilot_id := key(id)
		online.append(pilot_id)
		if rewards.has(pilot_id):
			var pilot: Dictionary = session.store.pilots[pilot_id]
			combat.records[id]["credits"] = pilot["credits"]
			session.ships[id].ammo = pilot["ammo"].duplicate()
			combat.publish_inventory(id)
		if eligible(id):
			combat.message(id, headline + (" Your share: %s." % payouts[pilot_id] if payouts.has(pilot_id) else ""))
	for pilot_id: String in rewards:
		if pilot_id not in online:
			absent[pilot_id] = "%s Your share: %s." % [headline, payouts[pilot_id]]
	publish()


func close() -> void:
	clear_slots(sector())
	stop()
	publish()


## Any pilot can shorten a setback by holding near each wrecked emitter.
func tick_setback(delta: float) -> void:
	setback = maxf(0.0, setback - delta)
	var working := false
	for lane in EMITTERS.size():
		if repaired[lane] >= 1.0:
			continue
		for ship: Pilot in combat.session.ships.values():
			if in_defense(ship) and ship.alive and ship.velocity.length() <= REPAIR_SPEED and ship.position.distance_to(EMITTERS[lane]["position"]) <= REPAIR_RADIUS:
				repaired[lane] = minf(1.0, repaired[lane] + delta / REPAIR_SECONDS)
				working = true
				break
	if repaired.min() >= 1.0:
		setback = 0.0
	if setback <= 0.0:
		broadcast("Emitters repaired. The Outpost relay is back online.")
		publish()
	elif working:
		publish_clock += delta
		if publish_clock >= 0.25 or repaired.max() >= 1.0 and publish_clock >= 0.1:
			publish()


func broadcast(text: String) -> void:
	for ship: Pilot in defenders:
		combat.message(defenders[ship], text)


## A joining or reconnecting pilot gets the current event and any missed payment.
func joined(id: int) -> void:
	refresh_defenders()
	publish_to(id, summary())
	if absent.has(key(id)):
		combat.message(id, "While you were away: " + absent[key(id)])
		absent.erase(key(id))


func summary() -> Dictionary:
	var levels := PackedFloat32Array()
	for lane in EMITTERS.size():
		levels.append(integrity[lane] / INTEGRITY if active() and integrity.size() > lane else 0.0)
	var data := {"active": active(), "phase": phase, "setback": setback if setback > 0.0 else -1.0,
		"emitters": levels, "repaired": PackedFloat32Array(repaired)}
	if not active():
		return data
	data.merge({"countdown": clock if phase in ["warning", "interval"] else -1.0, "holding": held > 0.0 and phase == "warning",
		"frozen": empty_clock > 0.0, "wave": wave + 1, "lanes": PackedByteArray(lanes if not lanes.is_empty() else (wave_lanes(0) if phase == "warning" else [])),
		"left": remaining(), "pilots": pilots})
	var boss := flagship()
	if boss != null:
		data["boss"] = {"stage": boss_stage, "drones": drones_left(), "hull": boss.max_hull, "shield": boss.max_shield}
	return data


func publish_to(id: int, common: Dictionary) -> void:
	var data := common.duplicate()
	data["recruit"] = not eligible(id)
	data["credit"] = credited.get(key(id), []).size()
	data["reward"] = payouts.get(key(id), "")
	combat.assault_state.rpc_id(id, data)


func publish() -> void:
	publish_clock = 0.0
	if not sector().dedicated_server:
		return
	var common := summary()
	for id: int in combat.records:
		publish_to(id, common)
