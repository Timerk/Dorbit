extends "res://tests/hunting_contracts_test.gd"
## Chapter rules, every objective type through authenticated play, skipping and persistence.


func check_story_card_routes() -> void:
	var hud := FlightHud.new()
	var story := Story.empty()
	check(hud.story_card_objective(story, 3, 0.0) == "Gate to M2 / Rendezvous (M1)",
		"Comms Check on M4 names the first gate and the final site")
	check(hud.story_gate == 1, "The M4 guidance caption prioritizes M2 rather than the arrival gate")
	check(hud.story_hint.contains("50 m") and not hud.story_hint.contains("to jump"), "Remote guidance explains the approach before offering a jump")
	var ore_tax := {"step": Story.index("ore_tax"), "progress": 0}
	check(hud.story_card_objective(ore_tax, 0, 0.0) == "Gate to M2 / Skirmisher (M2)" and hud.story_gate == 1, "The first off-map hunt guides the pilot to Kepler")
	check(hud.story_card_objective(ore_tax, 1, 0.0) == Story.objective(ore_tax), "Arrival restores the hunt objective")
	check(hud.story_card_objective(story, 1, 0.0) == "Gate to M1 / Rendezvous (M1)",
		"Changing maps refreshes the next gate without advancing the story")
	check(hud.story_gate == 0, "The gate caption follows the changed route")
	check(hud.story_card_objective(story, 0, 0.0) == Story.objective(story) and hud.story_hint == Story.hint(Story.current(story)),
		"Returning home restores the steering tutorial")
	check(hud.story_gate == -1, "A local objective releases the previous gate caption")
	check(hud.story_card_objective(story, -1, 0.0) == "No route / Rendezvous (M1)",
		"An unavailable route still names the destination without inventing a gate")
	var scan := {"step": 2, "progress": 0}
	check(hud.story_card_objective(scan, 2, 0.0) == "Gate to M2 / Defense ring wreck (M1)",
		"Ring Scan names its own site away from home")
	for seconds: float in [1.0, 2.6]:
		check(hud.story_card_objective(scan, 0, seconds) == Story.objective(scan, seconds), "Local scan progress stays live")
	var hunt := {"step": 3, "progress": 1}
	check(hud.story_card_objective(hunt, 3, 0.0) == "Gate to M2 / Scout (M1)", "First Contact routes remote pilots back to Scout territory")
	check(hud.story_card_objective(hunt, 0, 0.0) == Story.objective(hunt), "Hunts show the local kill count")
	hud.free()


func run_rules() -> void:
	check_story_card_routes()
	var finale := {"step": Story.index("open_channel"), "progress": 0}
	check(Story.current({"step": 46, "progress": 0})["id"] == "night_shift", "Returning pilots resume at Passenger Twenty")
	check(Story.advance(finale, "scan", 6).is_empty(), "An unselected home channel cannot close the campaign")
	for channel in ["private", "public"]:
		var ending: Dictionary = Story.advance(finale, "scan", 6, "", channel)["story"]
		check(Story.complete(ending) and Story.valid(JSON.parse_string(JSON.stringify(ending))), "Channel persists at the end of the campaign")
		check(Story.advance(ending, "scan", 6, "", channel).is_empty(), "The final call pays once")
		check(Story.debrief(Story.current(finale), ending).contains("laughing" if channel == "private" else "roll call"), "The log keeps the chosen ending")
	var story := Story.empty()
	check(Story.valid(story) and Story.STEPS.size() == 64, "An empty story is valid and the ten chapters have 64 steps")
	check(Story.CHAPTERS.size() == 10 and Story.chapter_end(0) == 10 and Story.chapter_end(1) == 16, "The prologue has ten steps and chapter 1 has six")
	check(Story.chapter(9) == 0 and Story.chapter(10) == 1 and Story.chapter(16) == 2 and Story.chapter(Story.STEPS.size()) == 9, "Steps and a finished story map to their chapters")
	for invalid: Variant in [null, {"step": 0}, {"step": Story.STEPS.size() + 1, "progress": 0}, {"step": 3, "progress": 2}, {"step": 0, "progress": -1}, {"step": 16, "progress": 1}, {"step": 0, "progress": 0, "extra": 1}]:
		check(not Story.valid(invalid), "Malformed story state is rejected: %s" % JSON.stringify(invalid))
	check(Story.valid({"step": 3, "progress": 1}) and Story.valid({"step": 10, "progress": 0}) and Story.valid({"step": 16, "progress": 0}), "Partial kills, a finished prologue and a legacy Groundwork save are valid")
	check(Story.current({}).is_empty() and Story.site({}, 0).is_empty(), "No inventory means no story step")
	check(Story.advance(story, "kill", 1, "Scout").is_empty(), "Events for another step type do not count")
	var kills := {"step": 3, "progress": 0}
	check(Story.advance(kills, "kill", 1, "Sentinel").is_empty(), "Kill steps require their alien kind")
	var partial := Story.advance(kills, "kill", 1, "Scout")
	check(partial["story"] == {"step": 3, "progress": 1} and partial["credits"] == 0 and partial["finished"].is_empty(), "A partial kill saves progress without a reward")
	var done := Story.advance(partial["story"], "kill", 1, "Scout")
	check(done["story"] == {"step": 4, "progress": 0} and done["credits"] == 1200 and done["finished"]["id"] == "first_contact", "The final kill pays once and moves to the next step")
	check(Story.advance({"step": 6, "progress": 8}, "collect", 50)["story"] == {"step": 7, "progress": 0}, "Large pickups complete collection without overflowing progress")
	var total_credits := 0
	var total_research := 0
	for index in Story.STEPS.size():
		var step: Dictionary = Story.STEPS[index]
		if index < 10:
			total_credits += step["credits"]
			total_research += step["research"]
		check(not Story.hint(step).contains("{") and not Story.hint(step).contains("}"), "%s hint names bound keys" % step["title"])
		check(Story.CONTACTS.has(step["contact"]), "%s has a known contact" % step["title"])
		# Combat and flight rewards save through the combat ledger, which carries no lab stock.
		check(not step.has("lab") or step["type"] in ["lab_upgrade", "lab_ship", "research", "deliver"], "%s pays lab stock only from a station or Skylab transaction" % step["title"])
	check(total_credits == 17300 and total_research == 4, "The prologue totals 17,300 CR and 4 research points")
	var skipped := Story.skip(story)
	check(skipped["story"] == {"step": 10, "progress": 0} and skipped["credits"] == total_credits and skipped["research"] == total_research and skipped["lab"].is_empty(), "Skipping the prologue pays only its remaining step rewards")
	check(Story.skip({"step": 9, "progress": 0})["credits"] == 5000, "Skipping late pays only the remaining steps")
	var groundwork := Story.skip({"step": 10, "progress": 0})
	check(groundwork["story"] == {"step": 16, "progress": 0} and groundwork["credits"] == 11500 and groundwork["research"] == 3 and groundwork["lab"] == {"prometid": 50, "duranium": 50}, "Skipping chapter 1 pays its credits, research and lab stock")
	check(Story.skip({"step": 16, "progress": 0}).is_empty(), "Campaign steps cannot be skipped")
	check(Story.advance({"step": 10, "progress": 0}, "lab_upgrade", 1, "collector").is_empty() and Story.advance({"step": 10, "progress": 0}, "lab_upgrade", 1, "basic")["lab"] == {"prometid": 50, "duranium": 50}, "Only a Basic upgrade completes Industry Online, which grants lab stock")
	check(Story.advance({"step": 13, "progress": 0}, "lab_upgrade", 1, "prometidRefinery").is_empty() and not Story.advance({"step": 13, "progress": 0}, "lab_upgrade", 1, "collector").is_empty(), "Raw Supply needs a collector upgrade")
	check(Story.objective({"step": 2, "progress": 0}, 2.6) == "Hold position inside the scan field  2 / 5 s", "Scan objectives show elapsed seconds")
	var handoff := Story.completion_lines(Story.STEPS[9], {"step": 10, "progress": 0})
	check(handoff.size() == 2 and handoff[0][1].ends_with("Operation Foothold complete.") and handoff[1] == ["brell", Story.STEPS[10]["briefing"]], "The prologue's last step closes it and hands over to chapter 1")
	check(Story.completion_notice(Story.STEPS[15], {"step": 16, "progress": 0}).contains("Operation Groundwork complete."), "Groundwork closes before the next briefing")
	check(Story.reward_text(1000, 0, {"prometid": 50, "duranium": 50}) == "+1,000 CR and Emberglass x50, Jadesteel x50 in Foundry", "Lab stock rewards use the current names")
	var pilot := {"credits": PilotStore.MAX_CREDITS - 10, "equipment": Equipment.starter(), "skylab": Skylab.bootstrap(0)}
	pilot["equipment"]["story"] = {"step": 10, "progress": 0}
	pilot["skylab"]["inventory"]["prometid"] = Skylab.capacities(pilot["skylab"])["prometid"] - 20
	Story.record_lab(pilot, "upgrade", {"module": "basic"})
	check(Story.state(pilot["equipment"])["step"] == 11 and pilot["credits"] == PilotStore.MAX_CREDITS and pilot["skylab"]["inventory"]["prometid"] == Skylab.capacities(pilot["skylab"])["prometid"] and pilot["skylab"]["inventory"]["duranium"] == 50, "Recorded rewards saturate the wallet and stop at storage capacity")
	check(Skylab.valid(pilot["skylab"], pilot["equipment"]), "Granted lab stock keeps Skylab valid")
	Story.record_lab(pilot, "ship", {})
	check(Story.state(pilot["equipment"])["step"] == 11, "Events for a later step do not count early")
	var equipment := Equipment.starter()
	equipment["story"] = {"step": 4, "progress": 0}
	check(Equipment.valid(equipment), "Saved story progress keeps equipment valid")
	equipment["story"] = {"step": 4, "progress": 5}
	check(not Equipment.valid(equipment), "Equipment with impossible story progress is rejected")


func capture(client: Sector, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://build/validation")
	check(client.get_viewport().get_texture().get_image().save_png("res://build/validation/" + label + ".png") == OK, "Save rendered " + label)


func press(client: Sector, input: String) -> void:
	var event := InputEventAction.new()
	event.action = input
	event.pressed = true
	client.get_viewport().push_input(event)


func site_clear(server: Sector, location: Vector3) -> bool:
	if location.distance_to(SectorMaps.origin(0)) > Sector.MAP_RADIUS - 100.0:
		return false
	for collider: CollisionShape3D in server.find_children("*", "CollisionShape3D", true, false):
		if collider.get_parent() is StaticBody3D and collider.shape is SphereShape3D and location.distance_to(collider.global_position) < collider.shape.radius + 10.0:
			return false
	return location.distance_to(Sector.STATION_POSITION) > Sector.REPAIR_RADIUS


func reach(server: Sector, client: Sector, seconds: float = 0.02) -> void:
	var ship := server.session.ships[client.multiplayer.get_unique_id()]
	var step := Story.current(Story.state(server.session.store.pilots[server.session.pilot_ids[client.multiplayer.get_unique_id()]]["equipment"]))
	ship.position = Story.site_position(step)
	ship.velocity = Vector3.ZERO
	server.session.combat.tick(seconds)
	await settle(0.08)
	await replicate(server)


func saved(server: Sector, client: Sector) -> Dictionary:
	return Story.state(server.session.store.pilots[server.session.pilot_ids[client.multiplayer.get_unique_id()]]["equipment"])


func fight_scout(server: Sector, pilot: Sector, partner: Sector = null) -> void:
	var combat := server.session.combat
	var id := pilot.multiplayer.get_unique_id()
	var ship := server.session.ships[id]
	combat.tick_story(id, 0.02)
	var group := server.aliens.values().filter(func(a: Alien): return a.interceptor and a.alive)
	check(group.size() == 1, "The hunt brings one Scout to the pilot")
	if group.is_empty():
		return
	var scout: Alien = group[0]
	var distance := ship.position.distance_to(scout.position)
	check(scout.kind == "Scout" and distance >= 150 and distance <= 205 and combat.choose_target(scout) == ship, "Scout arrives within engagement range")
	check(scout.shot_cooldown >= 3.9 and scout.firing_blocker(ship).is_empty(), "A clear approach gives the pilot time to react")
	await replicate(server)
	var remote: Alien = pilot.aliens.get(scout.alien_id)
	check(is_instance_valid(remote) and remote.alive and remote.life == scout.life, "The pilot sees the new Scout life")
	pilot.hud.navigation.sync_waypoint()
	check(pilot.hud.navigation.destination()["ship"] == remote and pilot.target == null, "The compass points at the incoming Scout without taking the lock")
	if partner != null:
		var health := ship.shield + ship.hull
		for frame in 248:
			combat.tick(1.0 / 60.0)
		check(ship.shield + ship.hull < health, "The lead Scout opens fire after the initial grace period")
		var ally := server.session.ships[partner.multiplayer.get_unique_id()]
		ally.position = ship.position + Vector3.RIGHT * 18
		scout.take_damage(1, ally)
	scout.take_damage(scout.max_hull + scout.max_shield + 1, ship)
	combat.tick_story(id, 0.02)
	check(not scout.alive, "The next Scout waits while the wreck clears")
	await replicate(server)
	for frame in 181:
		combat.tick(1.0 / 60.0)


# Operation Groundwork through authenticated Skylab, research, combat and transport requests.
func play_groundwork(server: Sector, pilot: Sector) -> void:
	var store := server.session.store
	var id := pilot.multiplayer.get_unique_id()
	var pilot_id: String = server.session.pilot_ids[id]
	var lab: Dictionary = store.pilots[pilot_id]["skylab"]
	check(Research.learn_blocker(Research.state(store.pilots[pilot_id]["equipment"]), "reinforced_plating", lab["inventory"]).begins_with("Need Emberglass"), "A new pilot lacks the refined stock for a first research level")
	pilot.session.combat.request_lab("upgrade", {"module": "enduriumCollector"})
	await station_settled(pilot)
	await replicate(server)
	check(saved(server, pilot)["step"] == 10 and pilot.session.combat.station_message == "Upgrade Basic first.", "Collectors cannot outgrow Basic, which the first step teaches")
	var credits: int = store.pilots[pilot_id]["credits"]
	var prometid := int(store.pilots[pilot_id]["skylab"]["inventory"]["prometid"])
	# Station menus stay open from the Skylab upgrade through the research level.
	pilot.paused = true
	pilot.session.combat.request_lab("upgrade", {"module": "basic"})
	await station_settled(pilot)
	await replicate(server)
	lab = store.pilots[pilot_id]["skylab"]
	check(saved(server, pilot)["step"] == 11 and store.pilots[pilot_id]["credits"] == credits - 500 + 1000 and int(lab["inventory"]["prometid"]) == prometid + 50, "A Basic upgrade pays the step reward and lab stock with its cost")
	check(pilot.session.combat.station_message == "Upgrade started. Industry Online complete: +1,000 CR and Emberglass x50, Jadesteel x50 in Foundry.", "The Foundry confirmation reports the step reward")
	await process_frame
	check(pilot.story_sites.comm_lines.size() == 2 and pilot.story_sites.comm_lines[1][0] == "sato", "Sato briefs the research step")
	server.session.ships[id].position = Vector3(0, 0, 400)
	server.session.ships[id].alive = false
	pilot.session.combat.request_station("research", "reinforced_plating")
	await station_settled(pilot)
	check(saved(server, pilot)["step"] == 11, "Research waits for rescue")
	server.session.ships[id].alive = true
	station(server, pilot)
	var points: int = Research.state(store.pilots[pilot_id]["equipment"])["points"]
	pilot.session.combat.request_station("research", "reinforced_plating")
	await station_settled(pilot)
	await replicate(server)
	check(saved(server, pilot)["step"] == 12 and Research.level(Research.state(store.pilots[pilot_id]["equipment"]), "reinforced_plating") == 1 and Research.state(store.pilots[pilot_id]["equipment"])["points"] == points, "Learning a level with the granted stock completes Countermeasures and refunds its point")
	check(pilot.session.combat.station_message.ends_with("Countermeasures complete: +2,000 CR and +1 research point."), "The research confirmation reports the step reward")
	await process_frame
	var sites := pilot.story_sites
	check(sites.comm_lines.size() == 2 and sites.comm_lines[0][0] == "brell" and sites.comm_lines[1][0] == "sato" and sites.comm_queue.size() == 1, "Research behind the menu queues its transmission after Brell's unseen one")
	pilot.paused = false
	sites.comm_time = 0.001
	await process_frame
	await process_frame
	check(sites.comm_lines[0][0] == "sato" and sites.comm_lines[-1][0] == "vance" and sites.comm_time > 0.0 and sites.comm_queue.is_empty(), "The queued research transmission follows once flight resumes")
	server.session.combat.tick_story(id, 0.02)
	check(not server.aliens.values().any(func(a: Alien): return a.interceptor and a.alive), "Scouts wait until the pilot leaves station protection")
	server.session.ships[id].position = Sector.STATION_POSITION + Vector3.BACK * 260
	for count in 3:
		await fight_scout(server, pilot)
	check(saved(server, pilot)["step"] == 13, "Three Scout kills complete the field test")
	pilot.session.combat.request_lab("finish_upgrade", {"module": "basic"})
	await station_settled(pilot)
	check(saved(server, pilot)["step"] == 13 and store.pilots[pilot_id]["skylab"]["modules"]["basic"]["level"] == 2, "Finishing Basic is not itself a story step")
	pilot.session.combat.request_lab("upgrade", {"module": "terbiumCollector"})
	await station_settled(pilot)
	await replicate(server)
	check(saved(server, pilot)["step"] == 14 and store.pilots[pilot_id]["skylab"]["modules"]["terbiumCollector"]["upgrade"] != null, "A collector upgrade completes Raw Supply once Basic allows it")
	pilot.session.combat.request_lab("ship", {"manifest": {"prometium": 10}})
	await station_settled(pilot)
	await replicate(server)
	check(saved(server, pilot)["step"] == 15 and store.pilots[pilot_id]["skylab"]["shipment"] != null, "Dispatching a shipment completes the supply line")
	points = Research.state(store.pilots[pilot_id]["equipment"])["points"]
	await kill(server, "Sentinel", [pilot])
	check(saved(server, pilot)["step"] == 16 and Research.state(store.pilots[pilot_id]["equipment"])["points"] == points + 2, "A Sentinel kill completes chapter 1 with its research reward")
	await process_frame
	check(pilot.story_sites.comm.contains("Operation Groundwork complete."), "The last transmission closes chapter 1")


func run() -> void:
	run_rules()
	var server := make_sector("StoryServer", true, CONTRACT_PORT)
	# Random patrols can kill the stationary pilot or block the mission Scout.
	# Clear old homes inside the station exclusion zone before rerolling M1,
	# since each placement checks every other patrol's home.
	server.spawn_rng.seed = 84021
	for patrol: Alien in server.aliens.values():
		patrol.home_position = Sector.STATION_POSITION
	for patrol: Alien in server.aliens.values():
		server.relocate_alien(patrol)
	for step: Dictionary in Story.STEPS.slice(0, Story.chapter_start(2)):
		if step["type"] in Story.POSITIONAL:
			check(site_clear(server, Story.site_position(step)), "%s site is inside safe space and clear of obstacles" % step["title"])
	var pilot := make_sector("StoryPilot")
	var partner := make_sector("StoryPartner")
	for client: Sector in [pilot, partner]:
		client.get_viewport().size = Vector2i(1440, 900)
		client.get_viewport().render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await connect_pilot(pilot, 0)
	await connect_pilot(partner, 1)
	if server.session.ships.size() != 2:
		check(false, "Story pilots authenticate")
		finish()
		return
	var store := server.session.store
	var id := pilot.multiplayer.get_unique_id()
	var pilot_id: String = server.session.pilot_ids[id]
	var combat := server.session.combat
	await settle(0.1)
	check(pilot.story_state() == Story.empty(), "New pilots start the prologue")
	check(pilot.story_sites.comm == Story.transmission(Story.STEPS[0]) and pilot.story_sites.comm.begins_with("VANCE:"), "Joining shows Vance's current briefing as a transmission")
	check(pilot.story_sites.comm_time > 0.0 and pilot.story_sites.comm_time <= StorySites.OPENING_SECONDS, "The opening line uses the short briefing duration")
	check(pilot.story_sites.comm_lines.size() == 1 and pilot.story_sites.comm_lines[0][0] == "vance", "The briefing transmission is attributed to its contact")
	for contact: String in Story.CONTACTS:
		var picture := StorySites.portrait(contact)
		check(picture != null and maxi(picture.get_width(), picture.get_height()) <= 512, "%s has a portrait within the UI budget" % contact)
	await process_frame
	check(pilot.story_sites.site.visible and pilot.hud.story_height() > 0.0, "The first site and flight card section are shown")
	check(pilot.story_sites.gate.visible and not pilot.story_sites.beam.visible,
		"The launch rendezvous uses the ring without a locator beam")
	pilot.hud.layout.entries.clear()
	check(not pilot.hud.layout.shown("radar") and not pilot.hud.layout.shown("guidance") and not pilot.hud.layout.shown("station"), "An online first flight holds back the radar, destination and station shortcuts")
	await capture(pilot, "story-comms-check")
	for name: String in Story.CONTROLS:
		var rows: Array = Story.CONTROLS[name]
		check(rows.size() >= 1 and rows.size() <= 3, "%s is a short lesson" % name)
		for row: Array in rows:
			for input: String in row[0]:
				check(InputMap.has_action(input) or input == HudLayout.ACTION, "%s uses a real control" % name)
				check(input != "jump_gate", "The gate handles its own proximity prompt")
	var sites := pilot.story_sites
	check(sites.tips == Story.CONTROLS["comms_check"] and not sites.tips_used.has(true), "The first step opens its controls pop-up")
	press(pilot, "backward")
	await process_frame
	check(sites.tips_used == [false, true, false], "Pressing a taught control ticks its row")
	for input: String in ["steer", "strafe_right"]:
		press(pilot, input)
	await process_frame
	check(not sites.tips.is_empty() and not sites.tips_used.has(false), "The pop-up lingers once every control is tried")
	await settle(StorySites.TIPS_LINGER + 0.2)
	check(sites.tips.is_empty(), "The pop-up closes after its controls are tried")
	# A supply checkpoint and story reward in the same tick must preserve both.
	var next := store.pilots.duplicate(true)
	next[pilot_id]["credits"] = 100000
	next[pilot_id]["ammo"]["x1"] = 0
	next[pilot_id]["equipment"]["items"]["buyer"] = {"model": "ammo-cpu", "ship": "starter", "slot": "extra1", "enabled": true, "ammo_type": "x1"}
	check(store.persist(next), "Seed automatic supplies before reaching the story waypoint")
	combat.records[id]["credits"] = 100000
	var ship := server.session.ships[id]
	ship.ammo = store.pilots[pilot_id]["ammo"].duplicate()
	combat.apply_equipment(id)
	ship.extras_clock = 1.0
	var credits: int = 99000
	await reach(server, pilot)
	check(saved(server, pilot)["step"] == 1 and store.pilots[pilot_id]["credits"] == credits + 300, "Reaching the rendezvous saves the step and its reward")
	check(ship.ammo["x1"] == 10000 and store.pilots[pilot_id]["ammo"]["x1"] == 10000 and combat.records[id]["credits"] == credits + 300, "Same-tick supplies and story completion retain purchased ammo, cost and reward")
	await process_frame
	check(pilot.story_state()["step"] == 1 and pilot.story_sites.comm.begins_with("VANCE: Clean flying."), "The owner receives progress and the contact's closing line")
	check(pilot.story_sites.beam.visible, "The next objective restores the long-range locator")
	check(sites.tips == Story.CONTROLS["survey_run"], "The next step opens its own controls pop-up")
	check(pilot.hud.layout.shown("radar") and pilot.hud.layout.shown("guidance") and not pilot.hud.layout.shown("station"), "The server's Survey Run step brings back the radar and destination online")
	check(sites.comm_lines.size() == 1 and sites.comm_lines[0][0] == "vance" and sites.comm_lines[0][1].ends_with(Story.STEPS[1]["briefing"]), "One speaker's closing line and next briefing share a portrait")
	var handover := Story.completion_lines(Story.STEPS[1], {"step": 2, "progress": 0})
	check(handover.size() == 2 and handover[0][0] == "vance" and handover[1] == ["sato", Story.STEPS[2]["briefing"]], "A new speaker gets their own portrait line")
	await capture(pilot, "story-controls")
	check(pilot.hud.navigation.waypoint_key == "story_survey_run" and not pilot.autopilot.enabled, "The compass points at the survey site without engaging autopilot")
	check(sites.comm_time < StorySites.COMM_SECONDS, "Short briefings clear sooner than the longest exchanges")
	pilot.hud.navigation.choose_contact("story_survey_run")
	# A rendered capture resumes after drawing. The next process_frame
	# signal fires before StorySites has processed the plotted course.
	check(await wait_until(func(): return sites.tips == Story.CONTROLS["survey_course"], 1.0), "Autopilot appears only after plotting the survey course")
	sites.track_tips(Story.current(pilot.story_state()), StorySites.LESSON_SECONDS + 1.0)
	check(sites.tips.is_empty(), "An ignored control lesson expires")
	pilot.hud.navigation.choose_contact("station")
	await process_frame
	check(sites.tips.is_empty(), "Changing the waypoint does not repeat the map lesson")
	for pixels in [Vector2i(960, 600), Vector2i(1440, 900)]:
		pilot.get_viewport().size = pixels
		await process_frame
		var hud := pilot.hud
		var tips := hud.tutorial_rect()
		var clear := [hud.objectives_rect(), hud.navigation.radar_rect(), hud.navigation.guidance_rect(), hud.layout.default_rect("reticle")].all(func(card: Rect2) -> bool: return not card.intersects(tips))
		check(clear and Rect2(Vector2.ZERO, hud.size).encloses(tips), "The controls pop-up stays clear of flight cards at %d" % pixels.x)
	check(pilot.credits == credits + 300, "The owner's wallet includes the step reward")
	await reach(server, pilot)
	check(saved(server, pilot)["step"] == 2, "The survey run completes at its waypoint")
	await reach(server, pilot, 3.0)
	check(saved(server, pilot)["step"] == 2, "A partial scan does not complete the step")
	await capture(pilot, "story-ring-scan")
	check(pilot.hud.navigation.has_contact("story_ring_scan") and not pilot.hud.navigation.has_contact("story_survey_run"), "The current site replaces the previous map contact")
	check(pilot.hud.navigation.waypoint_key == "station", "A manually chosen destination survives a change of mission")
	server.session.ships[id].position = Story.site_position(Story.STEPS[2]) + Vector3(0, 0, 60)
	combat.tick(0.02)
	await reach(server, pilot, 3.0)
	check(saved(server, pilot)["step"] == 2, "Leaving the scan field restarts the scan")
	await reach(server, pilot, 2.1)
	check(saved(server, pilot)["step"] == 3, "Five seconds inside the field completes the scan")
	var ring := server.session.ships[id].position
	await kill(server, "Sentinel", [pilot])
	server.session.ships[id].position = ring
	pilot.hud.navigation.manual_waypoint = false
	check(saved(server, pilot) == {"step": 3, "progress": 0}, "Kills of another kind do not count")
	await fight_scout(server, pilot, partner)
	check(saved(server, pilot) == {"step": 3, "progress": 1} and saved(server, partner) == Story.empty(), "Contributors progress only steps that ask for the kill")
	station(server, partner)
	await fight_scout(server, pilot)
	await kill(server, "Sentinel", [pilot])
	check(saved(server, pilot)["step"] == 5, "Scout and Sentinel kills complete the combat steps")
	var research: int = Research.state(store.pilots[pilot_id]["equipment"])["points"]
	await reach(server, pilot)
	check(saved(server, pilot)["step"] == 6 and Research.state(store.pilots[pilot_id]["equipment"])["points"] == research + 1, "Recovering the recorder awards a research point")
	await kill(server, "Sentinel", [pilot])
	server.session.ships[id].position = server.loot.drops.values()[-1]["position"]
	combat.collect_loot()
	await settle(0.08)
	await replicate(server)
	check(saved(server, pilot)["step"] == 7, "Fresh loot pickups complete field salvage")
	var hold: Dictionary = store.pilots[pilot_id]["cargo"][store.pilots[pilot_id]["equipment"]["active_ship"]]
	var prometium := int(hold.get("prometium", 0))
	check(prometium >= 5, "Salvage provides Prometium for delivery")
	server.session.ships[id].position = Vector3(0, 0, 400)
	pilot.session.combat.request_station("story_deliver", "")
	await station_settled(pilot)
	check(saved(server, pilot)["step"] == 7, "Delivery follows station service rules")
	station(server, pilot)
	credits = store.pilots[pilot_id]["credits"]
	pilot.session.combat.request_station("story_deliver", "")
	await station_settled(pilot)
	await replicate(server)
	hold = store.pilots[pilot_id]["cargo"][store.pilots[pilot_id]["equipment"]["active_ship"]]
	check(saved(server, pilot)["step"] == 8 and int(hold.get("prometium", 0)) == prometium - 5 and store.pilots[pilot_id]["credits"] == credits + 2000, "Delivery consumes cargo and pays in one transaction")
	pilot.session.combat.request_station("story_deliver", "")
	await station_settled(pilot)
	check(saved(server, pilot)["step"] == 8 and pilot.session.combat.station_message == "Nothing to deliver for this step.", "Repeated delivery cannot pay twice")
	var relay := pilot.story_sites
	check(relay.beacon.visible and not relay.beacon_light.visible and not relay.beacon_lamp.get_shader_parameter("online"), "The approach relay starts on standby")
	check(is_equal_approx(relay.field.mesh.get_aabb().size.y * relay.field.scale.y, 60.0), "The displayed installation field matches the 30 m scan radius")
	await reach(server, pilot, 6.1)
	check(saved(server, pilot)["step"] == 9, "Holding at the beacon lights it")
	await process_frame
	check(pilot.story_sites.beacon_lit, "The owner's beacon is lit after installation")
	check(relay.beacon_light.visible and relay.beacon_lamp.get_shader_parameter("online") and not partner.story_sites.beacon_light.visible, "The relay lights and animated sweep follow each pilot's installation")
	station(server, pilot)
	research = Research.state(store.pilots[pilot_id]["equipment"])["points"]
	await action(server, pilot, "accept", "scout")
	combat.tick(0.02)
	await settle(0.08)
	await replicate(server)
	check(saved(server, pilot) == {"step": 10, "progress": 0} and Research.state(store.pilots[pilot_id]["equipment"])["points"] == research + 3, "Accepting a hunt completes the prologue with its research reward")
	await process_frame
	check(pilot.story_sites.comm_lines.size() == 2 and pilot.story_sites.comm_lines[1][0] == "brell" and pilot.hud.story_height() > 0.0, "Finishing the prologue hands over to Brell's first chapter 1 briefing")
	check(not pilot.story_sites.site.visible and not pilot.hud.navigation.contacts().any(func(contact: Dictionary) -> bool: return str(contact["key"]).begins_with("story_")), "Skylab steps have no site in space or on the map")
	await capture(pilot, "story-groundwork-flight")
	await play_groundwork(server, pilot)
	await process_frame
	check(pilot.hud.story_height() > 0.0 and pilot.story_sites.site.visible, "The aerial appears after Groundwork")
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store.path))
	check(int(file["pilots"][pilot_id]["equipment"]["story"]["step"]) == 16, "Story progress is written to the pilot ledger")
	# The partner skips at the board after arming the confirmation.
	var partner_id: String = server.session.pilot_ids[partner.multiplayer.get_unique_id()]
	station(server, partner)
	await replicate(server)
	partner.hud.quests.toggle_contracts()
	partner.hud.quests.show_story()
	check(partner.hud.quests.story_choices[0].visible and partner.hud.quests.story_choices[1].disabled and partner.hud.quests.story_skip.visible, "The Story tab lists current and locked steps")
	check(partner.hud.quests.story_portrait.texture == StorySites.portrait("vance") and partner.hud.quests.story_speaker.visible, "The Story tab shows the briefing contact's portrait")
	await process_frame
	await capture(partner, "story-board")
	partner.session.combat.request_station("story_deliver", "")
	await station_settled(partner)
	check(partner.session.combat.station_message == "Nothing to deliver for this step.", "Delivery is limited to delivery steps")
	credits = store.pilots[partner_id]["credits"]
	research = Research.state(store.pilots[partner_id]["equipment"])["points"]
	partner.hud.quests.act_on_story("story_skip")
	await station_settled(partner) # Returns at once when the press only arms confirmation.
	check(saved(server, partner) == Story.empty() and partner.hud.quests.story_skip.text.begins_with("CONFIRM") and partner.hud.quests.story_skip_chapter == 0, "The first skip press only asks for confirmation")
	# The prologue finishes before the armed confirmation is pressed, as when a hunt
	# completes Standing Orders; the confirmation must not carry over to chapter 1.
	partner.session.combat.request_station("story_skip", "0")
	await station_settled(partner)
	await replicate(server)
	check(saved(server, partner) == {"step": 10, "progress": 0} and store.pilots[partner_id]["credits"] == credits + 17300 and Research.state(store.pilots[partner_id]["equipment"])["points"] == research + 4, "Skipping completes the prologue and pays its remaining rewards")
	check(partner.session.combat.station_message == "Prologue skipped. +17,300 CR and +4 research points.", "The skip confirmation names the prologue")
	await process_frame
	partner.hud.quests.update_contract_panel()
	check(partner.hud.quests.story_skip_chapter == -1 and partner.hud.quests.story_skip.text == "SKIP CHAPTER 1" and partner.hud.quests.contract_slots.text == "Operation Groundwork / 0 of 6 complete", "The Story tab moves on to chapter 1")
	check(partner.hud.quests.story_headers[0].visible and partner.hud.quests.story_choices[9].visible and partner.hud.quests.story_choices[10].text.begins_with("1. Industry Online"), "Prologue steps stay listed and chapter 1 numbers its own steps")
	check(partner.hud.quests.story_selected == 10 and partner.hud.quests.contract_title.text == "Industry Online" and partner.hud.quests.contract_reward.text.ends_with("\nFoundry    Emberglass x50, Jadesteel x50"), "Progress selects the new current step and shows its lab stock reward")
	await process_frame
	await process_frame
	var list := partner.hud.quests.story_scroll.get_global_rect()
	check(list.encloses(partner.hud.quests.story_choices[10].get_global_rect()) and list.encloses(partner.hud.quests.story_headers[1].get_global_rect()), "The Story list scrolls to the new chapter and its current step")
	await capture(partner, "story-board-chapter-1")
	credits = store.pilots[partner_id]["credits"]
	partner.hud.quests.story_skip_chapter = 0
	partner.hud.quests.act_on_story("story_skip")
	await station_settled(partner) # Returns at once when the press only arms confirmation.
	check(saved(server, partner) == {"step": 10, "progress": 0} and partner.hud.quests.story_skip_chapter == 1 and partner.hud.quests.story_skip.text.begins_with("CONFIRM"), "A confirmation armed for the prologue only re-arms for chapter 1")
	partner.session.combat.request_station("story_skip", "0")
	await station_settled(partner)
	check(saved(server, partner) == {"step": 10, "progress": 0} and store.pilots[partner_id]["credits"] == credits and partner.session.combat.station_message.begins_with("Story chapter changed."), "The server rejects a skip named for an earlier chapter")
	var stock: Dictionary = store.pilots[partner_id]["skylab"]["inventory"].duplicate()
	partner.hud.quests.act_on_story("story_skip")
	await station_settled(partner) # Returns at once when the press only arms confirmation.
	await replicate(server)
	var lab: Dictionary = store.pilots[partner_id]["skylab"]["inventory"]
	check(saved(server, partner)["step"] == 16 and store.pilots[partner_id]["credits"] == credits + 11500 and int(lab["prometid"]) >= int(stock["prometid"]) + 50 and int(lab["duranium"]) >= int(stock["duranium"]) + 50, "Skipping chapter 1 pays its credits and lab stock")
	partner.session.combat.request_station("story_skip", "1")
	await station_settled(partner)
	check(store.pilots[partner_id]["credits"] == credits + 11500 and partner.session.combat.station_message.begins_with("Story chapter changed."), "A stale Groundwork request cannot skip the campaign")
	partner.hud.quests.update_contract_panel()
	check(not partner.hud.quests.story_skip.visible, "The campaign board has no skip action")
	partner.session.combat.request_station("story_skip", "2")
	await station_settled(partner)
	check(partner.session.combat.station_message == "Campaign chapters cannot be skipped." and saved(server, partner)["step"] == 16 and store.pilots[partner_id]["credits"] == credits + 11500, "Direct campaign skip requests cannot advance the world or pay")
	server.session.disconnect_session("Restart")
	await wait_until(clients_inactive.bind(server))
	check(server.session.host(test_port(CONTRACT_PORT)) == OK, "Server reopens the ledger")
	await connect_pilot(pilot, 0)
	await settle(0.1)
	check(pilot.story_state()["step"] == 16, "Restart restores the completed chapter")
	server.session.disconnect_session("Schema validation")
	await wait_until(clients_inactive.bind(server))
	var ledger: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store.path))
	ledger["pilots"]["pilot0"]["equipment"]["story"] = {"step": Story.STEPS.size() + 1, "progress": 0}
	write_ledger(store.path, ledger)
	var original := FileAccess.get_file_as_string(store.path)
	var reopened := PilotStore.new()
	check(not reopened.open(store.path.get_base_dir()) and FileAccess.get_file_as_string(store.path) == original, "Malformed story progress fails closed without changing saves")
	reopened.close()
	finish()
