class_name SideQuests
extends RefCounted
## Roll Call. The three jobs share a story, but each can be flown first.
## Quest indices also identify the sector where the field work takes place.

const RESCUE := 0
const RUN := 1
const BELLS := 2
const EMPTY := {"tracked": -1, "steps": [0, 0, 0], "endings": [0, 0, 0]}
const JOBS := [
	{
		"title": "One Breath Left", "contact": "brell", "type": "SEARCH & RESCUE",
		"brief": "I welded the bunks on the night ferry. Twenty-three of them. The wreck report says she sailed empty. So who keeps fogging up the glass on the emergency camera?",
		"task": "Wake the ferry transponder and find the missing lifeboat.",
		"tip": "Follow the receiver pulses. They quicken as you close in. Brake beside the boat to seal the rescue sleeve.",
		"decision": "Mara survived thirty years in that freezer. She put twenty-two miners on a tug and flew the empty ferry as bait. Her testimony gets their families thirty years of back pay. It also gives the company her address.",
		"choices": ["File her testimony", "Give her a new name"],
		"after": ["Twenty-two pay envelopes arrive at the dock. Mara sits down beside the first family and starts telling them where she last saw their boy.",
			"The nurse asks what name to put on the wristband. Mara reads the label on my toolbox. Looks like I’ve got a sister."],
		"credits": 6000, "points": 1,
	}, {
		"title": "The Graveyard Shift", "contact": "vance", "type": "PRECISION FLIGHT",
		"brief": "A tug slipped out of Kepler with twenty-two miners in its ballast tanks. The company filed a theft report. Under property stolen, they listed the crew. Fly the old sling at launch speed to recover the cockpit tapes.",
		"task": "Cross five sling rings at 50 m/s or faster.",
		"tip": "Boost on the straightaways. Line up the next ring as you pass through. Missed rings work from either side.",
		"decision": "That last recording puts the tug in a blind spot. I checked today’s patrols. The gap is still there. We could run medicine through tonight, but a convoy will give away the crossing.",
		"choices": ["Send the convoy", "Keep the passage secret"],
		"after": ["The gap closed at dawn. The clinic sent a picture of a shelf full of insulin. I’ve pinned it over the tactical display.",
			"I wiped the route from the convoy charts. Three little heat signatures slipped through last night, running dark. I let them go."],
		"credits": 12000, "points": 2,
	}, {
		"title": "The Empty Choir", "contact": "sato", "type": "SIGNAL PUZZLE",
		"brief": "The yard cast three bells from the wreck of a tug. A child left a rhyme on the inspection hatch. I tried playing it on the piano. Something inside the bells knocked back.",
		"task": "Ring all three bells in a four-note watch call.",
		"tip": "First and last must sound the same. Keel takes second, Crown won’t start the game. Slow beside each bell to sound it.",
		"decision": "Twenty-two voices answered roll call. They’ve been living in the metal since the tug broke up. One asks me to open a channel to her son. Another begs me to let them sleep.",
		"choices": ["Connect the families", "Silence the bells"],
		"after": ["We gave each family a minute. The first caller spent hers holding the receiver up to a purring cat. From the yard came a very small laugh.",
			"The metal cooled. On the way out I tapped the hatch twice, out of habit. For the first time in thirty years the yard kept quiet."],
		"credits": 20000, "points": 3,
	},
]
const TRANSPONDER := Vector3(-620, 410, -680)
const LIFEBOAT := Vector3(-805, 540, -810)
const RINGS := [
	Vector3(360, 310, 1150), Vector3(570, 450, 1220), Vector3(805, 435, 1110),
	Vector3(955, 310, 908), Vector3(1160, 405, 740),
]
const RADIUS := 38.0
const MIN_SPEED := 50.0
const NOTES := ["Keel", "Deck", "Crown"]
const CHORD := [1, 0, 2, 1]
const TOWERS := [Vector3(900, 325, 1170), Vector3(735, 445, 1060), Vector3(985, 555, 950)]
const LENGTH := [2, 5, 4]
const TINT := Color("71ffdd")


static func state(equipment: Dictionary) -> Dictionary:
	return equipment.get("side_quests", EMPTY)


static func valid(data: Variant) -> bool:
	if not data is Dictionary or data.size() != 3 or not Skylab.integer(data.get("tracked"), -1, JOBS.size() - 1):
		return false
	for key in ["steps", "endings"]:
		if not data.get(key) is Array or data[key].size() != JOBS.size():
			return false
	for i in JOBS.size():
		if not Skylab.integer(data.steps[i], 0, LENGTH[i]) or not Skylab.integer(data.endings[i], 0, 2):
			return false
		if data.endings[i] != 0 and (data.steps[i] != LENGTH[i] or data.tracked == i):
			return false
	return true


static func normalize(data: Dictionary) -> void:
	data.tracked = int(data.tracked)
	for i in JOBS.size():
		data.steps[i] = int(data.steps[i])
		data.endings[i] = int(data.endings[i])


static func reward(job: int, choice: int) -> Vector2i:
	var entry: Dictionary = JOBS[job]
	return Vector2i(entry.credits, entry.points) if choice == 1 else Vector2i(entry.credits / 2, entry.points + 1)


static func transact(pilot: Dictionary, subject: String, command: String, slot: String) -> String:
	var job := subject.to_int()
	if not slot.is_empty() or job < 0 or job >= JOBS.size() or str(job) != subject:
		return "Unknown side quest."
	var data := state(pilot.equipment).duplicate(true)
	if data.endings[job] != 0:
		return "Already resolved."
	match command:
		"track":
			data.tracked = job
		"pause":
			if data.tracked != job:
				return "Already paused."
			data.tracked = -1
		"1", "2":
			if data.steps[job] != LENGTH[job]:
				return "Finish the flight first."
			var payout := reward(job, command.to_int())
			if PilotStore.MAX_CREDITS - pilot.credits < payout.x or Research.MAX_POINTS - int(Research.state(pilot.equipment).points) < payout.y:
				return "Make room for the reward before deciding."
			pilot.credits += payout.x
			Research.add_points(pilot.equipment, payout.y)
			data.endings[job] = command.to_int()
			if data.tracked == job:
				data.tracked = -1
		_:
			return "Unknown quest action."
	pilot.equipment.side_quests = data
	return ""


static func destination(data: Dictionary) -> int:
	var job := int(data.tracked)
	return 0 if job < 0 or data.steps[job] == LENGTH[job] else job


static func ring_normal(index: int) -> Vector3:
	var before: Vector3 = SectorMaps.gate_point(RUN, 0) if index == 0 else RINGS[index - 1]
	var after: Vector3 = RINGS[mini(index + 1, RINGS.size() - 1)]
	return before.direction_to(after)


static func crossing(index: int, start: Vector3, end: Vector3) -> bool:
	var center: Vector3 = SectorMaps.origin(RUN) + RINGS[index]
	var normal := ring_normal(index)
	var a := normal.dot(start - center)
	var b := normal.dot(end - center)
	if (a > 0) == (b > 0):
		return false
	return start.lerp(end, a / (a - b)).distance_squared_to(center) <= RADIUS * RADIUS


static func bell_at(position: Vector3) -> int:
	for i in TOWERS.size():
		if position.distance_squared_to(SectorMaps.origin(BELLS) + TOWERS[i]) <= 36.0 ** 2:
			return i
	return -1


static func hold_time(job: int, step: int) -> float:
	return 4.0 if job == RESCUE and step == 1 else 1.0


static func in_range(job: int, step: int, ship: SpaceShip) -> bool:
	if ship.velocity.length() > 10:
		return false
	if job == BELLS:
		return bell_at(ship.position) >= 0
	return ship.position.distance_to(TRANSPONDER if step == 0 else LIFEBOAT) <= 32


# A missed ring or incorrect note costs only the approach. Transient state is
# keyed by life and map so a respawn or jump can never bridge two samples.
static func tick(session: FlightSession, id: int, delta: float) -> bool:
	var store := session.store
	var owner := session.pilot_ids[id]
	var current: Dictionary = store.pilots[owner]
	var data := state(current.equipment)
	var job := int(data.tracked)
	var ship := session.ships[id]
	var record := session.combat.records[id]
	if job < 0 or job != ship.map_id or data.steps[job] == LENGTH[job]:
		record.erase("side_attempt")
		return true
	var step := int(data.steps[job])
	var key := Vector3i(job, step, record.life)
	var attempt: Dictionary = record.get("side_attempt", {})
	if attempt.get("key") != key:
		attempt = {"key": key, "last": ship.position, "hold": 0.0, "bell": -1}
		record.side_attempt = attempt
	if job == RUN:
		var crossed := crossing(step, attempt.last, ship.position)
		attempt.last = ship.position
		if not crossed:
			return true
		if ship.velocity.length() < MIN_SPEED:
			session.combat.message(id, "Below launch speed. Turn back and boost through at 50 m/s.")
			return true
	else:
		var bell := bell_at(ship.position) if job == BELLS else -1
		if job == BELLS and step > 0 and bell == CHORD[step - 1]:
			return true
		if bell != attempt.bell:
			attempt.bell = bell
			attempt.hold = 0.0
		if not in_range(job, step, ship):
			attempt.hold = 0.0
			return true
		attempt.hold += delta
		if attempt.hold < hold_time(job, step):
			return true
		if job == BELLS and bell != CHORD[step]:
			if attempt.hold - delta < 1.0:
				session.combat.message(id, "%s rings hollow. Try another bell. Your earlier notes still hold." % NOTES[bell])
			return true
	var next := store.pilots.duplicate()
	var pilot := current.duplicate(true)
	next[owner] = pilot
	pilot.equipment.side_quests.steps[job] = step + 1
	if not store.persist(next):
		session.stop_for_save_failure()
		return false
	session.combat.publish_inventory(id)
	return true
