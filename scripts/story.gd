class_name Story
extends RefCounted
## Personal story chapters. The server advances one step at a time and saves the
## pilot's position in the chain with any step reward in the same transaction.
## Chapters are consecutive runs of STEPS, so a pilot who finished one chapter is
## already at the first step of the next. Sites, quantities and rewards are
## provisional playtesting values.

# Each chapter starts at `start` and runs to the next chapter's start.
const CHAPTERS: Array[Dictionary] = [
	{"title": "Operation Foothold", "label": "Prologue", "start": 0},
	{"title": "Operation Groundwork", "label": "Chapter 1", "start": 10},
	{"title": "Silent Frequencies", "label": "Chapter 2", "start": 16},
	{"title": "The Harvest", "label": "Chapter 3", "start": 22},
	{"title": "Ghost Fleet", "label": "Chapter 4", "start": 28},
	{"title": "The Choir", "label": "Chapter 5", "start": 34},
	{"title": "The Counterattack", "label": "Chapter 6", "start": 40},
]
const CONTACTS := {
	"vance": {"name": "Commander Rhea Vance", "call": "VANCE"},
	"brell": {"name": "Chief Engineer Tomas Brell", "call": "BRELL"},
	"sato": {"name": "Dr. Imani Sato", "call": "SATO"},
}
# Objective types: reach/recover complete inside the radius, scan needs `required`
# seconds inside it, kill counts qualifying kills of `kind`, collect counts fresh loot
# units, deliver consumes cargo at the station and contract needs any active hunt.
# lab_upgrade counts Skylab upgrades started on a `kind` module (basic or collector), lab_ship counts
# dispatched Skylab shipments and research counts learned skill levels.
# A route starts at position and continues through its remaining points in order.
# A scan may require silence, alignment on the hub or tracking a moving craft.
# `lab` rewards add refined stock to Skylab, up to its storage capacity; only
# station and Skylab steps pay them, inside the same transaction.
# Hints name input actions in braces; clients substitute the current bindings.
# {hud_editor} is the fixed HUD editor chord rather than a rebindable action.
const STEPS: Array[Dictionary] = [
	{
		"id": "comms_check", "title": "Comms Check", "contact": "vance", "type": "reach",
		"map": 0, "position": Vector3(100, 30, -140), "radius": 25.0, "required": 1, "site": "Rendezvous",
		"credits": 300, "research": 0,
		"objective": "Fly to the rendezvous point",
		"hint": "Hold {steer} and move the mouse to steer. {forward} thrusts; release to brake.",
		"briefing": "We jumped into hostile space, pilot. Let’s see how you handle that ship.",
		"done": "Clean flying. Stay on this channel.",
	},
	{
		"id": "survey_run", "title": "Survey Run", "contact": "vance", "type": "reach",
		"map": 0, "position": Vector3(0, 40, -560), "radius": 40.0, "required": 1, "site": "Survey point",
		"credits": 500, "research": 0,
		"objective": "Reach the survey point beyond the asteroid field",
		"hint": "Press {sector_map}, click the survey point, then press {autopilot} to fly there. {boost} boosts.",
		"briefing": "Our charts of this sector are thirty years old. Fly past the asteroid field and give us fresh sensor data on the route to the outer gate. Plot the course on the sector map; the autopilot can take you there.",
		"done": "Telemetry received. Those craters on the planet are bombardment scars. This was a colony once.",
	},
	{
		"id": "ring_scan", "title": "Ring Scan", "contact": "sato", "type": "scan",
		"map": 0, "position": Vector3(520, -60, 300), "radius": 45.0, "required": 5, "site": "Defense ring wreck",
		"credits": 800, "research": 0,
		"objective": "Hold position inside the scan field",
		"hint": "Stay inside the ring until the scan completes. Leaving restarts it. While you hold, {hud_editor} moves, resizes or hides HUD panels.",
		"briefing": "Dr. Imani Sato, xenobiology. A section of the old orbital defense ring drifted into the sector. I need a close scan, so stay inside the scanning field until my instruments finish.",
		"done": "Look at these marks. The ring was not just destroyed. Something cut it apart and hauled the pieces away.",
	},
	{
		"id": "first_contact", "title": "First Contact", "contact": "vance", "type": "kill",
		"kind": "Scout", "required": 2,
		"credits": 1200, "research": 0,
		"objective": "Destroy Scouts",
		"hint": "{cycle_target} or {select_target} locks a target. {fire} toggles automatic lasers; keep the target ahead and in range.",
		"briefing": "Sato's scan woke something up. Scout patrols are probing our perimeter. Lock on and drive them off; two kills will make the point.",
		"done": "That is how it is done. They will be back, and bigger.",
	},
	{
		"id": "heavier_resistance", "title": "Heavier Resistance", "contact": "vance", "type": "kill",
		"kind": "Sentinel", "required": 1,
		"credits": 2500, "research": 0,
		"objective": "Destroy a Sentinel",
		"hint": "Sentinels carry strong shields. {rocket} fires a rocket; {launcher} loads and fires a rocket launcher if fitted.",
		"briefing": "A Sentinel is moving on the outpost. Its shields are stronger than anything you have faced. Hit it with everything: lasers and rockets.",
		"done": "Sentinel down. Good work, pilot.",
	},
	{
		"id": "black_box", "title": "Black Box", "contact": "sato", "type": "recover",
		"map": 0, "position": Vector3(-460, 80, -240), "radius": 15.0, "required": 1, "site": "Flight recorder",
		"credits": 1500, "research": 1,
		"objective": "Recover the garrison flight recorder",
		"hint": "Fly into the recorder to pick it up. Only you can see your copy.",
		"briefing": "The old garrison's flight recorder is still sending a weak carrier signal. Bring it to me. Whatever happened here is on that recorder.",
		"done": "Garrison Wing 7 log: \"They came through the Frontier relay first. The ring is holding... no, they are not attacking the ring, they are taking it apart. Evacuate the colony. All wings, fall back to...\" The recording ends there.",
	},
	{
		"id": "field_salvage", "title": "Field Salvage", "contact": "brell", "type": "collect",
		"required": 10,
		"credits": 1500, "research": 0,
		"objective": "Collect resources from destroyed aliens",
		"hint": "Destroyed aliens leave glowing loot boxes. Fly within 12 m to collect them.",
		"briefing": "Chief Engineer Brell here. The station's approach beacon is dead and I am short of raw materials. Alien wrecks are full of ore, so bring some back in your hold.",
		"done": "That will do. Now bring it home.",
	},
	{
		"id": "beacon_parts", "title": "Beacon Parts", "contact": "brell", "type": "deliver",
		"resource": "prometium", "required": 5,
		"credits": 2000, "research": 0,
		"objective": "Deliver Cinderite at Outpost 01",
		"hint": "Return to Outpost 01, slow down, open Quests ({contracts}) and press DELIVER. {repair} repairs your ship.",
		"briefing": "Bring five units of Cinderite to the outpost. I will fabricate the beacon parts while you get patched up.",
		"done": "Parts are printing. I am loading them into your ship.",
	},
	{
		"id": "light_beacon", "title": "Light the Beacon", "contact": "brell", "type": "scan",
		"map": 0, "position": Vector3(-220, 30, 440), "radius": 30.0, "required": 6, "site": "Approach beacon",
		"credits": 2000, "research": 0,
		"objective": "Hold at the beacon while the parts install",
		"hint": "Stay inside the ring around the beacon mast until installation completes.",
		"briefing": "The old approach beacon is just off our stern. Hold position at the mast while I talk you through the install.",
		"done": "Beacon is online. Supply convoys from home can find us now.",
	},
	{
		"id": "standing_orders", "title": "Standing Orders", "contact": "vance", "type": "contract",
		"required": 1,
		"credits": 5000, "research": 3,
		"objective": "Accept a hunting contract at Outpost 01",
		"hint": "Open Quests ({contracts}), choose Hunting and accept any contract. Hunts pay credits and research points.",
		"briefing": "We have a foothold, pilot, and you helped build it. Command wants this sector cleared before we push to the outer gates. Take a hunting contract from the board. Those are your standing orders.",
		"done": "Welcome to the reclamation, pilot. Vance out.",
	},
	{
		"id": "industry_online", "title": "Industry Online", "contact": "brell", "type": "lab_upgrade",
		"kind": "basic", "required": 1,
		"credits": 1000, "research": 0, "lab": {"prometid": 50, "duranium": 50},
		"objective": "Start a Basic module upgrade in Foundry",
		"hint": "Press {pause_game} and open FOUNDRY, in flight or docked. Select the Basic module and press Build on its Upgrade tab.",
		"briefing": "Brell again. A beacon is not a base. Outpost 01 brought a Foundry industrial platform: collectors pull raw ore out of the debris around us and refineries process it, around the clock, even while you are off shift. Everything is still on factory settings, and no module can outgrow the Basic core. Open Foundry and start a Basic upgrade.",
		"done": "Core upgrade is underway; it finishes on its timer. Meanwhile, collectors feed the refineries: Cinderite and Frostspar become Emberglass, Frostspar and Limespar become Jadesteel. I ran your first batch through the line myself.",
	},
	{
		"id": "countermeasures", "title": "Countermeasures", "contact": "sato", "type": "research",
		"required": 1,
		"credits": 2000, "research": 1,
		"objective": "Learn a research skill level",
		"hint": "At Outpost 01, press {pause_game} and open RESEARCH. Select any unlocked skill and learn it. Each level costs a research point plus refined Foundry stock.",
		"briefing": "Sato here. I have been through the garrison recorder and the Sentinel wreck you left me. Their shields adapt to what hits them. Field intelligence becomes research points, and with Brell's refined stock we can build countermeasures into your ship. Bring the ship home and open the Research console. Pick whichever skill suits you.",
		"done": "Installed and calibrated, and it applies the moment you launch. Higher levels and later skills need Sunsteel and Violetite, which Brell's deeper refineries make from Emberglass and Jadesteel. Hunts and operations like this one earn more points.",
	},
	{
		"id": "field_test", "title": "Field Test", "contact": "vance", "type": "kill",
		"kind": "Scout", "required": 3,
		"credits": 2500, "research": 0,
		"objective": "Destroy Scouts with your upgraded ship",
		"hint": "{cycle_target} locks a target and {fire} toggles lasers. Kills for a hunting contract count here too.",
		"briefing": "Vance. Sato says your ship has new tricks. A lab bench is not a battlefield. Take it out and prove it on three Scouts.",
		"done": "Confirmed kills. Command will want more of that.",
	},
	{
		"id": "raw_supply", "title": "Raw Supply", "contact": "brell", "type": "lab_upgrade",
		"kind": "collector", "required": 1,
		"credits": 1500, "research": 0,
		"objective": "Start an ore collector upgrade in Foundry",
		"hint": "In FOUNDRY, select a Cinderite, Frostspar or Limespar collector and press Build. If Basic is still building, wait for its timer or press Finish now.",
		"briefing": "Brell. The Basic core should be finished by now, which lifts the ceiling for everything else. More raw ore means faster refining, so raise one of the collectors.",
		"done": "Collector upgrade is building. Each level costs credits and raw ore and takes longer than the last, so plan ahead.",
	},
	{
		"id": "supply_line", "title": "Supply Line", "contact": "brell", "type": "lab_ship",
		"required": 1,
		"credits": 1500, "research": 0,
		"objective": "Send a Foundry shipment to your ship",
		"hint": "In FOUNDRY, select Transport, enter an amount of any stock and press Send. It lands in your active ship's cargo, so leave room.",
		"briefing": "One more thing. Stock in the lab does you no good out there. The Transport module ships anything in storage, raw or refined, straight into your hold. Send yourself a load: sell it, refine it aboard or hand it in for jobs like mine.",
		"done": "Shipment is on its way. It arrives in the ship you sent it from, even if you switch hulls.",
	},
	{
		"id": "shield_samples", "title": "Shield Samples", "contact": "sato", "type": "kill",
		"kind": "Sentinel", "required": 1,
		"credits": 3000, "research": 2,
		"objective": "Destroy a Sentinel",
		"hint": "Sentinels carry strong shields. Combine lasers with {rocket} rockets; your research applies in every fight.",
		"briefing": "One more reading. I need to watch a Sentinel shield collapse against your countermeasures. Bring one down and my sensors will do the rest.",
		"done": "There it is. Their shield pattern shifts with every hit, but it is a pattern. With enough research we can stay ahead of it.",
	},
	# Chapter 2 / Silent Frequencies
	{
		"id": "dead_air", "title": "Dead Air", "contact": "sato", "type": "recover",
		"map": 0, "position": Vector3(1220, 690, -1010), "radius": 22.0, "site": "Aerial spool", "required": 1,
		"credits": 1800, "research": 0,
		"objective": "M1 / Recover the aerial",
		"hint": "Select the gold objective on {sector_map}. Hold {cruise} with thrust for long flights. Slow near the spool.",
		"briefing": "There is a gap in the Sentinel shield cycle. I can hear a woman counting in it. Find the loose aerial from Aegis. I want a longer sample.",
		"done": "She reaches nineteen. Then the carrier cuts out.",
	},
	{
		"id": "thread_the_eye", "title": "Thread the Eye", "contact": "brell", "type": "route",
		"map": 0, "position": ExpeditionSites.HUBS[0] + Vector3(0, 0, 600), "radius": 48.0, "site": "Aegis bore", "required": 3,
		"route": [ExpeditionSites.HUBS[0] + Vector3(0, 0, 60), ExpeditionSites.HUBS[0] + Vector3(0, 0, -440)],
		"credits": 2400, "research": 0,
		"objective": "M1 / Thread Aegis",
		"hint": "Fly through each gold hoop in order. Follow the open central bore straight through the array.",
		"briefing": "Aegis used to pick up survey crews beyond Frontier. Its feed is in three pieces. Take a guide wire through the mounts.",
		"done": "Wire through. The far dish should respond to your helm.",
	},
	{
		"id": "first_light", "title": "First Light", "contact": "brell", "type": "scan",
		"intercept": 1, "warning": "Brell / They saw the dish move. Interceptor inbound! Clear it or hold your aim.",
		"map": 0, "position": ExpeditionSites.HUBS[0] + Vector3(0, 0, -650), "radius": 48.0, "site": "Far dish", "required": 4, "build": 1, "align": true,
		"credits": 2800, "research": 1,
		"objective": "M1 / Align the dish",
		"hint": "Stop in the field. Hold {steer} and center AIM on the nose until the timer fills.",
		"briefing": "The dish weighs nine thousand tonnes. Your attitude jets are about to steer it. Face back down the bore.",
		"done": "Dish tracking. There's a maintenance tug still in the sweep.",
	},
	{
		"id": "tether", "title": "Short Tether", "contact": "vance", "type": "scan",
		"intercept": 1, "warning": "Vance / Contact closing on the tug. Cover those riggers!",
		"map": 0, "position": ExpeditionSites.HUBS[0] + Vector3(-470, 230, -730), "radius": 38.0, "site": "Tumbling tug", "required": 5, "drift": true,
		"credits": 2600, "research": 0,
		"objective": "M1 / Match the tug",
		"hint": "Stay within 38 m of the moving capsule. Use short bursts of thrust to follow it.",
		"briefing": "Two riggers cut loose when the dish turned. Their tug is rolling. Stay alongside until they can get a line across.",
		"done": "Both aboard. One of them heard the count over a disconnected headset.",
	},
	{
		"id": "between_numbers", "title": "Between Numbers", "contact": "sato", "type": "scan",
		"map": 0, "position": ExpeditionSites.HUBS[0] + Vector3(0, 0, -550), "radius": 48.0, "site": "Acoustic shadow", "required": 6, "quiet": true,
		"credits": 2600, "research": 1,
		"objective": "M1 / Listen in silence",
		"hint": "Brake below 3 m/s inside the field and cease laser fire. Noise resets the recording.",
		"briefing": "I need the breath between eighteen and nineteen. Get into the shadow of the dish and let your engines settle.",
		"done": "A second voice, half a second ahead. It's telling her which number to say.",
	},
	{
		"id": "long_distance", "title": "Long Distance", "contact": "brell", "type": "scan",
		"intercept": 2, "warning": "Brell / They've traced the carrier. Keep them off the array until we're live.",
		"map": 0, "position": ExpeditionSites.HUBS[0], "radius": 48.0, "site": "Aegis Array", "required": 7, "build": 2,
		"credits": 3400, "research": 1,
		"objective": "M1 / Power Aegis",
		"hint": "Fly back along the bore and hold in the central field. Use {relay_jump} at a commissioned hub to return.",
		"briefing": "I'm putting Aegis on the long baseline. Stay on the feed while I bring the amplifiers up one at a time.",
		"done": "Full range. That second voice is coming from an abandoned pit at Kepler.",
	},
	# Chapter 3 / The Harvest
	{
		"id": "ore_tax", "title": "Ore Tax", "contact": "vance", "type": "kill",
		"map": 1, "kind": "Skirmisher", "required": 2,
		"credits": 3400, "research": 0,
		"objective": "M2 / Stop Skirmishers",
		"hint": "Select Skirmishers on {sector_map}. Their patrols stay close to the central gates.",
		"briefing": "Traffic at Kepler is up a hundredfold. Break the patrol covering the ore carriers. We need a look at their manifests.",
		"done": "They're dumping refined metals overboard to make room for raw Cinderite.",
	},
	{
		"id": "tailings", "title": "Tailings", "contact": "sato", "type": "recover",
		"map": 1, "position": ExpeditionSites.HUBS[1] + Vector3(770, 380, 820), "radius": 38.0, "site": "Ore sample", "required": 1, "drift": true,
		"credits": 2300, "research": 0,
		"objective": "M2 / Catch the sample",
		"hint": "Intercept the moving sample in the gold ring. Aim ahead of its drift.",
		"briefing": "Cinderite is the cheapest thing in our holds. Catch a lump before it reaches the furnaces.",
		"done": "It's been cut into wafers thinner than paper. Every wafer carries a few seconds of sound.",
	},
	{
		"id": "cutting_line", "title": "Cutting Line", "contact": "brell", "type": "route",
		"intercept": 1, "warning": "Brell / The loaders tripped an alarm. Watch the conveyor on your way through.",
		"map": 1, "position": ExpeditionSites.HUBS[1] + Vector3(0, 0, 570), "radius": 48.0, "site": "Conveyor", "required": 4, "build": 1,
		"route": [ExpeditionSites.HUBS[1] + Vector3(0, 0, 190), ExpeditionSites.HUBS[1] + Vector3(0, 0, -170), ExpeditionSites.HUBS[1] + Vector3(0, 0, -550)],
		"credits": 3200, "research": 0,
		"objective": "M2 / Restart the belt",
		"hint": "Follow the gold rings through Kepler in order. Stay inside the straight central shaft.",
		"briefing": "Their loaders still run on our conveyor. Trip the optical switches in sequence and I can divert a whole batch.",
		"done": "Belt reversed. We've got the last thirty years of production records.",
	},
	{
		"id": "old_money", "title": "Company Time", "contact": "sato", "type": "scan",
		"map": 1, "position": ExpeditionSites.HUBS[1] + Vector3(-170, 400, -690), "radius": 48.0, "site": "Shift clock", "required": 5, "quiet": true,
		"credits": 3000, "research": 1,
		"objective": "M2 / Record the clock",
		"hint": "Hold below 3 m/s with lasers idle inside the gold field.",
		"briefing": "Every shift starts with the same nineteen tones. I need a clean recording of the mine clock to date the first batch.",
		"done": "The first wafer was cut eleven days before we lost contact with the colony.",
	},
	{
		"id": "assay", "title": "Assay", "contact": "sato", "type": "scan",
		"map": 1, "position": ExpeditionSites.HUBS[1] + Vector3(0, 0, -510), "radius": 48.0, "site": "Assay bench", "required": 5, "align": true,
		"credits": 3000, "research": 0,
		"objective": "M2 / Aim at Kepler",
		"hint": "Stop in the field and use {steer} to point your nose at AIM. Keep it centered.",
		"briefing": "Send a pulse through the wafer stack, straight down the conveyor. The way it comes back should tell us what they were building.",
		"done": "A filter tuned to one woman's voice. The count is a roll call.",
	},
	{
		"id": "bill_of_lading", "title": "Bill of Lading", "contact": "brell", "type": "scan",
		"intercept": 2, "warning": "Brell / They're coming for the freight records. Keep the link open!",
		"map": 1, "position": ExpeditionSites.HUBS[1], "radius": 48.0, "site": "Kepler Excavation", "required": 6, "build": 2,
		"credits": 4200, "research": 2,
		"objective": "M2 / Read the freight log",
		"hint": "Hold in the heart of Kepler while the recovered belt feeds the reader.",
		"briefing": "I can put the pit back on our grid. Keep the reader connected until we get a destination for that freight.",
		"done": "Ashfall Shipyards. Someone signed for it with a human fleet seal.",
	},
	# Chapter 4 / Ghost Fleet
	{
		"id": "muster", "title": "Empty Berths", "contact": "vance", "type": "recover",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(-620, 420, -970), "radius": 22.0, "site": "Muster slate", "required": 1,
		"credits": 2800, "research": 0,
		"objective": "M3 / Find the muster",
		"hint": "Select the gold slate on {sector_map}. Fly through its ring to recover the manifest.",
		"briefing": "Ashfall built the evacuation fleet. We never saw a single hull come home. Get me the yardmaster's muster slate.",
		"done": "Nineteen ships listed. Every captain signed off on the same empty passenger manifest.",
	},
	{
		"id": "ghost_tow", "title": "Ghost Tow", "contact": "brell", "type": "scan",
		"intercept": 1, "warning": "Brell / The launch just identified us as intruders. Contact on the approach lane!",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(-280, -250, -750), "radius": 38.0, "site": "Pilot launch", "required": 6, "drift": true,
		"credits": 3400, "research": 0,
		"objective": "M3 / Escort the launch",
		"hint": "Stay within 38 m of the launch as it circles. Match its motion with short strafes.",
		"briefing": "The pilot launch is still trying to berth a ship that isn't there. Ride beside it and copy its approach code.",
		"done": "Got it. The launch has been making that turn every ninety seconds for thirty years.",
	},
	{
		"id": "dry_dock", "title": "Dry Dock", "contact": "brell", "type": "scan",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(0, 0, -580), "radius": 48.0, "site": "Dock control", "required": 4, "align": true, "build": 1,
		"credits": 3700, "research": 1,
		"objective": "M3 / Sight down the dock",
		"hint": "Brake in the field and center AIM with {steer} to realign the clamps.",
		"briefing": "Clamps are frozen across the keel line. Give the yard a straight reference and I can wake the dock motors.",
		"done": "Clamps open. Someone welded a safe inside the last one.",
	},
	{
		"id": "keelhaul", "title": "Keel Marks", "contact": "sato", "type": "route",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(0, 0, -320), "radius": 48.0, "site": "Keel stamp", "required": 4,
		"route": [ExpeditionSites.HUBS[2] + Vector3(0, 0, 60), ExpeditionSites.HUBS[2] + Vector3(0, 0, 540), ExpeditionSites.HUBS[2] + Vector3(230, 210, 790)],
		"credits": 3700, "research": 1,
		"objective": "M3 / Trace the keel",
		"hint": "Cross the gold stamps in order through the central channel, then climb out past the lip.",
		"briefing": "Those are serial numbers under the paint. Fly the length of the cradle and let the scanner stitch them together.",
		"done": "These are sections of our missing defense ring. The fleet carried them out in pieces.",
	},
	{
		"id": "sealed_orders", "title": "Sealed Orders", "contact": "vance", "type": "recover",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(0, 0, 570), "radius": 22.0, "site": "Admiralty safe", "required": 1,
		"credits": 2800, "research": 0,
		"objective": "M3 / Open the safe",
		"hint": "Fly through the safe's gold marker to retrieve the orders.",
		"briefing": "I recognize the seal on that safe. My first posting was in the admiral's office. I used to press it into wax for him.",
		"done": "His orders name the hour of the invasion. He signed them eleven days before it began.",
	},
	{
		"id": "nineteen", "title": "Hull Nineteen", "contact": "brell", "type": "scan",
		"intercept": 2, "warning": "Brell / They picked up the dock motors. Hold the yard while I pull the plans.",
		"map": 2, "position": ExpeditionSites.HUBS[2], "radius": 48.0, "site": "Ashfall Shipyards", "required": 6, "build": 2,
		"credits": 4800, "research": 2,
		"objective": "M3 / Restore the yards",
		"hint": "Follow the axis back to the middle of Ashfall. Hold while the dock reads the hull plans.",
		"briefing": "The dry dock keeps a negative of every hull it stamps. Let me run the last one backward.",
		"done": "Hull nineteen was a dish. Put those ships together and the whole ring becomes a receiver.",
	},
	# Chapter 5 / The Choir
	{
		"id": "frontier_watch", "title": "Frontier Watch", "contact": "vance", "type": "kill",
		"map": 3, "kind": "Ravager", "required": 1,
		"credits": 5600, "research": 0,
		"objective": "M4 / Break a Ravager",
		"hint": "Bring a fitted ship or a wingmate. Deal damage to share credit for the Ravager kill.",
		"briefing": "The captured Meridian Relay just lit up on the same frequency. Take out a Ravager on the approach and we'll use the gap.",
		"done": "Lane clear. We've picked up a choir on the distress band.",
	},
	{
		"id": "understudy", "title": "Understudy", "contact": "sato", "type": "scan",
		"map": 3, "position": ExpeditionSites.HUBS[3] + Vector3(450, -290, -940), "radius": 48.0, "site": "Listening post", "required": 7, "quiet": true,
		"credits": 3800, "research": 1,
		"objective": "M4 / Isolate one voice",
		"hint": "Coast to a stop below 3 m/s inside the field. Keep lasers silent.",
		"briefing": "The Sylith can carry a thousand parts at once. Let the engines die away. Listen for the one voice that takes a breath.",
		"done": "It's the woman from Aegis. Port controller Ana Vale, calling evacuation launches by number.",
	},
	{
		"id": "crossfade", "title": "Crossfade", "contact": "brell", "type": "route",
		"intercept": 1, "warning": "Brell / The bypass is drawing fire. Push through the taps or turn and fight.",
		"map": 3, "position": ExpeditionSites.HUBS[3] + Vector3(0, 0, -630), "radius": 48.0, "site": "Relay tap", "required": 3, "build": 1,
		"route": [ExpeditionSites.HUBS[3] + Vector3(0, 0, -70), ExpeditionSites.HUBS[3] + Vector3(0, 0, 520)],
		"credits": 4300, "research": 0,
		"objective": "M4 / Bridge the taps",
		"hint": "Fly the gold rings in order straight through the relay bore.",
		"briefing": "Thread a bypass through Meridian. Each tap will drop a third of the Sylith voices off our circuit.",
		"done": "We're inside their relay. The human part keeps playing even with the choir cut out.",
	},
	{
		"id": "round", "title": "In the Round", "contact": "sato", "type": "scan",
		"intercept": 1, "warning": "Sato / Something followed Vale's voice back to the probe. Watch your flank.",
		"map": 3, "position": ExpeditionSites.HUBS[3] + Vector3(340, -220, 670), "radius": 38.0, "site": "Echo probe", "required": 6, "drift": true,
		"credits": 4600, "research": 1,
		"objective": "M4 / Follow the echo",
		"hint": "Stay inside the moving field. Follow the probe with {strafe_left} and {strafe_right} or short thrusts.",
		"briefing": "I've put Vale's call on a probe. Follow it through the outer lobe. I need to know where the ring is listening.",
		"done": "The Cinderite filters reject every sound except our old evacuation traffic. They built it to hear us leave.",
	},
	{
		"id": "reply_all", "title": "Return Address", "contact": "vance", "type": "scan",
		"map": 3, "position": ExpeditionSites.HUBS[3] + Vector3(0, 0, 560), "radius": 48.0, "site": "Reverse channel", "required": 5, "align": true,
		"credits": 4600, "research": 0,
		"objective": "M4 / Aim at Meridian",
		"hint": "Stop in the field. Turn to AIM and hold it on the nose to reverse the channel.",
		"briefing": "Point our receiver back at Meridian. I want to hear what answers when Vale gets to nineteen.",
		"done": "Jump coordinates. They're using the reply to steer an invasion fleet straight to Outpost 01.",
	},
	{
		"id": "solo", "title": "Solo", "contact": "sato", "type": "scan",
		"intercept": 2, "warning": "Sato / The choir went quiet. Incoming contacts at the relay!",
		"map": 3, "position": ExpeditionSites.HUBS[3], "radius": 48.0, "site": "Meridian Relay", "required": 7, "build": 2,
		"credits": 6000, "research": 2,
		"objective": "M4 / Take the relay",
		"hint": "Hold in Meridian's core to give Aegis control of the carrier.",
		"briefing": "Give me Meridian and I can lay a second voice over Vale's. Just long enough to change the destination.",
		"done": "Carrier captured. We have one phrase to get this right. Nineteen, you are clear to depart.",
	},
	# Chapter 6 / The Counterattack
	{
		"id": "breakwater", "title": "Breakwater", "contact": "vance", "type": "kill",
		"map": 3, "kind": "Ravager", "required": 2,
		"credits": 7400, "research": 1,
		"objective": "M4 / Screen Meridian",
		"hint": "Hunt Ravagers in M4. Wingmates who contribute can earn credit together.",
		"briefing": "The advance guard has turned on our broadcast. Intercept two Ravagers while Sato cuts the new message.",
		"done": "Meridian is still ours. The main fleet has started its approach.",
	},
	{
		"id": "false_harbor", "title": "False Harbor", "contact": "brell", "type": "route",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(0, 0, -650), "radius": 48.0, "site": "Decoy cradle", "required": 4,
		"route": [ExpeditionSites.HUBS[2] + Vector3(0, 0, -200), ExpeditionSites.HUBS[2] + Vector3(0, 0, 530), ExpeditionSites.HUBS[2] + Vector3(-310, 320, 840)],
		"credits": 5400, "research": 0,
		"objective": "M3 / Launch decoys",
		"hint": "Follow the gold hoops through Ashfall, then climb to the last ring.",
		"briefing": "Ashfall has a whole fleet of empty launch frames. Fly the release sequence. We'll send them out into the dark with your engine signature.",
		"done": "Nineteen false returns on the far side of the system. Now we need the ring to believe them.",
	},
	{
		"id": "last_passenger", "title": "Last Passenger", "contact": "vance", "type": "scan",
		"intercept": 2, "warning": "Vance / They picked the lifeboat out of the decoys. Cover the transfer!",
		"map": 2, "position": ExpeditionSites.HUBS[2] + Vector3(-570, 230, 610), "radius": 38.0, "site": "Lifeboat", "required": 7, "drift": true,
		"credits": 5000, "research": 1,
		"objective": "M3 / Rescue the crew",
		"hint": "Keep the moving lifeboat within 38 m for the full transfer. Follow its orbit.",
		"briefing": "A launch frame took a yard crew with it. They've ejected into the decoy lane. Get those people off my scope before we transmit.",
		"done": "All six accounted for. Send their names to me first this time.",
	},
	{
		"id": "cut_a_record", "title": "Cut a Record", "contact": "sato", "type": "scan",
		"intercept": 1, "warning": "Sato / The cutter has company. Clear the approach before you line up.",
		"map": 1, "position": ExpeditionSites.HUBS[1] + Vector3(0, 0, 580), "radius": 48.0, "site": "Master cutter", "required": 6, "align": true,
		"credits": 5200, "research": 1,
		"objective": "M2 / Cut the message",
		"hint": "Stop in the field and center AIM on Kepler with {steer}.",
		"briefing": "Kepler has one clean wafer left in the cutter. Hold the beam steady. I'm putting Vale's own words back in her mouth.",
		"done": "The ring accepted the false coordinates. It's waiting for the count.",
	},
	{
		"id": "breath", "title": "One Breath", "contact": "sato", "type": "scan",
		"map": 0, "position": ExpeditionSites.HUBS[0] + Vector3(0, 0, 610), "radius": 48.0, "site": "Aegis uplink", "required": 6, "quiet": true,
		"credits": 5200, "research": 0,
		"objective": "M1 / Find the pause",
		"hint": "At Aegis hold below 3 m/s with lasers idle to catch the pause.",
		"briefing": "We have to come in on her breath. Any noise and the choir will drown us out. Let the ship go quiet.",
		"done": "Seventeen. Eighteen. Pilot, take us home.",
	},
	{
		"id": "clear_to_depart", "title": "Clear to Depart", "contact": "vance", "type": "route",
		"intercept": 2, "warning": "Vance / They're closing on Aegis. Run the rings. I'll keep the channel open.",
		"map": 0, "position": ExpeditionSites.HUBS[0] + Vector3(0, 0, 330), "radius": 48.0, "site": "Firing sequence", "required": 3,
		"route": [ExpeditionSites.HUBS[0], ExpeditionSites.HUBS[0] + Vector3(0, 0, -540)],
		"credits": 10000, "research": 3,
		"objective": "M1 / Send the call",
		"hint": "Fly the final three rings through Aegis in order. The last ring transmits to all four sectors.",
		"briefing": "Kepler has the voice. Ashfall has the ghosts. Meridian is listening. Fly the signal down the spine of Aegis. On your mark, pilot.",
		"done": "They turned. The fleet jumped after the decoys. Outpost 01 is safe. We shut down every transmitter, but Vale kept counting. At twenty, she said your name.",
	},
]
# Controls taught by each step's pop-up: input actions shown as key caps, then the
# explanation. A row is ticked when the pilot presses any of its actions.
const CONTROLS := {
	"comms_check": [
		[["steer"], "Hold and move mouse to steer"],
		[["forward", "backward"], "Thrust forward / reverse"],
		[["strafe_left", "strafe_right"], "Strafe sideways"],
	],
	"survey_run": [
		[["sector_map"], "Map: click the survey point"],
		[["autopilot"], "Autopilot to your selection"],
		[["boost"], "Boost while energy lasts"],
	],
	"dead_air": [
		[["cruise"], "Hold with thrust for cruise"],
		[["field_journal"], "Explore nearby transmissions"],
		[["autopilot"], "Fly to a plotted signal"],
	],
	"ring_scan": [
		[["move_up", "move_down"], "Climb / descend"],
		[["backward"], "Reverse to stop in the field"],
		[[HudLayout.ACTION], "Arrange HUD panels"],
	],
	"first_contact": [
		[["cycle_target"], "Lock the alien nearest your aim"],
		[["select_target"], "Or click a ship to lock it"],
		[["fire"], "Toggle automatic lasers"],
	],
	"heavier_resistance": [
		[["rocket"], "Fire a single rocket"],
		[["launcher"], "Load, then fire launcher"],
		[["quickslot_1", "quickslot_2"], "Switch laser ammunition"],
	],
	"black_box": [
		[["sector_map"], "Find the recorder on the map"],
		[["autopilot"], "Autopilot stops right at it"],
	],
	"field_salvage": [
		[["cycle_target"], "Lock an alien"],
		[["fire"], "Destroy it, fly into its loot"],
	],
	"beacon_parts": [
		[["repair"], "Repair at the outpost"],
		[["station_shop"], "Shop and sell spare cargo"],
		[["contracts"], "Quests: deliver Cinderite"],
	],
	"light_beacon": [
		[["ship_equipment"], "Fit equipment at the station"],
		[["move_up", "move_down"], "Climb / descend to the mast"],
	],
	"standing_orders": [
		[["contracts"], "Open Quests and accept a hunt"],
		[["jump_gate"], "Jump through a gate (later)"],
	],
	"industry_online": [
		[["pause_game"], "Menu, then FOUNDRY"],
		[["contracts"], "Quests: reread the briefing"],
	],
	"countermeasures": [
		[["sector_map"], "Map: select Outpost 01"],
		[["autopilot"], "Autopilot home"],
		[["pause_game"], "Menu, then RESEARCH"],
	],
	"raw_supply": [
		[["pause_game"], "Menu, then FOUNDRY"],
		[["contracts"], "Quests: reread the briefing"],
	],
	"field_test": [
		[["cycle_target"], "Lock an alien"],
		[["fire"], "Toggle automatic lasers"],
		[["contracts"], "Take a hunt for the same kills"],
	],
	"supply_line": [
		[["pause_game"], "Menu, then FOUNDRY > Transport"],
		[["station_shop"], "Shop: sell delivered cargo"],
	],
	"shield_samples": [
		[["rocket"], "Fire a single rocket"],
		[["launcher"], "Load, then fire launcher"],
		[["repair"], "Repair between fights"],
	],
}
# Rows may also name HudLayout.ACTION, ticked when the pilot opens the HUD editor.
const POSITIONAL := ["reach", "scan", "recover", "route"]
const BEACON_STEP := 8


## The position of a step id in STEPS, or -1 for an unknown id.
static func index(id: String) -> int:
	return STEPS.find_custom(func(step: Dictionary) -> bool: return step["id"] == id)


static func empty() -> Dictionary:
	return {"step": 0, "progress": 0}


# Pilots without saved progress start at the first step; no save migration is needed.
static func state(equipment: Dictionary) -> Dictionary:
	return equipment.get("story", empty())


static func valid(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 2 or not Skylab.integer(value.get("step"), 0, STEPS.size()):
		return false
	var limit := 0 if int(value["step"]) == STEPS.size() else int(STEPS[int(value["step"])]["required"]) - 1
	return Skylab.integer(value.get("progress"), 0, limit)


static func normalize(value: Dictionary) -> void:
	value["step"] = int(value["step"])
	value["progress"] = int(value["progress"])


static func complete(story: Dictionary) -> bool:
	return int(story["step"]) >= STEPS.size()


# Empty input means no story is available, as before the first inventory arrives.
static func current(story: Dictionary) -> Dictionary:
	return {} if story.is_empty() or complete(story) else STEPS[int(story["step"])]


## Count one event toward the current step. Returns the next state with any step
## reward, or an empty dictionary when the event does not apply.
static func advance(story: Dictionary, type: String, amount: int = 1, kind: String = "") -> Dictionary:
	var step := current(story)
	if step.is_empty() or step["type"] != type or amount < 1 or (step.has("kind") and step["kind"] != kind):
		return {}
	var progress := int(story["progress"]) + amount
	if progress < int(step["required"]):
		return {"story": {"step": story["step"], "progress": progress}, "credits": 0, "research": 0, "lab": {}, "finished": {}}
	return {"story": {"step": int(story["step"]) + 1, "progress": 0}, "credits": step["credits"], "research": step["research"], "lab": step.get("lab", {}), "finished": step}


static func can_skip(story: Dictionary) -> bool:
	return not story.is_empty() and int(story["step"]) < chapter_start(2)


## Only the onboarding chapters may be skipped.
static func skip(story: Dictionary) -> Dictionary:
	if not can_skip(story):
		return {}
	var credits := 0
	var research := 0
	var lab := {}
	var finish := chapter_end(chapter(int(story["step"])))
	for index in range(int(story["step"]), finish):
		credits += int(STEPS[index]["credits"])
		research += int(STEPS[index]["research"])
		for resource: String in STEPS[index].get("lab", {}):
			lab[resource] = int(lab.get(resource, 0)) + int(STEPS[index]["lab"][resource])
	return {"story": {"step": finish, "progress": 0}, "credits": credits, "research": research, "lab": lab, "finished": {}}


## The chapter containing a step index; a finished story belongs to the last chapter.
static func chapter(index: int) -> int:
	var found := 0
	for number in CHAPTERS.size():
		if int(CHAPTERS[number]["start"]) <= mini(index, STEPS.size() - 1):
			found = number
	return found


static func chapter_start(number: int) -> int:
	return CHAPTERS[number]["start"]


static func chapter_end(number: int) -> int:
	return STEPS.size() if number + 1 >= CHAPTERS.size() else int(CHAPTERS[number + 1]["start"])


## Pay an `advance` or `skip` result into a copied pilot record and save the new
## position. Credits saturate at the wallet cap; lab stock stops at storage capacity.
static func pay(pilot: Dictionary, result: Dictionary) -> void:
	pilot["credits"] = mini(PilotStore.MAX_CREDITS, int(pilot["credits"]) + int(result["credits"]))
	Research.add_points(pilot["equipment"], result["research"])
	var lab: Dictionary = pilot["skylab"]
	var capacities := Skylab.capacities(lab)
	for resource: String in result["lab"]:
		var stock := int(lab["inventory"][resource])
		lab["inventory"][resource] = maxi(stock, mini(capacities[resource], stock + int(result["lab"][resource])))
	pilot["equipment"]["story"] = result["story"]


## Count a station or Skylab event inside the caller's transaction.
static func record(pilot: Dictionary, type: String, kind: String = "") -> void:
	var result := advance(state(pilot["equipment"]), type, 1, kind)
	if not result.is_empty():
		pay(pilot, result)


## The Skylab command that just succeeded, as a story event.
static func record_lab(pilot: Dictionary, action: String, payload: Dictionary) -> void:
	var module: Variant = payload.get("module", "")
	if action in ["upgrade", "build_instant"]:
		record(pilot, "lab_upgrade", "collector" if Skylab.COLLECTORS.has(module) else str(module))
	elif action in ["ship", "ship_instant"]:
		record(pilot, "lab_ship")


## A confirmation suffix when a transaction also finished a story step.
static func progress_notice(previous: Dictionary, story: Dictionary) -> String:
	if previous.is_empty() or int(story["step"]) != int(previous["step"]) + 1:
		return ""
	var finished: Dictionary = STEPS[int(previous["step"])]
	return " %s complete: %s." % [finished["title"], reward_text(finished["credits"], finished["research"], finished.get("lab", {}))]


## A route saves completed hoops in progress. Drift follows the authoritative
## simulation clock so reconnecting pilots see the same orbit as the server.
static func site(story: Dictionary, map: int, tick: float = 0.0) -> Dictionary:
	var step := current(story)
	if step.is_empty() or not step["type"] in POSITIONAL or step["map"] != map:
		return {}
	if step["type"] == "route" and int(story["progress"]) > 0:
		step = step.duplicate()
		step["position"] = step["route"][int(story["progress"]) - 1]
	elif step.get("drift", false):
		var phase := tick * 0.18 / Engine.physics_ticks_per_second
		step = step.duplicate()
		step["position"] += Vector3(cos(phase), sin(phase), 0.0) * 108.0
	return step


## The client uses the same sampling rules to preview uninterrupted scan time.
static func on_site(step: Dictionary, ship: SpaceShip) -> bool:
	if not ship.alive or ship.map_id != step["map"] or ship.position.distance_to(site_position(step)) > step["radius"]:
		return false
	if step.get("quiet", false):
		return ship.velocity.length() <= 3.0 and ship.shot_cooldown <= 0.0
	if step.get("align", false):
		return -ship.basis.z.dot(ship.position.direction_to(ExpeditionSites.hub(ship.map_id))) >= cos(deg_to_rad(12.0))
	return true


static func site_position(step: Dictionary) -> Vector3:
	return SectorMaps.origin(step["map"]) + step["position"]


static func objective(story: Dictionary, scan_seconds: float = 0.0) -> String:
	var step := current(story)
	if step.is_empty():
		return "Story complete."
	var progress := float(story["progress"])
	if step["type"] == "scan":
		progress = minf(scan_seconds, step["required"])
		return "%s  %d / %d s" % [step["objective"], floori(progress), step["required"]]
	if int(step["required"]) > 1:
		return "%s  %d / %d" % [step["objective"], int(progress), step["required"]]
	return step["objective"]


## The in-flight transmission for a step: speaker call sign and briefing.
static func transmission(step: Dictionary, text_key: String = "briefing") -> String:
	return "%s: %s" % [CONTACTS[step["contact"]]["call"], step[text_key]]


static func reward_text(credits: int, research: int, lab: Dictionary = {}) -> String:
	var text := "+%s CR" % StationShop.credits_text(credits)
	text += (" and +%d research points" % research) if research > 0 else ""
	return text + (" and %s in Foundry" % CargoResources.describe(lab) if not lab.is_empty() else "")


## Transmission after a completed step: its closing line, reward and the next briefing.
static func completion_notice(finished: Dictionary, story: Dictionary) -> String:
	var parts: PackedStringArray = []
	for line: Array in completion_lines(finished, story):
		parts.append("%s: %s" % [CONTACTS[line[0]]["call"], line[1]])
	return "\n".join(parts)


## The same transmission as [contact, text] lines, one per speaker.
static func completion_lines(finished: Dictionary, story: Dictionary) -> Array:
	var closing := "%s %s." % [finished["done"], reward_text(finished["credits"], finished["research"], finished.get("lab", {}))]
	var next := current(story)
	var step := int(story["step"])
	if next.is_empty() or step == chapter_start(chapter(step)):
		closing += " %s complete." % CHAPTERS[chapter(step - 1)]["title"]
	if next.is_empty():
		return [[finished["contact"], closing]]
	if next["contact"] == finished["contact"]:
		return [[finished["contact"], closing + "\n" + next["briefing"]]]
	return [[finished["contact"], closing], [next["contact"], next["briefing"]]]


## Replace {action} names with the player's current bindings.
static func hint(step: Dictionary, source_map: int = -1) -> String:
	var text: String = step.get("hint", "")
	if source_map >= 0 and step.has("map") and source_map != step["map"]:
		var hop := SectorMaps.first_hop(source_map, step["map"])
		if hop >= 0:
			text = "{sector_map} / Connected maps: select %s. Fly within 50 m of the %s gate and press {jump_gate}." % [SectorMaps.code(step["map"]), SectorMaps.code(hop)]
	var start := text.find("{")
	while start >= 0:
		var finish := text.find("}", start)
		if finish < 0:
			break
		var action := text.substr(start + 1, finish - start - 1)
		var label := GameSettings.binding_text(action)
		text = text.substr(0, start) + label + text.substr(finish + 1)
		start = text.find("{", start + label.length())
	return text
