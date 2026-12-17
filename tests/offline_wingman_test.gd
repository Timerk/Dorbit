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


## Emits a drawn frame each process frame until the condition holds.
func draw_until(condition: Callable, frames: int = 600) -> bool:
	for i in frames:
		if condition.call():
			return true
		RenderingServer.frame_post_draw.emit()
		await process_frame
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
	check(OfflineAuthority.discard_save().is_empty(), "Start from a new offline pilot")
	OfflineOwnership.remove_lock()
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
	check(client.main_menu.wingman_toggle.visible and client.main_menu.wingman_toggle.button_pressed and client.main_menu.wingman_caption.text == "AI ESCORT FLIES AT YOUR SIDE" and client.main_menu.wingman_toggle.tooltip_text.contains("fly with other pilots"),
		"Overview shows the AI WINGMAN switch, with the online game named in its tooltip")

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
	check(view.notice_delay > 0.0 and view.notice_time == OfflineWingman.NOTICE_SECONDS, "The escort notice waits without consuming its reading time")
	check(view.ship.model.get_node_or_null("HullFill") == null, "The escort does not duplicate the local fill light")
	client.set_paused(true)
	var delay := view.notice_delay
	view._process(0.5)
	check(view.notice_delay == delay, "The pause menu holds the escort notice")
	client.set_paused(false)
	view._process(delay)
	check(view.notice_delay == 0.0 and view.notice_time == OfflineWingman.NOTICE_SECONDS, "The escort notice gets its full duration after the delay")
	var remaining := client.story_sites.comm_time
	client.story_sites.comm_time = 2.0
	view._process(0.5)
	check(not view.notice_visible() and view.notice_time == OfflineWingman.NOTICE_SECONDS, "Radio traffic holds the wingman line and its reading time")
	client.story_sites.comm_time = 0.0
	check(view.notice_visible(), "The escort checks in after the channel clears")
	view._process(1.0)
	client.hud.combat_remaining = 3.0
	view._process(2.0)
	check(not view.notice_visible() and view.notice_time == OfflineWingman.NOTICE_SECONDS - 1.0,
		"Combat interrupts the wingman notice without consuming its remaining time")
	client.hud.combat_remaining = 0.0
	view._process(0.5)
	check(view.notice_visible() and view.notice_time == OfflineWingman.NOTICE_SECONDS - 1.5,
		"The same notice resumes after combat without restarting")
	client.story_sites.comm_time = remaining
	var contacts := client.hud.navigation.build_contacts()
	var radar := contacts.filter(func(contact: Dictionary): return contact.get("bot", false))
	check(radar.size() == 1 and radar[0]["name"] == OfflineWingman.RADAR_NAME, "The radar lists it as the AI wingman")

	# The pursuit crosses the amber opening, clear of the east tower.
	var beyond_docks := Vector3(-43, 6, -450)
	leader.position = beyond_docks
	leader.rotation = Vector3.ZERO
	wingman.ship.position = leader.position + Vector3(0, 0, 200)
	isolate(server, 0, Vector3(0, 0, -4000))
	var in_formation := func(): return wingman.ship.position.distance_to(WingmanBrain.wing_position(leader.position, leader.rotation.y, OfflineWingman.FORMATION)) < 60.0
	check(await wait_until(in_formation, 8.0), "It flies into formation at the pilot's wing")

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
	await wait_until(func(): return client.toast.contains("alone"))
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
	await wait_until(func(): return not view.ship.visible and client.toast.contains("relaunches"))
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
	var berth: Vector3 = server.session.combat.records[id]["spawn"]
	wingman.ship.position = berth
	check(server.session.clear_berth(id, berth).distance_to(berth) >= 6.0,
		"A surviving wingman occupying the pilot's berth also reserves that space during rescue")
	leader.take_damage(1.0e9, null)
	check(await wait_until(func(): return leader.alive, 5.0), "The pilot is rescued again")
	check(wingman.ship.alive and wingman.ship.hull <= damaged + 1.0 and wingman.ship.hull < wingman.ship.max_hull, "A rescue does not repair a surviving wingman")

	# Regroup into a blocked slot beside the outpost: it takes the next clear one.
	leader.position = Sector.STATION_POSITION + Vector3(-35, -24, 67)
	leader.rotation = Vector3.ZERO
	await settle(0.1)
	var blocked := WingmanBrain.wing_position(leader.position, 0.0, OfflineWingman.FORMATION)
	check(not wingman.slot_clear(blocked), "The formation slot beside this outpost position is blocked")
	check(wingman.join(leader) and not wingman.ship.position.is_equal_approx(blocked) and wingman.slot_clear(wingman.ship.position)
		and wingman.ship.position.distance_to(leader.position) < 100.0, "A blocked regroup lands at a clear slot instead of inside the outpost")

	# Regroup teleports start a new visit, so the client snaps instead of blending.
	leader.position = Vector3(0, 0, -450)
	leader.rotation = Vector3.ZERO
	wingman.ship.position = leader.position + Vector3(0, 0, 650)
	await wait_until(func(): return view.ship.position.distance_to(wingman.ship.position) < 30.0)
	var visit := wingman.ship.map_visit
	check(wingman.join(leader) and wingman.ship.map_visit == visit + 1, "A same-map regroup starts a new replicated visit")
	var slot := wingman.ship.position
	check(await wait_until(func(): return view.remote.get("position", Vector3.INF).distance_to(slot) < 5.0), "The client receives the regrouped position")
	check(int(view.remote["visit"]) == visit + 1, "It arrives as a new visit")
	await physics_frame
	check(view.ship.position.distance_to(wingman.ship.position) < 30.0, "The client draws the regrouped wingman at its new slot, not blended along the way: %d m" % view.ship.position.distance_to(wingman.ship.position))

	# Gate with every arrival slot blocked: it waits in transit, out of the fight.
	var left_behind := wingman.ship.position
	wingman.ship.take_damage(20000.0, null)
	var stray := isolate(server, 0, left_behind + Vector3(0, 0, -100))
	stray.last_attacker = wingman.ship
	# A rock filling the gate arrival blocks every slot around the pilot.
	var blocker := StaticBody3D.new()
	var rock := CollisionShape3D.new()
	rock.shape = SphereShape3D.new()
	(rock.shape as SphereShape3D).radius = 150.0
	blocker.add_child(rock)
	blocker.position = SectorMaps.arrival(1, 0, int(leader.get_meta("spawn_slot", 0)))
	server.add_child(blocker)
	# Keep the pilot inside the rock rather than pushed out of it.
	var pilot_mask := leader.collision_mask
	leader.collision_mask = 0
	await physics_frame
	await physics_frame
	server.session.transfer(id, 1)
	await wait_until(func(): return wingman.ship.get_meta("docked", false) and not wingman.targetable())
	check(wingman.ship.map_id == 0 and not wingman.targetable() and wingman.ship.get_meta("docked", false) and wingman.ship.collision_layer == 0,
		"With every arrival slot blocked, the wingman waits in transit, not targetable")
	check(server.session.combat.choose_target(stray) != wingman.ship and stray.last_attacker == null, "Aliens on the map it left ignore it")
	var hull_before := wingman.ship.hull
	var ammo_before: Dictionary = wingman.ship.ammo.duplicate()
	await settle(0.5) # Nothing should change: watch the waiting wingman over a fixed window.
	check(wingman.ship.alive and wingman.ship.hull == hull_before and hull_before < wingman.ship.max_hull and wingman.ship.ammo == ammo_before,
		"Transit keeps its health and ammunition, without a refit")
	check(await wait_until(func(): return not view.ship.visible), "The client hides it while in transit")
	blocker.queue_free()
	leader.collision_mask = pilot_mask

	# Gate: it follows the pilot to another map once a slot is clear.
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
	await settle(0.5) # Nothing should launch: watch over a fixed window.
	check(not wingman.flying and not view.ship.visible, "With the switch off, no wingman launches")
	session.quit_to_menu()
	await wait_until(func(): return client.preflight and docked(client))
	client.main_menu.set_wingman(true)
	check(await wait_until(func(): return wingman.leader_id != 0), "Switching it on again asks for the wingman")

	# Leaving the offline pilot stands it down.
	session.disconnect_session("Test leaves the offline pilot.", false)
	check(await wait_until(func(): return wingman.leader_id == 0 and not wingman.flying), "When the pilot leaves, the wingman stands down")
	check(not view.available() and not view.ship.visible, "The client stops drawing it")
	check(wingman.brain.leader == null and wingman.brain.leader_speed == 0.0, "Standing down forgets the old pilot")

	# Reconnecting to the same server: the wingman flies with the new pilot ship.
	check(session.start_local() == OK and await wait_until(docked.bind(client)), "The offline pilot reconnects to the same server")
	check(session.local_authority.server == server and server.wingman == wingman, "The same offline server and wingman remain")
	check(await wait_until(func(): return wingman.leader_id != 0), "The reconnected pilot asks for the wingman again")
	session.launch()
	check(await wait_until(func(): return not client.preflight and wingman.flying), "The wingman launches with the reconnected pilot")
	var rejoined: Pilot = server.session.ships[wingman.leader_id]
	rejoined.position = beyond_docks
	wingman.ship.position = rejoined.position + Vector3(0, 0, 200)
	isolate(server, 0, Vector3(0, 0, -4000))
	var start := wingman.ship.position
	check(await wait_until(func(): return wingman.brain.leader == rejoined and wingman.ship.position.distance_to(start) > 20.0, 4.0),
		"It acquires the new pilot ship and resumes steering")
	session.disconnect_session("Test leaves the offline pilot again.", false)
	await wait_until(func(): return wingman.leader_id == 0)
	await close_offline(client)

	# A second copy that does not save: the wingman plays there in memory too.
	var save_path := OfflineAuthority.directory().path_join("pilots.json")
	var saved := FileAccess.get_file_as_string(save_path)
	check(not saved.is_empty() and not saved.to_lower().contains("wingman"), "The saved pilot holds nothing about the wingman")
	DirAccess.make_dir_recursive_absolute(OfflineOwnership.lock_path())
	var record := FileAccess.open(OfflineOwnership.lock_path().path_join(OfflineOwnership.RECORD), FileAccess.WRITE)
	record.store_string(JSON.stringify({"token": "another-copy", "pid": OS.get_process_id(), "exe": OS.get_executable_path().get_file()}))
	record.close()
	var unsaved := make_offline("WingmanUnsaved")
	check(await wait_until(docked.bind(unsaved)) and not unsaved.session.local_authority.saving(), "A second copy plays without saving")
	var memory := unsaved.session.local_authority.server
	check(memory.wingman != null and await wait_until(func(): return memory.wingman.leader_id != 0), "Its offline server runs the wingman too")
	unsaved.session.launch()
	check(await wait_until(func(): return memory.wingman.flying and unsaved.wingman.ship.visible), "The wingman launches and is drawn in the unsaved copy")
	var unsaved_leader: Pilot = memory.session.ships[memory.wingman.leader_id]
	var prey := isolate(memory, 0, memory.wingman.ship.position + Vector3(0, 0, -150))
	unsaved_leader.position = memory.wingman.ship.position + Vector3(-45, 0, 30)
	var prey_shield := prey.shield
	check(await wait_until(func(): return prey.shield < prey_shield, 4.0), "It fights in the unsaved copy")
	prey.take_damage(1.0e9, memory.wingman.ship)
	await settle(1.5) # Past the once-a-second combat write.
	check(FileAccess.get_file_as_string(save_path) == saved, "Nothing the wingman does in an unsaved copy reaches the save file")
	check(memory.session.store.pilots.size() == 1, "The unsaved copy's ledger holds only the guest pilot")
	await close_offline(unsaved)
	OfflineOwnership.remove_lock()

	# Browser warm-up draws the client's ship inside a narrow view. Headless runs
	# never draw, so the test emits the draw signal the warm-up advances on.
	var incoming := Sector.browser
	Sector.browser = true
	var narrow := make_offline("WingmanWarmUp")
	(narrow.get_viewport() as SubViewport).size = Vector2i(600, 900)
	await process_frame
	RenderingServer.frame_post_draw.emit() # The opening menu's own first draw.
	await process_frame
	await process_frame
	check(narrow.warming_flight_view and narrow.wingman.ship.visible and narrow.player.camera.is_position_in_frustum(narrow.wingman.ship.global_position),
		"During the browser warm-up the wingman is drawn inside a 600x900 view")
	var first_pass := narrow.browser_warmup.passes
	check(await draw_until(func(): return narrow.browser_warmup.passes > first_pass or not narrow.browser_warmup.busy()),
		"The first warm-up pass finishes")
	# The first offline snapshot draws the flight view again; the wingman is in it.
	check(await wait_until(func(): return narrow.session.received_snapshot), "The offline session delivers its first snapshot")
	check(await draw_until(func(): return narrow.browser_warmup.passes >= 2 and narrow.warming_flight_view), "The first offline snapshot warms the flight view again")
	await settle(0.1) # The wingman updates its visibility in _process().
	check(narrow.wingman.ship.visible and narrow.player.camera.is_position_in_frustum(narrow.wingman.ship.global_position),
		"The second warm-up also draws the wingman in view")
	check(await draw_until(func(): return not narrow.browser_warmup.busy()), "The second warm-up pass finishes")
	await settle(0.1)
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
	OfflineAuthority.discard_save()
	finish()
