extends "res://tests/story_test.gd"
## Fly the expansion on an authenticated pilot. The fixture controls poses and
## time, while normal server events own progress, payouts and replication.


func check_lifeboat(pilot: Sector) -> void:
	# Replay one second at 60 physics ticks with a world snapshot every third tick.
	var clock := pilot.session.clock
	var latest := pilot.session.net_stats.server_tick
	pilot.session.clock = ServerClock.new()
	var previous := Vector3.ZERO
	var holds := 0
	var largest := 0.0
	for frame in 61:
		var now := frame / ServerClock.TICK_RATE
		if frame % 3 == 0 and frame != 30: # Drop one packet mid-orbit.
			pilot.session.net_stats.server_tick = latest + frame
			pilot.session.clock.observe(latest + frame, now)
		if frame > 0:
			pilot.session.clock.advance(1.0 / ServerClock.TICK_RATE, now)
		pilot.story_sites._process(1.0 / ServerClock.TICK_RATE)
		var point := pilot.story_sites.capsule.global_position
		if frame == 31:
			var contacts := pilot.hud.navigation.contacts()
			check(contacts.any(func(c: Dictionary): return c["key"] == "story_last_passenger" and c["position"] == point), "Navigation tracks the rendered lifeboat during packet loss")
			var expected := Story.site_position(Story.site(pilot.story_state(), pilot.map_id, latest + frame))
			check(point.distance_to(expected) < 0.36, "The smoothed site stays within one tick of the server orbit")
		if frame > 0:
			var distance := point.distance_to(previous)
			if distance < 0.01:
				holds += 1
			largest = maxf(largest, distance)
		previous = point
	pilot.session.clock = clock
	pilot.session.net_stats.server_tick = latest
	check(holds == 0 and largest < 0.36, "Lifeboat motion over 60 ticks: %d holds, largest step %.3f m" % [holds, largest])


func responders(server: Sector, map: int) -> Array:
	return server.map_rosters[map].values().filter(func(a: Alien): return a.interceptor and a.alive)


func check_intercept(server: Sector, pilot: Sector, site: Dictionary) -> void:
	var id := pilot.multiplayer.get_unique_id()
	var ship := server.session.ships[id]
	var combat := server.session.combat
	var point := Story.site_position(site)
	var title: String = site["title"]
	ship.position = point + Vector3.BACK * 260
	combat.tick_story(id, 0.0)
	check(responders(server, ship.map_id).is_empty(), title + " waits for the pilot's approach")
	if not site.has("intercept"):
		return
	ship.position = point + Vector3.BACK * 55
	combat.tick_story(id, 0.0)
	var group := responders(server, ship.map_id)
	check(group.size() == site["intercept"], title + " dispatches its interceptors")
	for enemy: Alien in group:
		check(combat.choose_target(enemy) == ship and enemy.shot_cooldown >= 1.5, title + " allows time to react before attack")
	if site["id"] == "first_light" and not group.is_empty():
		var scout: Alien = group[0]
		var health := ship.hull + ship.shield
		ship.position = point
		ship.look_at(ExpeditionSites.hub(ship.map_id))
		await physics_frame
		for frame in 112:
			server.session.server_tick += 1
			combat.tick(1.0 / 60.0)
		check(ship.hull + ship.shield < health and combat.records[id]["scan"] > 1.8, "An interceptor damages the pilot during an active scan")
		await replicate(server)
		var remote: Alien = pilot.aliens.get(scout.alien_id)
		check(is_instance_valid(remote) and remote.visible and remote.engaged and remote.life == scout.life, "The client can target the incoming ship")
		check(pilot.toast.contains("Interceptor inbound"), "The warning reaches the pilot")
		var ally := make_sector("CampaignAlly")
		await connect_pilot(ally, 1)
		var peer := ally.multiplayer.get_unique_id()
		if server.session.ships.has(peer):
			var friend := server.session.ships[peer]
			check(server.session.save_balances({}, {}, {}, {peer: saved(server, pilot)}), "Stage the arriving pilot on First Light")
			friend.position = point + Vector3.RIGHT * 20.0
			combat.tick_story(peer, 0.0)
			check(responders(server, 0) == [scout] and ally.aliens.has(scout.alien_id) and ally.aliens[scout.alien_id].alive, "A late co-op pilot shares the active fight")
			scout.take_damage(10.0, friend)
		scout.take_damage(scout.max_hull + scout.max_shield + 1.0, ship)
		if combat.records.has(peer):
			check(combat.records[peer]["credits"] == int(scout.tuning()["reward"] / 2), "Interceptor bounties use ordinary shared rewards")
			ally.session.disconnect_session("Leave the encounter")
			await wait_until(func(): return not server.session.ships.has(peer), 8.0, "ally departure")
			check(ally.aliens.size() == 5, "A disconnect clears the client's temporary ships")
		ship.position = point + Vector3.BACK * 55
		combat.tick(15.0)
		ship.position = point
		combat.tick_story(id, 0.0)
		check(not scout.alive and responders(server, 0).is_empty(), "Leaving the field and retrying cannot farm another wave")
		ship.position = point + Vector3.BACK * 55
		await replicate(server)
		check(not remote.visible and not remote.alive, "The interceptor's defeat replicates")


func run() -> void:
	var directions := Story.hint(Story.STEPS[Story.index("frontier_watch")], 0)
	check(directions.contains("M4") and directions.contains("M2") and directions.contains("50 m") and not directions.contains("to jump"), "Off-map hints give the destination and approach before jumping")
	var server := make_sector("CampaignServer", true, CONTRACT_PORT)
	var pilot := make_sector("CampaignPilot")
	await connect_pilot(pilot, 0)
	if server.session.ships.is_empty():
		finish()
		return
	var id := pilot.multiplayer.get_unique_id()
	var ship := server.session.ships[id]
	var combat := server.session.combat
	station(server, pilot)
	for chapter in 2:
		pilot.session.combat.request_station("story_skip", str(chapter))
		await station_settled(pilot)
		await replicate(server)
	var stages := Expedition.empty_stages()
	for index in range(Story.chapter_start(2), Story.STEPS.size()):
		var step := Story.STEPS[index]
		var title: String = step["title"]
		var map: int = step["map"]
		var before := saved(server, pilot)
		check(Story.index(step["id"]) == index and before["step"] == index, title + " is unique and reached in sequence")
		if before["step"] != index:
			break
		check(Story.skip(before).is_empty(), title + " cannot be skipped")
		if ship.map_id != map:
			check(Story.site(before, ship.map_id).is_empty(), title + " stays off other maps")
			server.session.transfer(id, map)
			await wait_until(func(): return pilot.map_id == map, 8.0, "arrival in " + SectorMaps.code(map))
		await process_frame
		if step.get("drift", false) and step["type"] == "scan":
			check(is_instance_valid(pilot.story_sites.capsule) and pilot.story_sites.capsule.visible, title + " shows a moving pressure hull")
			if step["id"] == "last_passenger":
				check_lifeboat(pilot)
		if step["type"] in Story.POSITIONAL:
			await check_intercept(server, pilot, Story.site(before, map, server.session.server_tick))
		var credits: int = combat.records[id]["credits"]
		if step["type"] == "kill":
			for count in step["required"]:
				for alien: Alien in server.world_aliens.values():
					if alien.map_id == map and alien.kind == step["kind"]:
						alien.reset_encounter()
						ship.position = alien.home_position + Vector3.BACK * 80
						alien.take_damage(alien.max_hull + alien.max_shield + 1.0, ship)
						break
		else:
			var count: int = step["required"] if step["type"] == "route" else 1
			for hoop in count:
				var story := saved(server, pilot)
				var site := Story.site(story, map, server.session.server_tick)
				var point := Story.site_position(site)
				check(point.distance_to(SectorMaps.origin(map)) < 3500.0, title + " lies within the flight envelope")
				var local := point - ExpeditionSites.hub(map)
				for box in ExpeditionLandmarks.boxes(map):
					if box.grow(site["radius"]).has_point(local):
						check(false, title + " overlaps the structure")
				if count > 1:
					await wait_until(func(): return pilot.story_state() == story, 8.0, title + " checkpoint")
					var contacts := pilot.hud.navigation.contacts()
					var key: String = "story_" + step["id"]
					check(contacts.any(func(c: Dictionary): return c["key"] == key and c["position"] == point), title + " map follows the saved hoop")
					ship.position = SectorMaps.origin(map) + (step["route"][-1] if hoop == 0 else step["position"])
					combat.tick_story(id, 0.1)
					check(saved(server, pilot) == story and story["progress"] == hoop, title + " rejects out-of-order hoops")
					check(combat.records[id]["credits"] == credits, title + " pays only on the last hoop")
				ship.position = point
				ship.velocity = Vector3.ZERO
				if step.has("speed"):
					combat.tick_story(id, 0.1)
					check(saved(server, pilot) == story, title + " rejects a stationary pass")
					ship.velocity = Vector3.FORWARD * float(step["speed"])
				if step.has("choice"):
					ship.look_at(SectorMaps.gate_position(map, 3))
					combat.tick_story(id, 5.0)
					ship.look_at(ExpeditionSites.hub(map))
				if step.get("align", false):
					ship.look_at(point + Vector3.RIGHT * 100.0)
					combat.tick_story(id, 1.0)
					check(combat.records[id]["scan"] == 0.0, title + " rejects an off-axis nose")
					ship.look_at(ExpeditionSites.hub(map))
				if step.get("quiet", false):
					combat.tick_story(id, 1.0)
					check(combat.records[id]["scan"] == 1.0, title + " starts while silent")
					ship.velocity = Vector3.RIGHT * 4.0
					combat.tick_story(id, 1.0)
					ship.velocity = Vector3.ZERO
					ship.shot_cooldown = 0.3
					combat.tick_story(id, 1.0)
					check(combat.records[id]["scan"] == 0.0, title + " loses lock on movement and laser fire")
					ship.shot_cooldown = 0.0
				if step.get("drift", false):
					server.session.server_tick += 4 * Engine.physics_ticks_per_second
					combat.tick_story(id, 1.0)
					check(saved(server, pilot) == story and combat.records[id]["scan"] == 0.0, title + " leaves a stationary pilot behind")
				var seconds: int = step["required"] if step["type"] == "scan" else 1
				for second in seconds:
					server.session.server_tick += Engine.physics_ticks_per_second
					ship.position = Story.site_position(Story.site(story, map, server.session.server_tick))
					combat.tick_story(id, 1.0)
			check(combat.records[id]["credits"] == credits + step["credits"], title + " pays once")
		# The inherited snapshot helper expects the M1 roster. Inventory is
		# reliable across visits, so wait directly for the published step.
		await wait_until(func(): return pilot.story_state().get("step") == index + 1, 8.0, title + " replication")
		var expected := {"step": index + 1, "progress": 0}
		if step.has("choice"):
			expected["channel"] = "private"
		check(saved(server, pilot) == expected, title + " saves exactly one step")
		if step.has("build"):
			stages[map] += 1
			check(step["build"] == stages[map], title + " builds in order")
			await wait_until(func(): return pilot.construction == stages, 8.0, title + " construction update")
		check(Expedition.stages(server.session.store.pilots) == stages, title + " projects completed construction only")
		if step.has("intercept"):
			combat.tick(0.01)
			ship.position = SectorMaps.origin(map)
			combat.tick(0.01)
			check(responders(server, map).is_empty(), title + " releases the patrol slots when pilots leave")
		elif step.get("quiet", false):
			check(responders(server, map).is_empty(), title + " keeps silent reconnaissance clear of ambushes")
	check(stages == PackedByteArray([2, 2, 2, 2, 0, 0, 0, 2]), "The network is commissioned in all five sectors")
	await process_frame
	check(Story.complete(pilot.story_state()) and not pilot.story_sites.site.visible and pilot.hud.story_height() == 0.0, "Victory clears the objective and site")
	check(pilot.story_sites.comm.contains("First Rain complete."), "Victory reaches the pilot")
	finish()
