class_name ExpeditionSites
extends RefCounted
## Coordinates in this catalog are local to the sector. Only positions passed to
## physics, navigation and rendering are translated into the shared world.

const LAST_LIGHT := SectorMaps.LAST_LIGHT
const HUBS := {
	0: Vector3(1800, 350, -1850), 1: Vector3(-2100, -480, -1480),
	2: Vector3(1750, -360, 1910), 3: Vector3(-1750, 620, 1850),
	LAST_LIGHT: Vector3(0, 0, -1750),
}
const NAMES := {0: "Aegis Array", 1: "Kepler Excavation", 2: "Ashfall Shipyards", 3: "Meridian Relay", LAST_LIGHT: "The Orchard"}
const RELAYS := {
	0: Vector3(330, 200, -590), 1: Vector3(-350, 240, 680),
	2: Vector3(540, 230, 470), 3: Vector3(-530, -230, 525),
	LAST_LIGHT: Vector3(230, 165, 630),
}
const TASKS := {0: "Watch rotation", 1: "Assay run", 2: "Parts recovery", 3: "Echo patrol", LAST_LIGHT: "Seed exchange"}
const STATUS := ["Offline", "Rebuilding", "Online", "Jammed"]
const SIGNAL_RANGE := 680.0
const ART_OFFSET := Vector3(0, 0, -108)
const SAMPLE_RANGE := 42.0
const SAMPLE_SPEED := 15.0
const SAMPLE_SECONDS := 3.0
const RELAY_RANGE := 65.0
const SLOTS := 4
# Each search plots a rough fix in open space. Find the actual memory by eye
# among the broken girders, the Kepler vein, an engine bank and a reed tip.
const MEMORIES := {
	0: [Vector3(3068, 189, -1342), Vector3(-350, 50, 25), "The courier",
		"Look below the last broken girder, farthest from Outpost 01.",
		"The courier carries no freight. A bundle of frozen roots has been sewn into the lining of her flight suit. Someone on the far side paid for passage in advance."],
	1: [Vector3(-1440, -125, -2540), Vector3(80, 190, 310), "A second spring",
		"Search just above the largest rock in this knot of the belt.",
		"A root pressed against the grey seam has put out a second set of leaves inside the stone. The rock remembers a spring that never came to Kepler."],
	2: [Vector3(647, -282, 1483), Vector3(-40, 310, 120), "Empty seats",
		"Find the detached engine above the other three. Check the exhaust end.",
		"A transport left Ashfall with nineteen seats and no cabin. Its engines ran for eight seconds. The yard charged the colony for a voyage of thirty years."],
	3: [Vector3(-2868, 895, 2119), Vector3(280, 125, 180), "The invitation",
		"Follow the broken row of spires. Fly above the shortest tip.",
		"The relay plays a greeting in the courier's voice. Behind it, wind rustles through a field of wheat. Sato plays it again. The wind stops and something holds its breath."],
	LAST_LIGHT: [Vector3(0, 685, -2600), Vector3(145, -160, -200), "The first harvest",
		"Look above the far end of the ark, on the line back to the gate.",
		"A man on the roof of the ark opens his fist. A single grain of wheat drifts out. The machine beside him takes it in a pair of steel tweezers and digs a tiny hole in its own palm."],
}
const MEMORY_RADIUS := 20.0
const RECEIVER_RANGE := 465.0
const CATALOG := {
	0: [
		["Last boat out", Vector3(-1280, 340, -1310), "Flight crew",
			"Every escape seat is occupied by a bag of soil. The pilot went back for the seed bank after the last passenger left. Her return heading points to a piece of the defense ring."],
		["Tooth 19", Vector3(-2730, 540, 220), "Orbital defense",
			"The cuts stop just short of the wiring. Someone spent hours teasing out each copper strand intact. One wire is still carrying the colony's weather report."],
		["Sunday service", Vector3(-1370, -690, 2310), "Civilian network",
			"A school borrowed the weather dish every Sunday. Thirty children read the names of the missing into the sky. A second voice repeats each name seven seconds early."],
		["Winter garden", Vector3(1510, 880, 2050), "Colony archive",
			"The glass is dark. Under it, rows of brass labels mark empty beds. The names you heard on the dish belong to varieties of wheat. The colony gave its children the job of remembering what could grow here."],
	], 1: [
		["Shift six", Vector3(1490, -430, 910), "Kepler personnel",
			"The drill ended its shift at full depth. Someone wrote 'Leave the grey seam' on the duty board. The next tool down the shaft has no human maker's mark."],
		["The sieve", Vector3(2650, 690, -560), "Alien industry",
			"Gold, platinum and fuel oxides lie untouched in the waste stream. The sieve keeps only the grey dust. Each grain turns a few degrees when your radio transmits."],
		["Room for two", Vector3(400, 1230, -2770), "Habitat 12",
			"The bunks are bolted together, padded sides facing inward. Two miners made a quiet room here. Inside, you can still hear someone tapping a map of the lower vein."],
		["Bellstone", Vector3(-1790, 710, 2240), "Mineralogy",
			"Resonant crystals line a cavity the size of a chapel. Strike one and its neighbours repeat the vibration hours later. Sato asks for the core sample to be stored away from the flight recorders."],
	], 2: [
		["The tender Iris", Vector3(-1490, 480, 1220), "Naval losses",
			"The bridge clock is nine hours fast. Its last entry orders a departure tomorrow morning, signed by an officer listed as killed the night before."],
		["Cradle 14", Vector3(-2440, -800, -890), "Yard telemetry",
			"The crane weighed the same frigate twice. On the second lift she was lighter by exactly the mass of her crew and air. There is no entry in the launch log."],
		["False colours", Vector3(60, 780, -2710), "Classified",
			"An unmanned decoy carried the Iris transponder. The admiralty gave it recordings of a crew calling for help. They wanted the whole enemy fleet listening."],
		["Towline", Vector3(2510, -860, -1250), "Evacuation",
			"A tug carried the real crew behind the moon in a string of unlit pressure tanks. In the manifest margin, a mechanic has written one question. Who volunteered to make those recordings?"],
	], 3: [
		["North ear", Vector3(1520, 530, 1130), "Relay anatomy",
			"The spire swivels past every inhabited world and settles on the empty point where the colony was thirty years ago. Its tracking data accounts for stellar drift."],
		["Interference", Vector3(2710, -630, -320), "Sylith harmonics",
			"Four reeds ring in the vacuum. Your hull supplies a fifth note. For one pulse the signal resolves into the sound of people waiting in a queue."],
		["Field splice", Vector3(420, -1040, -2750), "Forensics",
			"A human cable passes straight through the relay skin. It has grown a layer of enamel around the splice. The serial number matches a line taken from the Aegis defense ring."],
		["The quiet side", Vector3(-2120, 910, -1610), "Unknown origin",
			"The lens bends a strip of starlight into a circle. In the stillness at its centre, a woman reads the names of the seed varieties from the winter garden. At the end she asks if it is safe to plant."],
	],
	LAST_LIGHT: [
		["The sick bay", Vector3(-1350, 310, 780), "Medical",
			"The doctor wrote prescriptions on the backs of seed envelopes. One pea plant per bunk. She crossed out the dosage and wrote, Talk to it every morning."],
		["Water music", Vector3(1550, 930, -760), "Maintenance",
			"The condenser rattled in three different keys. A mechanic tuned the pipes to a lullaby. The maintenance log records seven complaints when the rattle was fixed."],
		["Letters to Earth", Vector3(1910, -610, -2080), "Postal service",
			"The courier made a trip around the ark every Sunday. People mailed letters to their own children, care of Earth. Each Monday the children wrote back."],
		["The school bell", Vector3(-1590, -590, -2490), "Education",
			"A steel triangle hangs on a length of copper wire. The children taught the cutters to ring it at noon. Across the hull, hundreds of blades stop working for lunch."],
	],
}


## Permanent ledger slots. Arena IDs 4-6 never consume survey bits.
static func ledger_slot(map: int) -> int:
	return 4 if map == LAST_LIGHT else map


static func memory(map: int) -> Vector3:
	return SectorMaps.origin(map) + MEMORIES[map][0]


static func recovered(data: Dictionary, map: int) -> bool:
	return (int(data.get("memories", 0)) & (1 << ledger_slot(map))) != 0


static func discount(data: Dictionary) -> int:
	var percent := 0
	for map: int in HUBS:
		if recovered(data, map):
			percent += 5
	return percent


static func point(map: int, slot: int) -> Vector3:
	return SectorMaps.origin(map) + CATALOG[map][slot][1]


static func hub(map: int) -> Vector3:
	return SectorMaps.origin(map) + HUBS[map]


static func relay(map: int) -> Vector3:
	return SectorMaps.origin(map) + RELAYS[map]


static func bit(map: int, slot: int) -> int:
	return 1 << (SLOTS * ledger_slot(map) + slot)


static func known(state: Dictionary, map: int, slot: int) -> bool:
	return (int(state.get("archive", 0)) & bit(map, slot)) != 0


static func located(state: Dictionary, map: int, slot: int) -> bool:
	return slot == 0 or known(state, map, slot - 1) or (int(state.get("signals", 0)) & bit(map, slot)) != 0


static func surveyed(state: Dictionary, map: int) -> int:
	var count := 0
	for slot in SLOTS:
		if known(state, map, slot):
			count += 1
	return count
