extends "res://tests/story_test.gd"
## Real authenticated peers with deterministic poses. No client can submit a
## survey, a reward, a construction level or a relay destination position.

const Sites = preload("res://scripts/expedition_sites.gd")


func check_supplies() -> void:
	var pilot := {"equipment": Equipment.starter(), "skylab": Skylab.bootstrap(Skylab.now()), "credits": 0}
	for map: int in Sites.HUBS:
		var stock: Dictionary = pilot["skylab"]["inventory"].duplicate()
		for slot in Sites.SLOTS:
			Expedition.complete(pilot, map, slot, 2)
		for leg in Expedition.LEG_COUNT:
			var slot := Expedition.route_target(Expedition.state(pilot["equipment"]), map, 2)
			check(not Expedition.complete(pilot, map, slot, 2).is_empty(), "Field route advances in M%d" % (map + 1))
		for mineral: String in Expedition.SUPPLIES[map]:
			check(pilot["skylab"]["inventory"][mineral] == stock[mineral] + Expedition.SUPPLIES[map][mineral], "Route delivers " + mineral)
		check(Skylab.valid(pilot["skylab"], pilot["equipment"]) and Equipment.valid(pilot["equipment"]), "Route rewards preserve valid saves")


func run() -> void:
	check_supplies()
	var server := make_sector("FieldServer", true, CONTRACT_PORT)
	var first := make_sector("Surveyor")
	await connect_pilot(first, 0)
	if not first.session.active:
		finish()
		return
	var session := server.session
	var id := first.multiplayer.get_unique_id()
	var ship := session.ships[id]
	var store := session.store
	var combat := session.combat
	var sector_map := first.hud.navigation
	var owner := "pilot0"
	var location := Sites.point(0, 0)
	var other := Sites.point(0, 2)
	check(sector_map.has_contact("field0") and not sector_map.has_contact("field2"), "The first signal is plotted and later ones are unknown")
	ship.position = Sites.relay(0)
	check(not session.jump(id, 0, 0).is_empty(), "An unrestored relay cannot move a pilot")
	ship.position = other + Vector3.UP * 400
	check(Expedition.tick(session, id, 0.1), "Close approach logs an off-route signal")
	await wait_until(func(): return sector_map.has_contact("field2"), 8, "signal triangulation")
	check(Expedition.state(first.session.combat.inventory)["intel"] == 0, "A distant fix alone grants no intelligence")
	ship.position = location
	ship.velocity = Vector3.RIGHT * 20
	Expedition.tick(session, id, 4)
	ship.velocity = Vector3.ZERO
	Expedition.tick(session, id, 2)
	ship.position += Vector3.UP * 55
	Expedition.tick(session, id, 1)
	ship.position = location
	Expedition.tick(session, id, 2)
	check(combat.records[id]["credits"] == 0, "Passing at speed or breaking lock does not earn credit")
	Expedition.tick(session, id, 1.1)
	Expedition.tick(session, id, 10)
	await wait_until(func(): return sector_map.has_contact("field1"), 8, "next lead")
	check(combat.records[id]["credits"] == 1000 and first.credits == 1000, "First survey pays once and reveals a lead")
	check(Expedition.state(first.session.combat.inventory)["intel"] == 1, "The owner receives their log")
	ship.position = Sites.point(0, 1)
	ship.rotation.y = PI
	Expedition.tick(session, id, 4)
	ship.rotation = Vector3.ZERO
	ship.position = Sites.point(0, 2)
	ship.velocity = Vector3.RIGHT * 5
	Expedition.tick(session, id, 4)
	ship.velocity = Vector3.ZERO
	check(Expedition.state(store.pilots[owner]["equipment"])["intel"] == 1, "Misaligned or noisy scans grant no intel")
	for slot in range(1, 4):
		ship.position = Sites.point(0, slot)
		check(Expedition.tick(session, id, 3.1), "Site %d is reachable" % slot)
	await wait_until(func(): return Expedition.state(first.session.combat.inventory)["intel"] == 4, 8, "completed chart")
	var data := Expedition.state(first.session.combat.inventory)
	check(Expedition.valid(data) and Expedition.valid(JSON.parse_string(JSON.stringify(data))), "All logs survive JSON")
	for bad in [{"memories": 32}, {"memories": -1}, {"intel": 3}, {"archive": 65536}, {"signals": 0}, {"routes": [0]}, {"repairs": [0, -1, 0, 0]}]:
		var broken := data.duplicate(true)
		broken.merge(bad, true)
		check(not Expedition.valid(broken), "Reject inconsistent ledger field %s" % bad.keys()[0])
	check(store.commit({}, {}, {}, {}, {}, {}, {owner: {"step": Story.chapter_start(3), "progress": 0}}), "Finish the Aegis chapter")
	session.refresh_construction()
	await wait_until(func(): return first.construction[0] == 2, 8, "commissioned hub")
	var late := make_sector("SecondPilot")
	await connect_pilot(late, 1)
	var partner := late.multiplayer.get_unique_id()
	check(late.construction[0] == 2 and late.story_state()["step"] == 0, "A new pilot sees the restored hub without skipping lessons")
	check(Expedition.state(late.session.combat.inventory)["intel"] == 0 and not late.hud.navigation.has_contact("field2"), "The partner still has a personal chart")
	var life: int = combat.records[id]["life"]
	check(not session.jump(id, life, 0).is_empty(), "No relay jump from a remote site")
	ship.position = Sites.relay(0)
	ship.time_since_hit = 0.0
	check(not session.jump(id, life, 0).is_empty(), "Relay is locked after damage")
	ship.time_since_hit = 100.0
	first.session.request_relay()
	await wait_until(func(): return not first.session.jump_pending, 8, "relay transit")
	check(ship.map_visit == 1 and ship.position.distance_to(Sites.hub(0)) < 30 and first.player.position.distance_to(ship.position) < 1, "Local jump crosses the sector and converges on both peers")
	check(not session.jump(id, life, 0).is_empty(), "Stale jump request fails")
	ship.rotation = Vector3.ZERO
	for route in 2:
		for leg in 3:
			var journal := Expedition.state(store.pilots[owner]["equipment"])
			var slot := Expedition.route_target(journal, 0, server.construction[0])
			check(slot >= 0 and (slot == Expedition.HUB) == (leg == 2), "Two samples precede return to base")
			ship.position = Expedition.location(0, slot)
			check(Expedition.tick(session, id, 3.1), "Save field work")
	await wait_until(func(): return late.construction[0] == 3 and first.construction[0] == 3, 8, "shared disruption")
	check(combat.records[id]["credits"] == 28000, "Two repeat trips pay their completion rewards")
	session.ships[partner].position = Sites.relay(0)
	check(not session.jump(partner, 0, 0).is_empty(), "Jamming affects a late joiner")
	check(Expedition.tick(session, partner, 3.1), "New pilot can restore service")
	await wait_until(func(): return first.construction[0] == 2, 8, "shared repair")
	check(combat.records[partner]["credits"] == 5000 and combat.records[id]["credits"] == 28000, "A repair credits the participant only")
	Expedition.tick(session, partner, 5)
	check(combat.records[partner]["credits"] == 5000, "Staying at the beacon cannot repeat a repair")
	check(sector_map.has_contact("field6") and not late.hud.navigation.has_contact("field6"), "Personal chart exposes a rough search area")
	ship.position = Expedition.location(0, Expedition.SEARCH)
	Expedition.tick(session, id, 0.1)
	check(not Sites.recovered(Expedition.state(store.pilots[owner]["equipment"]), 0), "Reaching the rough fix is not enough")
	ship.position = Sites.memory(0)
	Expedition.tick(session, id, 0.1)
	Expedition.tick(session, id, 0.1)
	await wait_until(func(): return not sector_map.has_contact("field6"), 8, "remove the resolved memory")
	check(combat.records[id]["credits"] == 30000 and Sites.discount(Expedition.state(first.session.combat.inventory)) == 5, "Flying through the memory grants a one-time permanent discount")
	check(Sites.discount(Expedition.state(late.session.combat.inventory)) == 0, "Pattern does not transfer to the second pilot")
	var loaded: Variant = PilotStore.new().load_ledger(FileAccess.get_file_as_string(store.path))
	check(Sites.recovered(Expedition.state(loaded["pilots"][owner]["equipment"]), 0), "Memory survives restart")
	check(loaded is Dictionary and Expedition.stages(loaded["pilots"]) == server.construction and Expedition.state(loaded["pilots"][owner]["equipment"])["intel"] == 4, "A fresh load reconstructs public and personal state")
	finish()
