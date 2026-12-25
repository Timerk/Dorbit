extends "res://tests/hunting_contracts_test.gd"
## Gate part rules for every gate, the Vashar operation, assembly, preview gates,
## a full Vashar run with lives, waves, escorts, victory and collapse, and full
## runs of every further gate.


const VASHAR := "vashar"
const KORRATH := "korrath"
const SYLITH := "sylith"
const VMAP := 4
const KMAP := 5


func run_rules() -> void:
	var gates := GalaxyGates.empty()
	var vashar := GalaxyGates.info(VASHAR)
	var operation: Dictionary = vashar["signal"]
	check(GalaxyGates.valid(gates, VASHAR) and GalaxyGates.valid_collection({}), "Empty gate progress is valid")
	for invalid: Variant in [null, {"parts": 0}, {"parts": -1, "signal": "available", "progress": 0}, {"parts": 1000, "signal": "available", "progress": 0},
			{"parts": 0, "signal": "unknown", "progress": 0}, {"parts": 0, "signal": "available", "progress": 1},
			{"parts": 0, "signal": "active", "progress": operation["required"]}, {"parts": 0, "signal": "done", "progress": 0, "extra": 1}]:
		check(not GalaxyGates.valid(invalid, VASHAR), "Malformed gate state is rejected: %s" % JSON.stringify(invalid))
	check(not GalaxyGates.valid_collection({"unknown": gates}) and not GalaxyGates.valid_collection([gates]), "Unknown gates and non-dictionaries are rejected")
	check(GalaxyGates.valid({"parts": 0, "signal": "active", "progress": 9}, KORRATH) and not GalaxyGates.valid({"parts": 0, "signal": "active", "progress": 9}, VASHAR),
		"Operation progress is bounded by each gate's own requirement")
	var equipment := Equipment.starter()
	equipment["gates"] = {VASHAR: {"parts": 7, "signal": "active", "progress": 3}, KORRATH: {"parts": 2, "signal": "available", "progress": 0}}
	check(Equipment.valid(equipment), "Saved progress for several gates keeps equipment valid")
	equipment["gates"] = {VASHAR: {"parts": 7, "signal": "active", "progress": 99}}
	check(not Equipment.valid(equipment), "Equipment with impossible gate progress is rejected")
	check(GalaxyGates.accept_blocker(gates, VASHAR).is_empty() and not GalaxyGates.assemble_blocker(gates, VASHAR).is_empty(), "A new pilot can trace the signal but cannot assemble")
	var plain := GalaxyGates.collect(gates, VASHAR, 2, 2)
	check(plain["gates"]["parts"] == 2 and plain["gates"]["progress"] == 0 and not plain["completed"], "Parts outside the operation only add to stock")
	var active := {"parts": 0, "signal": "active", "progress": 6}
	var partial := GalaxyGates.collect(active, VASHAR, 1, 1)
	check(GalaxyGates.collect(active, VASHAR, 3, 0)["gates"] == {"parts": 3, "signal": "active", "progress": 6}, "Parts from other maps add stock without operation progress")
	check(partial["gates"] == {"parts": 1, "signal": "active", "progress": 7} and partial["credits"] == 0, "Operation parts advance progress")
	var done := GalaxyGates.collect(partial["gates"], VASHAR, 3, 3)
	check(done["completed"] and done["gates"] == {"parts": 4 + operation["parts"], "signal": "done", "progress": 0}
		and done["credits"] == operation["credits"] and done["research"] == operation["research"], "The final part decodes the cache once")
	check(not GalaxyGates.accept_blocker(done["gates"], VASHAR).is_empty(), "A decoded signal waits for the next gate")
	check(GalaxyGates.collect({"parts": 998, "signal": "available", "progress": 0}, VASHAR, 5, 5)["gates"]["parts"] == GalaxyGates.MAX_PARTS, "Stock is capped")
	var assembled := GalaxyGates.assemble({"parts": 23, "signal": "done", "progress": 0}, VASHAR)
	check(assembled == {"parts": 3, "signal": "available", "progress": 0}, "Assembly consumes one gate and reopens the signal")
	check(GalaxyGates.assemble({"parts": 30, "signal": "available", "progress": 0}, KORRATH)["parts"] == 6, "Each gate consumes its own part count")
	var rng := RandomNumberGenerator.new()
	for attempt in range(50):
		check(GalaxyGates.roll_parts("Scout", rng, []).is_empty() and GalaxyGates.roll_parts("Shardling", rng, []).is_empty() and GalaxyGates.roll_parts("Husk", rng, []).is_empty(),
			"Home-map and arena aliens carry no parts")
		check(int(GalaxyGates.roll_parts("Skirmisher", rng, [VASHAR]).get(VASHAR, 0)) >= 1, "The operation guarantees a part")
		check(not GalaxyGates.roll_parts("Skirmisher", rng, []).has(KORRATH), "Korrath parts only come from the deeper maps")
	check(GalaxyGates.wave_counts(VASHAR, 0, 1) == {"Shardling": 3} and GalaxyGates.wave_counts(VASHAR, 1, 3) == {"Shardling": 8},
		"Waves scale with pilots and stay within the arena pool")
	check(GalaxyGates.wave_counts(VASHAR, 6, 10)["Mothership"] == 1, "The boss wave has one mothership at any group size")
	for gate_id: String in GalaxyGates.ORDER:
		var definition := GalaxyGates.info(gate_id)
		check(str(GalaxyGates.pool_kinds(gate_id)) == str(SectorMaps.MAPS[definition["map"]]["aliens"]), "%s arena roster matches its pool" % definition["name"])
		check(GalaxyGates.for_map(definition["map"]) == gate_id and SectorMaps.SPECIAL_GATES[0][definition["map"]] == definition["portal"], "%s has its own arena and Outpost 01 portal" % definition["name"])
		check(Equipment.MODELS.has(definition["reward"]["item"]) and not Equipment.purchase_blocker(definition["reward"]["item"]).is_empty(), "%s rewards an item the shop does not sell" % definition["name"])
		for wave: Dictionary in definition["waves"]:
			for kind: String in wave:
				check(Alien.TYPES.has(kind) and CargoResources.LOOT.has(kind) and int(wave[kind]) <= int(definition["pool"][kind]), "%s wave aliens exist and fit the pool" % definition["name"])
		check(definition["waves"].back().has(definition["boss"]) and definition["pool"].has(definition["escort"]), "%s ends with its boss and escorts" % definition["name"])
		var final_wave: int = definition["waves"].size() - 1
		check(int(GalaxyGates.wave_counts(gate_id, final_wave, 10)[definition["escort"]]) <= int(definition["pool"][definition["escort"]]) - GalaxyGates.ESCORTS,
			"%s boss wave leaves dormant escorts at any group size" % definition["name"])
		check(float(Alien.TYPES[definition["boss"]]["range"]) < 310.0, "%s boss stays out-ranged by pilot lasers" % definition["name"])
	check(SectorMaps.first_hop(VMAP, 1) == 0 and SectorMaps.first_hop(KMAP, 2) == 0, "Routing out of an arena leads through its exit to M1")


func saved(server: Sector, client: Sector, gate_id: String = VASHAR) -> Dictionary:
	return GalaxyGates.state(server.session.store.pilots[server.session.pilot_ids[client.multiplayer.get_unique_id()]]["equipment"], gate_id)


func move_to(server: Sector, client: Sector, map: int) -> void:
	var id := client.multiplayer.get_unique_id()
	# Follow real gate connections; arenas connect only to Outpost 01.
	while server.session.ships[id].map_id != map:
		var current := server.session.ships[id].map_id
		var hop := 0
		if SectorMaps.GATES.get(current, {}).has(map) or (current == 0 and GalaxyGates.is_arena(map)):
			hop = map
		elif not GalaxyGates.is_arena(current) and not GalaxyGates.is_arena(map):
			hop = SectorMaps.first_hop(current, map)
		server.session.transfer(id, hop)
		await wait_until(func(): return client.map_id == hop)


## Wait for the authoritative visit, life and fitting before sending. Keep the
## ship at the station until the action has a reply.
func request(server: Sector, client: Sector, action: String, gate_id: String = VASHAR) -> void:
	await move_to(server, client, 0)
	station(server, client)
	var combat := client.session.combat
	var id := client.multiplayer.get_unique_id()
	var pilot_id := server.session.pilot_ids[id]
	var revision: int = server.session.store.pilots[pilot_id]["equipment"]["revision"]
	# A gate closing can return the server ship to M1 before the client sees
	# the transfer. Each transfer increments the life sent with station actions.
	var visit := server.session.ships[id].map_visit
	var life: int = server.session.combat.records[id]["life"]
	var station_ready := func() -> bool:
		return (not combat.station_pending and combat.inventory.get("revision", -1) == revision
			and client.player.map_visit == visit and int(client.player.get_meta("life", 0)) == life)
	var deadline := Time.get_ticks_msec() + 8000
	while client.session.active and not station_ready.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	var ready: bool = client.session.active and station_ready.call()
	check(ready, "Station is ready for %s / %s (status=%s, revision=%s/%d, visit=%d/%d, life=%s/%d, pending=%s)" % [
		action, gate_id, client.session.status, combat.inventory.get("revision", -1), revision,
		client.player.map_visit, visit, client.player.get_meta("life", 0), life, combat.station_pending])
	if not ready:
		return
	combat.request_station(action, gate_id)
	if gate_id == SYLITH and action == "gate_signal":
		# A previous gate's reward can arrive while a different gate's action is pending.
		combat.station_result(combat.inventory, "")
		check(combat.station_pending, "An unsolicited inventory update leaves Relay Intercept pending")
	deadline = Time.get_ticks_msec() + 8000
	while client.session.active and (combat.station_pending or combat.station_message.is_empty()) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(client.session.active and not combat.station_pending and not combat.station_message.is_empty(),
		"Station reply for %s / %s (status=%s, reply=%s)" % [action, gate_id, client.session.status, combat.station_message])


# Kill one alien on `map` with the listed pilots contributing; returns its loot box ID.
func kill_on_map(server: Sector, map: int, clients: Array[Sector]) -> int:
	var alien: Alien = server.map_rosters[map].values()[0]
	alien.reset_encounter()
	for client in clients:
		await move_to(server, client, map)
		var ship := server.session.ships[client.multiplayer.get_unique_id()]
		ship.position = alien.home_position + Vector3(0, 0, 80)
		alien.take_damage(1, ship)
	var before := server.loot.next_id
	alien.take_damage(alien.max_hull + alien.max_shield + 1.0, server.session.ships[clients.back().multiplayer.get_unique_id()])
	return server.loot.next_id if server.loot.next_id != before else -1


func pick_up(server: Sector, client: Sector, drop_id: int) -> void:
	var ship := server.session.ships[client.multiplayer.get_unique_id()]
	ship.position = server.loot.drops[drop_id]["position"]
	server.session.combat.collect_loot()
	await settle(0.05)


# Places a server-owned box directly, for pickup cases a kill cannot pin down.
func click_control(client: Sector, control: Control) -> void:
	var point := control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		event.pressed = pressed
		event.position = point
		client.get_viewport().push_input(event)
	await settle(0.05)


# `parts` maps gate IDs to part counts.
func place_box(server: Sector, map: int, position: Vector3, parts: Dictionary, resources: Dictionary = {}) -> int:
	server.loot.next_id += 1
	var data := {"map": map, "position": position, "resources": resources, "ttl": ResourceLoot.LIFETIME}
	if not parts.is_empty():
		data["parts"] = parts
	server.loot.change(server.loot.next_id, data)
	return server.loot.next_id


func enter(server: Sector, client: Sector, arena: int = VMAP) -> String:
	var id := client.multiplayer.get_unique_id()
	await move_to(server, client, 0)
	var ship := server.session.ships[id]
	ship.position = SectorMaps.gate_position(0, arena)
	server.session.jump_until.erase(id)
	var reason := server.session.jump(id, server.session.combat.records[id]["life"], arena)
	# Leave the protected arrival zone so the pilot can fight.
	ship.position = SectorMaps.origin(arena) + Vector3(0, 0, 200)
	return reason


func clear_wave(server: Sector, client: Sector) -> void:
	var ship := server.session.ships[client.multiplayer.get_unique_id()]
	for alien: Alien in server.session.combat.gate.wave_aliens.duplicate():
		if alien.alive:
			ship.position = alien.position + Vector3(0, 0, 60)
			alien.take_damage(alien.max_hull + alien.max_shield + 1.0, ship)


# Pilots on different maps never see each other, so wait for snapshots rather
# than the shared-map convergence used by other suites.
func sync(server: Sector) -> void:
	var expected := server.session.snapshot_sequence + 1
	var synced := func() -> bool:
		for viewport in worlds:
			var peer := viewport.get_child(0) as Sector
			if peer != null and peer != server and peer.session.active and peer.session.player_sequences.get(peer.multiplayer.get_unique_id(), -1) < expected:
				return false
		return true
	for attempt in range(160):
		server.session.send_snapshot()
		await settle(0.05) # Resend interval, not a synchronization delay.
		if synced.call():
			break
	check(synced.call(), "Every pilot receives its own state from a fresh snapshot")
	# Reliable gate and loot events travel apart from snapshots; a round trip
	# shows each pilot has received those the server sent earlier.
	for viewport in worlds:
		var peer := viewport.get_child(0) as Sector
		if peer != null and peer != server and peer.session.active:
			await server_round_trip(peer)


func run() -> void:
	run_rules()
	var server := make_sector("GateServer", true, CONTRACT_PORT)
	var pilot := make_sector("GatePilot")
	var partner := make_sector("GatePartner")
	await connect_pilot(pilot, 0)
	await connect_pilot(partner, 1)
	if server.session.ships.size() != 2:
		check(false, "Gate pilots authenticate")
		finish()
		return
	var store := server.session.store
	var combat := server.session.combat
	var gate := combat.gate
	var id := pilot.multiplayer.get_unique_id()
	var partner_id := partner.multiplayer.get_unique_id()
	var pilot_id: String = server.session.pilot_ids[id]
	check(saved(server, pilot) == GalaxyGates.empty(), "Existing pilots start without gate parts")
	for alien: Alien in server.map_rosters[VMAP].values():
		check(not alien.alive, "Arena aliens are dormant before any run")

	# Signal Anomaly: guaranteed M2 parts, pickup without cargo space and the cache reward.
	await request(server, pilot, "gate_signal")
	check(saved(server, pilot)["signal"] == "active" and pilot.session.combat.inventory["gates"][VASHAR]["signal"] == "active", "Accepting the operation is saved and published")
	await request(server, pilot, "gate_signal")
	check(pilot.session.combat.station_message.contains("already active"), "An active operation cannot be accepted twice")
	var next := store.pilots.duplicate(true)
	next[pilot_id]["cargo"]["starter"] = {"prometium": CargoResources.capacity(next[pilot_id]["equipment"])}
	check(store.persist(next), "Fill the pilot's cargo hold")
	combat.cargo_holds[id] = next[pilot_id]["cargo"].duplicate(true)
	var credits: int = combat.records[id]["credits"]
	var drop: int = await kill_on_map(server, 1, [pilot])
	check(drop >= 0 and int(server.loot.drops[drop].get("parts", {}).get(VASHAR, 0)) >= 1, "An M2 kill during the operation carries a gate part")
	var carried := int(server.loot.drops[drop]["parts"][VASHAR])
	await pick_up(server, pilot, drop)
	check(saved(server, pilot)["parts"] == carried and saved(server, pilot)["progress"] == mini(carried, GalaxyGates.info(VASHAR)["signal"]["required"] - 1), "Gate parts are collected and saved with a full cargo hold")
	check(pilot.audio.last_played.has("cargo") and not partner.audio.last_played.has("cargo"), "A parts-only pickup sounds for its collector")
	check(server.loot.drops.has(drop) and not server.loot.drops[drop].has("parts"), "Resources stay in the box when the hold is full")
	var partner_drop: int = await kill_on_map(server, 1, [partner])
	check(partner_drop < 0 or int(server.loot.drops[partner_drop].get("parts", {}).get(VASHAR, 0)) <= 1, "Pilots without the operation get only random parts")
	# A closer pilot without the operation cannot take the operation pilot's parts.
	var shared: int = await kill_on_map(server, 1, [pilot])
	var before_shared: int = saved(server, pilot)["parts"]
	server.session.ships[partner_id].position = server.loot.drops[shared]["position"]
	server.session.ships[id].position = server.loot.drops[shared]["position"] + Vector3(6, 0, 0)
	combat.collect_loot()
	await settle(0.05)
	check(saved(server, pilot)["parts"] > before_shared, "Gate parts go to the in-range pilot running the operation first")
	# A full stock never destroys parts: the remainder passes on or stays boxed.
	var partner_key: String = server.session.pilot_ids[partner_id]
	var before_full := store.pilots.duplicate(true)
	await move_to(server, pilot, 2)
	await move_to(server, partner, 2)
	next = store.pilots.duplicate(true)
	next[pilot_id]["equipment"]["gates"][VASHAR]["parts"] = GalaxyGates.MAX_PARTS - 1
	next[partner_key]["equipment"]["gates"] = {VASHAR: GalaxyGates.empty()}
	check(store.persist(next), "Seed a nearly full gate-part stock")
	var spot: Vector3 = server.session.ships[id].position
	server.session.ships[partner_id].position = spot + Vector3(4, 0, 0)
	var full_box := place_box(server, 2, spot, {VASHAR: 3})
	combat.collect_loot()
	await settle(0.05)
	check(saved(server, pilot)["parts"] == GalaxyGates.MAX_PARTS and saved(server, partner)["parts"] == 2 and not server.loot.drops.has(full_box), "Parts beyond a full stock go to the next pilot in range")
	next = store.pilots.duplicate(true)
	next[partner_key]["equipment"]["gates"][VASHAR]["parts"] = GalaxyGates.MAX_PARTS - 1
	check(store.persist(next), "Leave room for one more part")
	var first_box := place_box(server, 2, spot, {VASHAR: 1})
	full_box = place_box(server, 2, spot, {VASHAR: 1})
	combat.collect_loot()
	await settle(0.05)
	check(saved(server, partner)["parts"] == GalaxyGates.MAX_PARTS and not server.loot.drops.has(first_box) and server.loot.drops.has(full_box) and int(server.loot.drops[full_box]["parts"][VASHAR]) == 1, "Pickup counts parts assigned earlier in the same pass")
	combat.collect_loot()
	await settle(0.05)
	check(server.loot.drops.has(full_box) and int(server.loot.drops[full_box]["parts"][VASHAR]) == 1, "Parts nobody can hold stay in the box")
	server.loot.change(full_box, {})
	next = store.pilots.duplicate(true)
	for key: String in [pilot_id, partner_key]:
		if before_full[key]["equipment"].has("gates"):
			next[key]["equipment"]["gates"] = before_full[key]["equipment"]["gates"]
		else:
			next[key]["equipment"].erase("gates")
	check(store.persist(next), "Restore gate-part stocks")
	# A mixed box: the pilot running the Korrath operation gets its M3 part even
	# though a closer pilot runs the Vashar one, who takes the Vashar part.
	next = store.pilots.duplicate(true)
	var partner_gates: Dictionary = next[partner_key]["equipment"].get("gates", {}).duplicate(true)
	next[partner_key]["equipment"]["gates"] = partner_gates.merged({KORRATH: {"parts": 0, "signal": "active", "progress": 0}}, true)
	check(store.persist(next), "Start the partner's Korrath operation")
	var vashar_before: int = saved(server, pilot)["parts"]
	var mixed := place_box(server, 2, spot, {VASHAR: 1, KORRATH: 1})
	combat.collect_loot()
	await settle(0.05)
	check(not server.loot.drops.has(mixed) and saved(server, partner, KORRATH)["parts"] == 1 and saved(server, partner, KORRATH)["progress"] == 1
		and saved(server, pilot, KORRATH)["parts"] == 0 and saved(server, pilot)["parts"] == vashar_before + 1, "A mixed box sends each operation's part to the pilot running it on its map")
	next = store.pilots.duplicate(true)
	if partner_gates.is_empty():
		next[partner_key]["equipment"].erase("gates")
	else:
		next[partner_key]["equipment"]["gates"] = partner_gates
	check(store.persist(next), "Restore the partner's operations")
	# M3 has no gate to Outpost 01; return through M2 like a pilot would.
	await move_to(server, pilot, 1)
	await move_to(server, partner, 1)
	# An M4 box: the guaranteed Sylith part reaches the pilot running Relay
	# Intercept, while the closer pilot takes the random Vashar and Korrath parts.
	await move_to(server, pilot, 3)
	await move_to(server, partner, 3)
	next = store.pilots.duplicate(true)
	partner_gates = next[partner_key]["equipment"].get("gates", {}).duplicate(true)
	next[partner_key]["equipment"]["gates"] = partner_gates.merged({SYLITH: {"parts": 0, "signal": "active", "progress": 0}}, true)
	check(store.persist(next), "Start the partner's Sylith operation")
	spot = server.session.ships[id].position
	server.session.ships[partner_id].position = spot + Vector3(4, 0, 0)
	vashar_before = saved(server, pilot)["parts"]
	var korrath_before: int = saved(server, pilot, KORRATH)["parts"]
	mixed = place_box(server, 3, spot, {VASHAR: 1, KORRATH: 1, SYLITH: 1})
	combat.collect_loot()
	await settle(0.05)
	check(not server.loot.drops.has(mixed) and saved(server, partner, SYLITH)["parts"] == 1 and saved(server, partner, SYLITH)["progress"] == 1
		and saved(server, pilot, SYLITH)["parts"] == 0 and saved(server, pilot)["parts"] == vashar_before + 1 and saved(server, pilot, KORRATH)["parts"] == korrath_before + 1,
		"An M4 box sends its Sylith part to the Relay Intercept pilot and the rest to the nearest pilot")
	next = store.pilots.duplicate(true)
	if partner_gates.is_empty():
		next[partner_key]["equipment"].erase("gates")
	else:
		next[partner_key]["equipment"]["gates"] = partner_gates
	check(store.persist(next), "Restore the partner's operations")
	await move_to(server, pilot, 1)
	await move_to(server, partner, 1)
	for attempt in range(GalaxyGates.info(VASHAR)["signal"]["required"]):
		if saved(server, pilot)["signal"] != "active":
			break
		var box: int = await kill_on_map(server, 1, [pilot])
		await pick_up(server, pilot, box)
	var after := saved(server, pilot)
	check(after["signal"] == "done" and after["parts"] >= GalaxyGates.info(VASHAR)["signal"]["required"] + GalaxyGates.info(VASHAR)["signal"]["parts"], "Completing the operation adds the cache parts")
	check(store.pilots[pilot_id]["credits"] >= credits + GalaxyGates.info(VASHAR)["signal"]["credits"], "The operation pays its credit reward")
	await request(server, pilot, "gate_assemble")
	check(saved(server, pilot)["parts"] == after["parts"] and not gate.active, "Assembly needs a full set of parts")

	# Assembly consumes parts and opens one shared run.
	next = store.pilots.duplicate(true)
	next[pilot_id]["equipment"]["gates"][VASHAR]["parts"] = GalaxyGates.info(VASHAR)["parts_required"] + 2
	check(store.persist(next), "Seed a full set of gate parts")
	await request(server, pilot, "gate_assemble")
	check(gate.active and server.open_rift == VMAP and saved(server, pilot) == {"parts": 2, "signal": "available", "progress": 0}, "Assembly consumes parts, reopens the signal and opens the gate")
	check(gate.builder == "Pilot %d" % id, "Runs are announced by the public pilot label, not the login ID")
	await sync(server)
	check(pilot.session.combat.gate_summary.get("active", false) and partner.session.combat.gate_summary.get("open", false), "Every pilot learns the gate is open")
	check(pilot.hud.navigation.has_contact("gate%d" % VMAP), "The open gate is a navigation contact at Outpost 01")
	await request(server, partner, "gate_assemble")
	check(partner.session.combat.station_message.contains("already open"), "Only one run is open at a time")

	# Entry, lives and the first wave.
	var first: String = await enter(server, pilot)
	var second: String = await enter(server, partner)
	check(first.is_empty() and second.is_empty(), "Pilots fly through the open gate")
	check(server.session.ships[id].map_id == VMAP and gate.lives[pilot_id] == GalaxyGates.info(VASHAR)["lives"], "Entering joins the run with full lives")
	gate.tick(1.0)
	await wait_until(func(): return pilot.hud.gate_countdown() > 0.0 and pilot.hud.gate_status().contains("WAVE 1 IN"))
	var countdown: float = pilot.hud.gate_countdown()
	check(countdown > 0.0 and countdown <= GalaxyGates.FIRST_WAVE_DELAY, "Entering shows the countdown to the first wave")
	check(pilot.hud.gate_status().contains("WAVE 1 IN"), "The status line names the next wave and its countdown")
	gate.tick(GalaxyGates.FIRST_WAVE_DELAY)
	var alive := gate.wave_aliens.filter(func(alien: Alien): return alien.alive).size()
	check(gate.phase == "fighting" and gate.wave == 0 and alive == GalaxyGates.wave_counts(VASHAR, 0, 2)["Shardling"], "The first wave scales to the pilots inside")
	check(gate.wave_aliens.all(func(alien: Alien): return gate.clear_of_rocks(alien.position, 14.9)), "Wave aliens spawn clear of arena asteroids")
	await sync(server)
	check(pilot.map_id == VMAP and pilot.session.combat.gate_summary["wave"] == 1, "The pilot's client shows the arena and wave")
	check(pilot.hud.gate_status().begins_with("VASHAR GATE / WAVE 1 OF") and pilot.hud.gate_countdown() < 0.0, "The HUD reports the active wave once the countdown ends")
	# No safe zone in the rift: aliens pursue a pilot waiting at the exit, which stays sealed.
	var holder := server.session.ships[id]
	holder.position = SectorMaps.gate_position(VMAP, 0)
	server.session.ships[partner_id].position = holder.position + Vector3(8, 0, 0)
	check(not SectorMaps.protected(holder), "The rift exit has no protected zone")
	var hunter: Alien = gate.wave_aliens.filter(func(alien: Alien): return alien.alive)[0]
	check(combat.choose_target(hunter) in [holder, server.session.ships[partner_id]], "Wave aliens pursue pilots waiting at the rift exit")
	server.session.jump_until.erase(id)
	check(server.session.jump(id, combat.records[id]["life"], 0).contains("sealed") and holder.map_id == VMAP, "The rift exit is sealed while a wave is alive")
	holder.position = SectorMaps.origin(VMAP) + Vector3(0, 0, 200)
	var ship := server.session.ships[partner_id]
	ship.take_damage(ship.max_hull + ship.max_shield + 1.0, null)
	check(gate.lives[server.session.pilot_ids[partner_id]] == GalaxyGates.info(VASHAR)["lives"] - 1, "Dying in the arena costs one life")
	gate.retreated(partner_id)
	check(gate.lives[server.session.pilot_ids[partner_id]] == GalaxyGates.info(VASHAR)["lives"] - 1, "Quitting during rescue does not cost a second life")
	combat.tick(3.1)
	check(ship.alive and ship.map_id == 0, "Rescue returns the pilot to Outpost 01")
	var rejoined: String = await enter(server, partner)
	check(rejoined.is_empty(), "A pilot with lives left can rejoin while the gate is open")

	# Clear every wave; the mothership launches escorts.
	var pilot_credits: int = store.pilots[pilot_id]["credits"]
	var partner_pilot: String = server.session.pilot_ids[partner_id]
	var x4 := {pilot_id: int(store.pilots[pilot_id]["ammo"]["x4"]), partner_pilot: int(store.pilots[partner_pilot]["ammo"]["x4"])}
	# Fix the Tern V roll: this seed awards the pilot and not the partner.
	var seed := 0
	while true:
		var probe := RandomNumberGenerator.new()
		probe.seed = seed
		if probe.randf() < GalaxyGates.info(VASHAR)["reward"]["item_chance"] and probe.randf() >= GalaxyGates.info(VASHAR)["reward"]["item_chance"]:
			break
		seed += 1
	var research := int(Research.state(store.pilots[pilot_id]["equipment"])["points"])
	for wave in range(GalaxyGates.info(VASHAR)["waves"].size()):
		if wave > 0:
			gate.tick(GalaxyGates.WAVE_DELAY + 0.1)
		check(gate.phase == "fighting" and gate.wave == wave, "Wave %d starts" % (wave + 1))
		if wave == GalaxyGates.info(VASHAR)["waves"].size() - 1:
			var boss := gate.wave_aliens.filter(func(alien: Alien): return alien.kind == "Mothership")
			check(boss.size() == 1 and boss[0].alive, "The final wave brings the mothership")
			var flagship: Alien = boss[0]
			var previous := holder.position
			holder.position = flagship.position + Vector3.FORWARD * 150
			flagship.fly(1.0 / 60.0, holder, Vector3.ZERO)
			gate.tick(1.0 / 60.0)
			await wait_until(func(): return pilot.toast.contains("Mothership") and pilot.toast.contains("Phase 1"))
			check(pilot.toast.contains("Strafe"), "The server signals the opening dodge to pilots in the arena")
			holder.position = previous
			var before := gate.wave_aliens.filter(func(alien: Alien): return alien.alive).size()
			gate.tick(GalaxyGates.ESCORT_INTERVAL + 0.1)
			gate.rng.seed = seed
			var escorts := gate.wave_aliens.slice(before)
			check(escorts.size() == 2 and escorts.all(func(a: Alien): return a.shot_cooldown >= 1.0 and gate.clear_of_rocks(a.position, 12.0)), "Both reinforcements leave clear hangars with a grace period")
			if escorts.size() == 2:
				check((escorts[0].position - flagship.position).dot(flagship.basis.x) * (escorts[1].position - flagship.position).dot(flagship.basis.x) < 0, "The escorts approach on opposite flanks")
		clear_wave(server, pilot)
		gate.tick(0.1)
	check(gate.phase == "victory" and server.open_rift != VMAP, "Destroying the last wave wins and closes the entrance")
	check(store.pilots[pilot_id]["credits"] >= pilot_credits + GalaxyGates.info(VASHAR)["reward"]["credits"]
		and int(Research.state(store.pilots[pilot_id]["equipment"])["points"]) == research + GalaxyGates.info(VASHAR)["reward"]["research"], "Victory pays participants credits and research")
	for winner: String in x4:
		check(int(store.pilots[winner]["ammo"]["x4"]) == x4[winner] + GalaxyGates.info(VASHAR)["reward"]["x4"], "Victory adds 15,000 x4 shots to each participant")
	check(server.session.ships[id].ammo["x4"] == store.pilots[pilot_id]["ammo"]["x4"], "The live ship can fire the rewarded x4 shots")
	var lasers := func(pilot: String) -> Array: return store.pilots[pilot]["equipment"]["items"].values().filter(func(item: Dictionary): return item["model"] == "lf-4")
	check(lasers.call(pilot_id).size() == 1 and lasers.call(pilot_id)[0]["ship"] == "" and lasers.call(partner_pilot).is_empty(), "A won Tern V roll places one Tern V in storage")
	check(Equipment.fitting_blocker(store.pilots[pilot_id]["equipment"], store.pilots[pilot_id]["equipment"]["items"].find_key(lasers.call(pilot_id)[0]), "starter", "laser2").is_empty(), "The rewarded Tern V can be fitted")
	var awarded_id: String = store.pilots[pilot_id]["equipment"]["items"].find_key(lasers.call(pilot_id)[0])
	var deadline := Time.get_ticks_msec() + 5000
	while not pilot.session.combat.inventory["items"].has(awarded_id) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(pilot.session.combat.inventory["items"].get(awarded_id, {}).get("model") == "lf-4", "The pilot's client receives the Tern V")
	var closed: String = await enter(server, pilot)
	check(not closed.is_empty(), "A won gate cannot be re-entered")
	gate.tick(GalaxyGates.VICTORY_TIME + 0.1)
	await settle(0.1)
	check(not gate.active and server.session.ships[id].map_id == 0 and server.session.ships[partner_id].map_id == 0, "The rift closes and returns remaining pilots home")
	for alien: Alien in server.map_rosters[VMAP].values():
		check(not alien.alive, "Closing the rift leaves arena aliens dormant")

	# Preview gates need an allowlisted pilot; an empty gate collapses.
	await request(server, partner, "gate_preview")
	check(not gate.active and partner.session.combat.station_message.contains("unavailable"), "Preview gates are refused for ordinary pilots")
	server.session.preview_tools_enabled = true
	server.session.preview_pilots = PackedStringArray([pilot_id])
	await sync(server)
	await request(server, pilot, "gate_preview")
	check(gate.active and saved(server, pilot)["parts"] == 2, "A preview pilot opens a gate without parts")
	await process_frame
	pilot.main_menu.select_page("gates")
	await process_frame
	check(pilot.gate_menu.visible and pilot.gate_menu.preview_button.visible and pilot.gate_menu.run_label.text.contains("GATE OPEN"), "The Galaxy Gates page shows the open gate and preview tool")
	# Gate tabs behave as one group: re-clicking the selected tab keeps it pressed.
	var menu := pilot.gate_menu
	check(menu.parts_label.text == "2 / 20" and menu.tabs[VASHAR].text.ends_with("OPEN"), "The ring keeps the stock while the tab shows the open run")
	var pressed_tabs := func() -> Array: return menu.tabs.keys().filter(func(gate: String): return menu.tabs[gate].button_pressed)
	await click_control(pilot, menu.tabs[menu.selected])
	check(pressed_tabs.call() == [menu.selected], "Clicking the selected gate tab keeps it highlighted")
	await click_control(pilot, menu.tabs[KORRATH])
	check(menu.selected == KORRATH and pressed_tabs.call() == [KORRATH] and menu.title.text == GalaxyGates.info(KORRATH)["name"] and menu.hero.picture == UiKit.sector_art(GalaxyGates.info(KORRATH)["map"]), "Clicking another gate tab moves the highlight")
	check(menu.hero.get_global_rect().encloses(menu.ring.get_global_rect()), "Parts ring fits inside the arena plate")
	var korrath_stock := "%d / 24" % saved(server, pilot, KORRATH)["parts"]
	check(menu.parts_label.text == korrath_stock and menu.run_label.text.contains("VASHAR GATE OPEN") and not menu.assemble_button.visible and menu.travel_button.visible,
		"The selected gate shows its own cost while the open run stays visible")
	# Exercise presentation only, without modifying either pilot's inventory.
	menu.update_parts({"gates": {KORRATH: {"parts": 999}}})
	check(menu.tabs[KORRATH].text.ends_with("READY") and menu.parts_label.text == "999 / 24", "Ready gates retain the full stock count")
	var signal_info: Dictionary = GalaxyGates.info(KORRATH)["signal"]
	menu.update_operation({"signal": "active", "progress": 9}, signal_info)
	check(menu.signal_progress.visible and menu.signal_state.text.contains("M3") and menu.signal_state.text.contains("9 / 10"), "Active operation shows the map and progress")
	menu.update_operation({"signal": "done", "progress": 0}, signal_info)
	check(not menu.signal_progress.visible and menu.briefing.text == signal_info["done"] and menu.accept_button.text == "OPERATION COMPLETE",
		"Completed operations replace the briefing and acceptance prompt")
	await click_control(pilot, menu.tabs[VASHAR])
	check(menu.accept_button.text == "ACCEPT OPERATION" and menu.parts_label.text == "2 / 20", "Reselecting Vashar restores its available operation and stock")
	check(not menu.travel_button.disabled and menu.travel_button.text == "SET WAYPOINT" and menu.secondary_operation, "Travel takes priority over accepting another operation")
	await click_control(pilot, menu.travel_button)
	check(not pilot.paused and pilot.hud.navigation.manual_waypoint and pilot.hud.navigation.waypoint_key == "gate%d" % VMAP, "Flight action resumes with the open gate selected")
	# Quitting to the station mid-wave costs a life instead of a free repair.
	var retreating: String = await enter(server, partner)
	gate.tick(GalaxyGates.FIRST_WAVE_DELAY + 0.1)
	var partner_pilot_id: String = server.session.pilot_ids[partner_id]
	check(retreating.is_empty() and gate.phase == "fighting" and gate.lives[partner_pilot_id] == GalaxyGates.info(VASHAR)["lives"], "A pilot joins the preview wave")
	partner.session.quit_to_menu()
	await wait_until(func(): return server.session.ships[partner_id].get_meta("docked", false))
	check(server.session.ships[partner_id].get_meta("docked", false) and gate.lives[partner_pilot_id] == GalaxyGates.info(VASHAR)["lives"] - 1, "Quitting to the station mid-wave costs a life")
	await sync(server)
	await wait_until(func(): return partner.preflight)
	partner.main_menu.select_page("gates")
	await settle(0.4)
	var docked := partner.gate_menu
	check(docked.tabs[VASHAR].text.ends_with("WAVE 1/%d" % GalaxyGates.info(VASHAR)["waves"].size()), "The tab tracks wave progress while docked")
	check(docked.travel_button.visible and not docked.travel_button.disabled and docked.travel_button.text.contains("LAUNCH"), "Docked pilot can launch toward the open gate")
	await click_control(partner, docked.travel_button)
	await wait_until(func(): return not partner.preflight)
	check(not partner.preflight and partner.hud.navigation.waypoint_key == "gate%d" % VMAP and partner.hud.navigation.manual_waypoint, "Server-approved launch retains the selected gate")
	var leftover := place_box(server, VMAP, SectorMaps.origin(VMAP), {VASHAR: 1}, {"prometium": 1})
	gate.tick(GalaxyGates.ABANDON_TIME + 0.1)
	check(not gate.active and server.open_rift != VMAP, "A gate nobody holds collapses")
	check(not server.loot.drops.has(leftover) and server.loot.drops.values().all(func(box: Dictionary): return int(box.get("map", 0)) != VMAP), "A closing run clears the arena's loot")
	await run_gate(server, pilot, KORRATH)
	await run_gate(server, pilot, SYLITH)
	finish()


# Further gates: their own operation map, portal, arena, boss and rewards.
func run_gate(server: Sector, pilot: Sector, gate_id: String) -> void:
	var store := server.session.store
	var combat := server.session.combat
	var gate := combat.gate
	var id := pilot.multiplayer.get_unique_id()
	var pilot_id: String = server.session.pilot_ids[id]
	var definition := GalaxyGates.info(gate_id)
	var arena: int = definition["map"]
	var label: String = definition["name"]
	var operation_map: int = definition["signal"]["map"]
	await request(server, pilot, "gate_signal", gate_id)
	var gate_signal: String = saved(server, pilot, gate_id)["signal"]
	var vashar_signal: String = saved(server, pilot)["signal"]
	check(gate_signal == "active" and vashar_signal == "available",
		"%s operation is tracked separately from the Vashar one (gate=%s, Vashar=%s, reply=%s)" % [
			label, gate_signal, vashar_signal, pilot.session.combat.station_message])
	var drop: int = await kill_on_map(server, operation_map, [pilot])
	check(drop >= 0 and int(server.loot.drops[drop].get("parts", {}).get(gate_id, 0)) >= 1, "%s kills during the %s operation carry its parts" % [SectorMaps.code(operation_map), label])
	await pick_up(server, pilot, drop)
	check(saved(server, pilot, gate_id)["parts"] >= 1 and saved(server, pilot, gate_id)["progress"] >= 1, "%s parts are saved under their own gate" % label)
	await request(server, pilot, "gate_preview", gate_id)
	check(gate.active and gate.gate == gate_id and server.open_rift == arena, "A preview pilot opens the %s" % label)
	var others := GalaxyGates.ORDER.filter(func(other: String): return other != gate_id and SectorMaps.links(0, server.open_rift).has(int(GalaxyGates.info(other)["map"])))
	check(SectorMaps.links(0, server.open_rift).has(arena) and others.is_empty(), "Only the open gate's portal is usable at Outpost 01")
	await sync(server)
	check(pilot.hud.navigation.has_contact("gate%d" % arena) and pilot.session.combat.gate_summary["gate"] == gate_id, "Clients see the open %s" % label)
	var blocked := server.session.jump(id, combat.records[id]["life"], VMAP)
	check(not blocked.is_empty(), "A closed gate cannot be entered while another is open")
	var entered: String = await enter(server, pilot, arena)
	check(entered.is_empty() and server.session.ships[id].map_id == arena, "Pilots fly into the %s" % definition["arena"])
	await wait_until(func(): return pilot.hud.gate_status().begins_with("%s / WAVE 1 IN" % label.to_upper()))
	check(pilot.hud.gate_status().begins_with("%s / WAVE 1 IN" % label.to_upper()), "The HUD names the %s and its countdown" % label)
	var credits: int = store.pilots[pilot_id]["credits"]
	var item: String = definition["reward"]["item"]
	var items := func() -> int: return store.pilots[pilot_id]["equipment"]["items"].values().filter(func(entry: Dictionary): return entry["model"] == item).size()
	var items_before: int = items.call()
	gate.tick(GalaxyGates.FIRST_WAVE_DELAY + 0.1)
	var first_kind: String = definition["waves"][0].keys()[0]
	check(gate.wave_aliens.size() == GalaxyGates.wave_counts(gate_id, 0, 1)[first_kind] and gate.wave_aliens.all(func(alien: Alien): return alien.kind == first_kind and alien.map_id == arena),
		"The first %s wave sends %ss into the arena" % [definition["faction"], first_kind])
	var seed := 0
	while true:
		var probe := RandomNumberGenerator.new()
		probe.seed = seed
		if probe.randf() < definition["reward"]["item_chance"]:
			break
		seed += 1
	for wave in range(definition["waves"].size()):
		if wave > 0:
			gate.tick(GalaxyGates.WAVE_DELAY + 0.1)
		if wave == definition["waves"].size() - 1:
			check(gate.wave_aliens.any(func(alien: Alien): return alien.kind == definition["boss"] and alien.alive), "The final wave brings the %s" % definition["boss"])
			var before := gate.wave_aliens.filter(func(alien: Alien): return alien.alive).size()
			gate.tick(GalaxyGates.ESCORT_INTERVAL + 0.1)
			check(gate.wave_aliens.filter(func(alien: Alien): return alien.alive).size() > before, "The %s launches %s escorts" % [definition["boss"], definition["escort"]])
			gate.rng.seed = seed
		clear_wave(server, pilot)
		gate.tick(0.1)
	check(gate.phase == "victory" and store.pilots[pilot_id]["credits"] >= credits + int(definition["reward"]["credits"]), "Destroying the %s pays the %s reward" % [definition["boss"], label])
	check(items.call() == items_before + 1, "A won roll places an %s in storage" % GalaxyGates.item_name(gate_id))
	gate.tick(GalaxyGates.VICTORY_TIME + 0.1)
	check(not gate.active and server.session.ships[id].map_id == 0, "The %s closes and returns pilots home" % definition["arena"])
