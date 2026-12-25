class_name Expedition
extends RefCounted
## Survey and field-work rules. A ledger checkpoint contains both personal
## events and their rewards. The public state is a projection of that ledger.

const S = preload("res://scripts/expedition_sites.gd")
const BLANK := {"signals": 0, "archive": 0, "intel": 0, "routes": [0, 0, 0, 0], "repairs": [0, 0, 0, 0]}
const HUB := 4
const BEACON := 5
const SEARCH := 6
const LEG_COUNT := 3
const ROUTES_PER_ATTACK := 2
const ADVANCED := 3
const SUPPLIES := {0: {}, 1: {"prometid": 18, "duranium": 12}, 2: {"promerium": 5}, 3: {"seprom": 2}, S.LAST_LIGHT: {"seprom": 4}}


static func empty_stages() -> PackedByteArray:
	var stages := PackedByteArray()
	stages.resize(SectorMaps.MAPS.size())
	return stages


# Legacy ledgers have four counters. Extend both only on the first M5 circuit.
static func counter(data: Dictionary, key: String, map: int) -> int:
	var slot := S.ledger_slot(map)
	return int(data[key][slot]) if slot < data[key].size() else 0


static func state(equipment: Dictionary) -> Dictionary:
	return equipment.get("expedition", BLANK)


static func valid(data: Variant) -> bool:
	if not data is Dictionary or data.size() != BLANK.size() + int(data.has("memories")) or not Skylab.integer(data.get("memories", 0), 0, 31):
		return false
	for field in ["archive", "signals"]:
		if not Skylab.integer(data.get(field), 0, 1048575):
			return false
	if not Skylab.integer(data.get("intel"), 0, 20) or (int(data["archive"]) & ~int(data["signals"])) != 0:
		return false
	for field in ["routes", "repairs"]:
		if not data.get(field) is Array or data[field].size() not in [4, S.HUBS.size()]:
			return false
		for value: Variant in data[field]:
			if not Skylab.integer(value, 0, PilotStore.MAX_CREDITS):
				return false
	if data["routes"].size() != data["repairs"].size():
		return false
	var count := 0
	for map: int in S.HUBS:
		var found := S.surveyed(data, map)
		if found < S.SLOTS and counter(data, "routes", map) > 0:
			return false
		count += found
	return count == data["intel"]


## Completed missions cannot be spent, traded or undone. No separate shared
## save can get ahead of the checkpoint that paid for a construction stage.
static func stages(pilots: Dictionary) -> PackedByteArray:
	var result := empty_stages()
	var sorties := {}
	var repairs := {}
	var furthest := 0
	for pilot: Dictionary in pilots.values():
		var equipment: Dictionary = pilot["equipment"]
		furthest = maxi(furthest, int(Story.state(equipment)["step"]))
		var journal := state(equipment)
		for map: int in S.HUBS:
			sorties[map] = int(sorties.get(map, 0)) + counter(journal, "routes", map) / LEG_COUNT
			repairs[map] = int(repairs.get(map, 0)) + counter(journal, "repairs", map)
	for index in furthest:
		var step := Story.STEPS[index]
		if step.has("build"):
			result[step["map"]] = step["build"]
	for map: int in S.HUBS:
		if result[map] == 2 and sorties[map] >= (repairs[map] + 1) * ROUTES_PER_ATTACK:
			result[map] = 3
	return result


static func route_target(data: Dictionary, map: int, stage: int) -> int:
	if stage == 3:
		return BEACON
	if stage != 2 or S.surveyed(data, map) < S.SLOTS:
		return -1
	var progress := counter(data, "routes", map)
	var leg := progress % LEG_COUNT
	if leg == 2:
		return HUB
	# Rotate the survey pairs so repeat trips visit different parts of the sector.
	return (floori(progress / float(LEG_COUNT)) + map + leg * 2) % S.SLOTS


static func location(map: int, slot: int) -> Vector3:
	if slot == HUB:
		return S.hub(map)
	if slot == BEACON:
		return S.relay(map)
	if slot == SEARCH:
		return S.memory(map) + S.MEMORIES[map][1]
	return S.point(map, slot)


static func name_for(map: int, slot: int) -> String:
	if slot == HUB:
		return S.NAMES[map]
	if slot == BEACON:
		return "Local beacon"
	if slot == SEARCH:
		return "Memory search area"
	return S.CATALOG[map][slot][0]


static func scan_hint(slot: int) -> String:
	match slot:
		1, 3: return "Slow to 15 m/s and center AIM on the signal source."
		2: return "Cut fire and drift at 3 m/s or less."
		_: return "Slow to 15 m/s or less."


static func can_sample(ship: SpaceShip, slot: int) -> bool:
	if slot == 2:
		return ship.velocity.length() <= 3.0 and ship.shot_cooldown <= 0.0
	if ship.velocity.length() > S.SAMPLE_SPEED:
		return false
	if slot == 1 or slot == 3:
		var source := S.point(ship.map_id, slot) + S.ART_OFFSET
		return -ship.basis.z.dot(ship.position.direction_to(source)) >= cos(deg_to_rad(20.0))
	return true


static func next_scan(data: Dictionary, map: int, position: Vector3, stage: int, radius := S.SAMPLE_RANGE) -> int:
	var target := route_target(data, map, stage)
	if target >= 0 and position.distance_squared_to(location(map, target)) <= radius * radius:
		return target
	for slot in S.SLOTS:
		if not S.known(data, map, slot) and position.distance_squared_to(S.point(map, slot)) <= radius * radius:
			return slot
	return -1


static func new_signal(data: Dictionary, map: int, position: Vector3, range_m: float) -> int:
	for slot in range(1, S.SLOTS):
		if not S.located(data, map, slot) and position.distance_squared_to(S.point(map, slot)) < range_m * range_m:
			return slot
	return -1


## Only the authority calls this on its working copy, with its own map, position
## and timer. Re-evaluating the next leg makes a repeated event a no-op.
static func complete(pilot: Dictionary, map: int, slot: int, stage: int) -> String:
	var data := state(pilot["equipment"]).duplicate(true)
	var credits := 0
	var points := 0
	var message := ""
	if slot == SEARCH and not S.recovered(data, map):
		data["memories"] = int(data.get("memories", 0)) | (1 << S.ledger_slot(map))
		points = 2
		credits = 2000 * (S.ledger_slot(map) + 1)
		message = "%s  /  Engineering credit discount now %d%%" % [S.MEMORIES[map][2], S.discount(data)]
	elif slot < S.SLOTS and slot >= 0 and not S.known(data, map, slot):
		data["signals"] = int(data["signals"]) | S.bit(map, slot)
		data["archive"] = int(data["archive"]) | S.bit(map, slot)
		data["intel"] = int(data["intel"]) + 1
		points = 2 if S.surveyed(data, map) == S.SLOTS else 1
		credits = 1000 * (S.ledger_slot(map) + 1)
		message = "Archived %s" % name_for(map, slot)
		if data["intel"] == ADVANCED:
			message += "  /  Advanced engineering unlocked"
	elif slot >= 0 and slot == route_target(data, map, stage):
		var index := S.ledger_slot(map)
		if index >= data["routes"].size():
			data["routes"].append(0)
			data["repairs"].append(0)
		if stage == 3:
			data["repairs"][index] = int(data["repairs"][index]) + 1
			credits = 5000 * (S.ledger_slot(map) + 1)
			points = 1
			message = "Interference cleared  /  %s restored" % S.NAMES[map]
		else:
			data["routes"][index] = int(data["routes"][index]) + 1
			if slot == HUB:
				points = 1
				credits = 12000 * (S.ledger_slot(map) + 1)
				message = "%s complete" % S.TASKS[map]
				if not SUPPLIES[map].is_empty():
					var stock: Dictionary = pilot["skylab"]["inventory"]
					var caps := Skylab.capacities(pilot["skylab"])
					var delivered := {}
					for mineral: String in SUPPLIES[map]:
						var amount := mini(SUPPLIES[map][mineral], maxi(0, caps[mineral] - stock[mineral]))
						if amount > 0:
							stock[mineral] += amount
							delivered[mineral] = amount
					message += "  /  " + (CargoResources.describe(delivered) if not delivered.is_empty() else "Foundry full")
			else:
				var next := route_target(data, map, stage)
				message = "%s  /  Next stop: %s" % [S.TASKS[map], name_for(map, next)]
	else:
		return ""
	pilot["equipment"]["expedition"] = data
	if credits > 0:
		pilot["credits"] = mini(int(pilot["credits"]) + credits, PilotStore.MAX_CREDITS)
		Research.add_points(pilot["equipment"], points)
		message += "  /  +%d CR  +%d RP" % [credits, points]
	return message


## Incomplete scans are local to a flight life. Losing range, moving away or
## switching sectors resets the timer, even across a rapid return to this map.
static func tick(session: FlightSession, id: int, delta: float) -> bool:
	var combat := session.combat
	var ship := session.ships[id]
	var map := ship.map_id
	if GalaxyGates.is_arena(map):
		return true
	var record := combat.records[id]
	var store := session.store
	var owner: String = session.pilot_ids[id]
	var current: Dictionary = store.pilots[owner]
	var data := state(current["equipment"])
	var stage := int(session.sector.construction[map])
	var nearby := new_signal(data, map, ship.position, 1050.0 if session.sector.construction[0] == 2 else S.SIGNAL_RANGE)
	var slot := next_scan(data, map, ship.position, stage)
	if slot >= 0 and not can_sample(ship, slot):
		slot = -1
	var key := Vector3i(record["life"], map, slot)
	if record.get("survey_key") != key:
		record["survey_key"] = key
		record["survey_time"] = 0.0
	if slot >= 0:
		record["survey_time"] += delta
	var finished: bool = slot >= 0 and record["survey_time"] >= S.SAMPLE_SECONDS
	# Unmarked caches can also be found before a pilot has enough leads.
	if not S.recovered(data, map) and ship.position.distance_squared_to(S.memory(map)) <= S.MEMORY_RADIUS ** 2:
		slot = SEARCH
		finished = true
	if not finished and nearby < 0:
		return true
	var next := store.pilots.duplicate()
	var pilot := current.duplicate(true)
	next[owner] = pilot
	var message: String
	if finished:
		message = complete(pilot, map, slot, stage)
		record["survey_time"] = 0.0
	else:
		var journal := data.duplicate(true)
		journal["signals"] = int(journal["signals"]) | S.bit(map, nearby)
		pilot["equipment"]["expedition"] = journal
		message = "New signal triangulated  /  Check your discovery journal"
	if not valid(pilot["equipment"]["expedition"]) or not store.persist(next):
		if not store.failed:
			store.fail("Invalid expedition update.")
		session.stop_for_save_failure()
		return false
	record["credits"] = pilot["credits"]
	combat.publish_inventory(id)
	combat.message(id, message)
	if finished and slot in [HUB, BEACON]:
		session.refresh_construction()
	return true
