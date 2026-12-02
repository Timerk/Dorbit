extends "res://tests/network_test.gd"
## The offline AI wingman: an NPC Pilot on the offline mode's in-process server,
## flown by WingmanBrain and drawn on the offline client from its own state
## stream. It docks, launches, fights, relaunches and follows the player, pays
## nothing by itself, and never exists on a real dedicated server.


func make_offline(label: String) -> Sector:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	root.add_child(viewport)
	worlds.append(viewport)
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	var sector := instantiate_sector()
	sector.offline = true
	viewport.add_child(sector)
	return sector


func close_offline(sector: Sector) -> void:
	var viewport := sector.get_parent()
	worlds.erase(viewport)
	viewport.queue_free()
	await settle(0.1)


func wait_until(condition: Callable, seconds: float = 6.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await physics_frame
	return condition.call()


func docked(sector: Sector) -> bool:
	var session := sector.session
	return session.active and session.local and session.received_snapshot and not session.combat.inventory.is_empty() and not session.combat.station_pending


## Puts one alien beside `near` on its map and keeps the rest of that map's
## roster far away, so only the chosen alien takes part.
func isolate(server: Sector, map: int, near: Vector3) -> Alien:
	var chosen: Alien = null
	for alien: Alien in server.map_rosters[map].values():
		if not alien.alive:
			alien.reset_encounter()
		if chosen == null and alien.kind != "Overlord":
			chosen = alien
		else:
			alien.home_position = SectorMaps.origin(map) + Vector3(2500, 2500, 2500)
			alien.position = alien.home_position
			alien.last_attacker = null
	chosen.reset_encounter()
	chosen.returning = false
	chosen.home_position = near
	chosen.position = near
	return chosen


func run() -> void:
	OfflineAuthority.erase_save()
	var client := make_offline("WingmanPilot")
	check(await wait_until(docked.bind(client)), "Offline mode docks the guest pilot on its own server")
	if failures:
		finish()
		return
	var session := client.session
	var server := session.local_authority.server
	var wingman := server.wingman
	var view := client.wingman
	check(wingman != null and wingman.server() and OfflineWingman.allowed(server), "The offline server runs the wingman")
	check(view != null and not view.server() and view.available(), "The offline client draws it")
	check(not server.session.ships.values().has(wingman.ship) and not server.session.pilot_ids.values().has(OfflineWingman.CALLSIGN), "The wingman is not a session pilot and has no credential")
	check(server.session.store.pilots.size() == 1, "The offline ledger holds only the guest pilot")
	check(await wait_until(func(): return wingman.leader_id != 0), "The switch, on by default, asks the server for the wingman")
	check(not wingman.flying and wingman.ship.get_meta("docked", false) and wingman.ship.collision_layer == 0, "While the pilot is docked, the wingman is docked too")
	check(client.main_menu.wingman_toggle.visible and client.main_menu.wingman_toggle.button_pressed and client.main_menu.wingman_caption.text.contains("MULTIPLAYER"),
		"Overview shows the AI WINGMAN switch, saying the full game is multiplayer")

	# Launch: the wingman launches at a clear slot beside the pilot.
	session.launch()
	check(await wait_until(func(): return not client.preflight), "START launches the pilot")
	var id: int = server.session.ships.keys()[0]
	var leader: Pilot = server.session.ships[id]
	check(await wait_until(func(): return wingman.flying), "The wingman launches with the pilot")
	check(wingman.ship.position.distance_to(leader.position) < 100.0 and wingman.slot_clear(wingman.ship.position), "It launches at a clear slot near the pilot")
	check(await wait_until(func(): return view.ship.visible), "The client draws the launched wingman")
	check(view.ship.position.distance_to(wingman.ship.position) < 30.0, "The drawn wingman follows the server ship")
	check(view.notice_time > 0.0 and OfflineWingman.NOTICE.contains("bot") and OfflineWingman.NOTICE.contains("multiplayer"), "Its first launch shows the bot notice")
	var contacts := client.hud.navigation.build_contacts()
	var radar := contacts.filter(func(contact: Dictionary): return contact.get("bot", false))
	check(radar.size() == 1 and radar[0]["name"] == OfflineWingman.RADAR_NAME, "The radar lists it as the AI wingman")

	# Formation behind a moving leader.
	leader.position = Vector3(0, 0, -450)
	leader.rotation = Vector3.ZERO
	wingman.ship.position = leader.position + Vector3(0, 0, 200)
	isolate(server, 0, Vector3(0, 0, -4000))
	await settle(5.0)
	check(wingman.ship.position.distance_to(WingmanBrain.wing_position(leader.position, leader.rotation.y, OfflineWingman.FORMATION)) < 60.0, "It flies into formation at the pilot's wing")

	# Aliens target it like a pilot.
	var enemy := isolate(server, 0, wingman.ship.position + Vector3(0, 0, -150))
	leader.position = wingman.ship.position + Vector3(0, 0, 400)
	check(server.session.combat.choose_target(enemy) == wingman.ship, "An alien targets the nearer wingman")
	leader.position = wingman.ship.position + Vector3(-45, 0, 30)
	var shield := enemy.shield
	check(await wait_until(func(): return enemy.shield < shield, 4.0), "The wingman damages an alien near the pilot")
	check(enemy.contributors.is_empty(), "Its damage never makes it a reward contributor")

	# Rewards: a bot-only kill pays and drops nothing.
	var credits := client.credits
	var drops := server.loot.next_id
	enemy.take_damage(1.0e9, wingman.ship)
	check(not enemy.alive and server.loot.next_id == drops, "A kill by the wingman alone drops no loot")
	await settle(0.3)
	check(client.credits == credits and client.toast.contains("alone"), "A kill by the wingman alone pays nothing, and the pilot is told why")
	# With the pilot's damage it pays the pilot the full reward and drops loot.
	var second := isolate(server, 0, wingman.ship.position + Vector3(0, 0, -150))
	second.take_damage(1.0, leader)
	second.take_damage(1.0e9, wingman.ship)
	var reward: int = second.tuning()["reward"]
	check(server.loot.next_id == drops + 1, "A wingman kill of an alien the pilot damaged drops loot")
	check(await wait_until(func(): return client.credits >= credits + reward), "It pays the pilot the full reward")
	check(client.credits == credits + reward and client.toast.contains("AI wingman"), "The full reward and nothing more: +%d CR" % (client.credits - credits))
	# The pilot's damage from an earlier life of that alien does not carry over.
	second.reset_encounter()
	check(second.contributors.is_empty(), "A new alien life starts without assists")

	# Destroyed: it relaunches after the delay; the pilot's rescue leaves it alone.
	var third := isolate(server, 0, wingman.ship.position + Vector3(0, 0, -150))
	wingman.ship.take_damage(1.0e9, third)
	check(not wingman.ship.alive and wingman.relaunch == OfflineWingman.RELAUNCH_DELAY and third.last_attacker != wingman.ship, "Destroyed, it waits to relaunch, and aliens forget it")
	check(server.session.active and server.session.combat.records.has(id), "Its destruction is handled without touching session pilots")
	await settle(0.3)
	check(not view.ship.visible and client.toast.contains("relaunches"), "The client hides it and says it relaunches")
	var countdown := wingman.relaunch
	leader.take_damage(1.0e9, third)
	check(await wait_until(func(): return leader.alive, 5.0), "The pilot is rescued")
	check(not wingman.ship.alive and wingman.relaunch < countdown and wingman.relaunch > 0.0, "The pilot's rescue does not cut the wingman's countdown short")
	check(await wait_until(func(): return wingman.flying and wingman.ship.alive, OfflineWingman.RELAUNCH_DELAY), "It relaunches on its own timer")
	check(wingman.ship.hull == wingman.ship.max_hull, "It relaunches repaired")
	# A surviving, damaged wingman keeps its damage through the pilot's rescue.
	isolate(server, 0, Vector3(0, 0, -4000))
	wingman.ship.take_damage(20000.0, null)
	var damaged := wingman.ship.hull
	leader.take_damage(1.0e9, null)
	check(await wait_until(func(): return leader.alive, 5.0), "The pilot is rescued again")
	check(wingman.ship.alive and wingman.ship.hull <= damaged + 1.0 and wingman.ship.hull < wingman.ship.max_hull, "A rescue does not repair a surviving wingman")

	# Regroup into a blocked slot beside the outpost: it takes the next clear one.
	leader.position = Vector3(-50, -20, 25)
	leader.rotation = Vector3.ZERO
	await settle(0.1)
	var blocked := WingmanBrain.wing_position(leader.position, 0.0, OfflineWingman.FORMATION)
	check(not wingman.slot_clear(blocked), "The formation slot beside this outpost position is blocked")
	check(wingman.join(leader) and not wingman.ship.position.is_equal_approx(blocked) and wingman.slot_clear(wingman.ship.position)
		and wingman.ship.position.distance_to(leader.position) < 100.0, "A blocked regroup lands at a clear slot instead of inside the outpost")

	# Gate: it follows the pilot to another map.
	server.session.transfer(id, 1)
	check(await wait_until(func(): return wingman.ship.map_id == 1), "It follows the pilot through a gate")
	check(wingman.ship.position.distance_to(leader.position) < 100.0 and wingman.slot_clear(wingman.ship.position), "It arrives at a clear slot beside the pilot")
	check(await wait_until(func(): return view.ship.visible and view.ship.map_id == client.map_id), "The client draws it on the new map")

	# Docking: back to the station, aliens forget it.
	var hunter := isolate(server, 1, wingman.ship.position + Vector3(0, 0, -150))
	hunter.last_attacker = wingman.ship
	session.quit_to_menu()
	check(await wait_until(func(): return client.preflight and docked(client)), "Quit to main menu docks the pilot")
	check(await wait_until(func(): return not wingman.flying) and wingman.ship.map_id == 0 and wingman.ship.collision_layer == 0 and hunter.last_attacker == null,
		"The wingman docks with the pilot, and aliens forget it")
	check(await wait_until(func(): return not view.ship.visible), "The client hides the docked wingman")

	# Switching it off stands it down; switching on brings it back.
	client.main_menu.set_wingman(false)
	check(await wait_until(func(): return wingman.leader_id == 0), "Switching the wingman off tells the server")
	check(not client.settings.offline_wingman and ConfigFile.new().load(GameSettings.PATH) == OK, "The switch is saved")
	session.launch()
	check(await wait_until(func(): return not client.preflight), "The pilot launches alone")
	await settle(0.5)
	check(not wingman.flying and not view.ship.visible, "With the switch off, no wingman launches")
	session.quit_to_menu()
	await wait_until(func(): return client.preflight and docked(client))
	client.main_menu.set_wingman(true)
	check(await wait_until(func(): return wingman.leader_id != 0), "Switching it on again asks for the wingman")

	# Leaving the offline pilot stands it down.
	session.disconnect_session("Test leaves the offline pilot.", false)
	check(await wait_until(func(): return wingman.leader_id == 0 and not wingman.flying), "When the pilot leaves, the wingman stands down")
	check(not view.available() and not view.ship.visible, "The client stops drawing it")
	await close_offline(client)

	# Browser warm-up draws the client's ship inside a narrow view.
	var incoming := Sector.browser
	Sector.browser = true
	var narrow := make_offline("WingmanWarmUp")
	(narrow.get_viewport() as SubViewport).size = Vector2i(600, 900)
	await process_frame
	await process_frame
	check(narrow.warming_flight_view and narrow.wingman.ship.visible and narrow.player.camera.is_position_in_frustum(narrow.wingman.ship.global_position),
		"During the browser warm-up the wingman is drawn inside a 600x900 view")
	RenderingServer.frame_post_draw.emit()
	await process_frame
	check(not narrow.warming_flight_view and not narrow.wingman.ship.visible, "After the warm-up it is hidden until it launches")
	Sector.browser = incoming
	await close_offline(narrow)

	# Never on a real dedicated server.
	var online := make_sector("WingmanDedicated", true, 24795)
	check(online.session.active and online.wingman == null and not OfflineWingman.allowed(online), "A dedicated server has no wingman")
	var forced := OfflineWingman.new()
	forced.sector = online
	online.add_child(forced)
	check(forced.is_queued_for_deletion() and forced.ship == null, "A wingman added to a dedicated server removes itself")
	await settle()
	var player := make_sector("WingmanOnlineClient", false, 24795)
	check(player.wingman == null, "An online client has no wingman")
	online.session.disconnect_session("Test finished")
	OfflineAuthority.erase_save()
	finish()
