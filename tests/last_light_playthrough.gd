extends "res://tests/expedition_playthrough.gd"
## Launch a disposable offline pilot at Pressure Test. Only the starting
## chapter, ship budget and transfers are staged. Flight uses pilot input.

const THRUST := ["strafe_right", "strafe_left", "move_up", "move_down", "backward", "forward"]


func run() -> void:
	OfflineAuthority.discard_save()
	client = instantiate_sector()
	client.offline = true
	root.add_child(client)
	if not await wait_until(docked.bind(client), 30.0, "offline launch"):
		finish()
		return
	# Loading the pilot's graphics preferences overrides the launcher's FPS
	# cap. Keep the rendered replay within a predictable frame budget.
	if DisplayServer.get_name() != "headless" and "--write-movie" not in OS.get_cmdline_args():
		Engine.max_fps = 60
	var session := client.session
	var authority := session.local_authority.server.session
	var id: int = authority.ships.keys()[0]
	var ship := authority.ships[id]
	var mission := Story.index("pressure_test")
	check(authority.save_balances({id: ShipCatalog.price("goliath") + 50000}, {}, {}, {id: {"step": mission, "progress": 0}}), "Load the ark run")
	authority.combat.announce_story(id)
	authority.combat.records[id]["credits"] = ShipCatalog.price("goliath") + 50000
	await station_action("buy_ship", "goliath")
	var owned := ShipCatalog.owned_id(session.combat.inventory, "goliath")
	check(not owned.is_empty(), "Buy an endgame Longspan at the Outpost")
	await station_action("fit", "starter-engine", owned, "generator1")
	await station_action("fit", "starter-laser", owned, "laser1")
	await station_action("switch_ship", owned)
	check(ship.ship_model == "goliath", "Launch in the Longspan")
	session.launch()
	await wait_until(func(): return not client.preflight and client.departure == null, 15, "flight HUD")
	print("After ship change / hull ", ship.hull, " of ", ship.max_hull)
	client.request_repair()
	await wait_until(func(): return ship.hull == ship.max_hull, 6, "Outpost repairs before departure")
	check(ship.hull == 356000.0, "Start with a serviced Longspan")
	# The staged transfers take only a few frames. Allow the initial offline
	# disclosure the time it normally has during the trip out of M1.
	if "--record-flight" in OS.get_cmdline_user_args():
		await create_timer(17.0).timeout
	for map in [1, 3, SectorMaps.LAST_LIGHT]:
		authority.transfer(id, map)
		if not await wait_until(func(): return client.map_id == map and not session.jump_pending, 15, "gate arrival"):
			client.queue_free()
			finish()
			return
	await create_timer(1.0).timeout
	await capture("arrival")
	await press("sector_map")
	var nav := client.hud.navigation
	nav.tabs.current_tab = 1
	await capture("chart")
	nav.tabs.current_tab = 2
	nav.journal.open_sector(client.map_id)
	check(nav.journal.headline.text == "The Orchard", "Journal selects the connected sector beyond the three arenas")
	await capture("journal")
	nav.close_overview()
	await process_frame
	await create_timer(0.75).timeout
	print("Cruise / frame ", Engine.get_frames_drawn())
	var began := Time.get_ticks_msec()
	var marks := [400, -430, -920, -1200, -1600, -2020, -2280]
	var peak := 0.0
	Input.action_press("forward")
	Input.action_press("cruise")
	while Time.get_ticks_msec() - began < 180000 and ship.position.z > -2430 and ship.alive:
		peak = maxf(peak, ship.velocity.length())
		if not marks.is_empty() and ship.position.z < marks.front():
			await capture("lane%d" % marks.pop_front())
		await physics_frame
	Input.action_release("forward")
	Input.action_release("cruise")
	print("Last Light / peak ", peak, " m/s, elapsed ", (Time.get_ticks_msec() - began) * 0.001, " s, position ", ship.position)
	check(ship.alive and marks.is_empty() and peak > 150, "Cruise traverses the full lane without hitting the ark")
	await wait_until(func(): return client.story_state()["step"] == mission + 1, 6, "all five collars")
	var saved: Dictionary = saved_pilot()["equipment"]["story"]
	check(Story.valid(saved) and saved["step"] == mission + 1 and saved["progress"] == 0, "The server saves the last collar once")
	check(is_instance_valid(client.story_sites.spores) and client.story_sites.spores.get_child_count() == client.player.exhaust.nozzles.size(), "Dust follows every drive into quarantine")
	check(not nav.survey_notice.contains("LOST MEMORY"), "The memory off the flight path does not displace the sampling objective")
	await capture("outbound")
	print("Turn and follow / frame ", Engine.get_frames_drawn())
	await follow_float(mission + 1)
	check(client.story_state()["step"] == mission + 2, "Match the moving float long enough to finish the sample")
	await return_to_gate()
	check(not is_instance_valid(client.story_sites.spores), "The sample ends the contaminated wake")
	check(saved_pilot()["equipment"]["story"]["step"] == mission + 2, "The ice tug mission persists after the escape")
	print("Flight complete / frame ", Engine.get_frames_drawn(), " / wall seconds ", (Time.get_ticks_msec() - began) * 0.001)
	client.queue_free()
	await process_frame
	finish()


func station_action(verb: String, subject: String, hull: String = "", slot: String = "") -> void:
	var combat := client.session.combat
	combat.request_station(verb, subject, hull, slot)
	await wait_until(func(): return not combat.station_pending, 10.0, verb)


func fly_toward(facing: Vector3, movement: Vector3) -> void:
	var pilot := client.player
	var error := Vector2(angle_difference(pilot.rotation.y, atan2(-facing.x, -facing.z)), asin(facing.y) - pilot.rotation.x)
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = -error.limit_length(1.4 / Engine.physics_ticks_per_second) / pilot.mouse_sensitivity
	pilot.handle_mouse(motion)
	var thrust := pilot.basis.inverse() * movement
	for i in THRUST.size():
		var strength := thrust[i / 2] * (1 if i % 2 == 0 else -1)
		if strength > 0.01:
			Input.action_press(THRUST[i], strength)
		else:
			Input.action_release(THRUST[i])


## Scripted mouse and thrust inputs only. Keep the nose on the float and
## match its transverse velocity, the same way a pilot would strafe.
func follow_float(mission: int) -> void:
	var pilot := client.player
	var previous := Story.site_position(client.story_site())
	var sampling := false
	var test_reentry := "--reacquire" in OS.get_cmdline_user_args()
	var break_lock := false
	var left_field := false
	var reacquired := false
	var nav := client.hud.navigation
	var steering := InputEventAction.new()
	steering.action = "steer"
	steering.pressed = true
	pilot.handle_mouse(steering)
	for tick in 60 * Engine.physics_ticks_per_second:
		var site := client.story_site()
		if client.story_state()["step"] != mission or not pilot.alive or site.is_empty():
			break
		var target := Story.site_position(site)
		var host := client.session.local_authority.server.session
		var actual := Story.site_position(Story.site(client.story_state(), client.map_id, host.server_tick))
		if target.distance_to(actual) > 0.5:
			check(false, "Presented and authoritative quarantine orbits agree")
			break
		var offset := target - pilot.position
		var facing := offset.normalized()
		var drift := (target - previous) * Engine.physics_ticks_per_second
		previous = target
		if test_reentry and not left_field and client.story_sites.scan_seconds >= 0.65:
			break_lock = true
		if break_lock and offset.length() >= 48.0:
			break_lock = false
			left_field = true
			check(not nav.objective_hint(site, offset).contains("MATCH DRIFT"), "Leaving the field restores the bearing")
			check(client.story_sites.scan_seconds == 0.0, "Breaking contact resets the sample")
			print("Lost lock / frame ", Engine.get_frames_drawn(), " / range ", offset.length())
			await capture("lost-lock")
		if left_field and not reacquired and client.story_sites.scan_seconds > 0.3:
			reacquired = true
			print("Reacquired / frame ", Engine.get_frames_drawn(), " / range ", offset.length())
			await capture("reacquired")
		var gap := 85.0 if break_lock else 24.0
		var desired := (drift + facing * (offset.length() - gap)).limit_length(pilot.cruise_speed)
		fly_toward(facing, desired / pilot.cruise_speed)
		if tick % 120 == 0:
			print("Float / frame ", Engine.get_frames_drawn(), " / range ", offset.length(), " / scan ", client.story_sites.scan_seconds, " / hull ", pilot.hull)
		if not sampling and client.story_sites.scan_seconds > 2.0:
			sampling = true
			check(nav.objective_hint(site, offset).begins_with("MATCH DRIFT  2/7"), "Compass shows the sampling timer during contact")
			for contact in nav.contacts():
				if contact["ship"] is Alien:
					check(contact["color"] == FlightHud.RED, "Hostile contacts match the radar key")
			await capture("float")
		await physics_frame
	check(sampling and (not test_reentry or reacquired), "Sampling acquired after the approach")
	print("Sample end / frame ", Engine.get_frames_drawn(), " / hull ", pilot.hull)


## Stay in live combat during Sato's discovery and Brell's next assignment.
## Boost away from the float, then fly toward the Frontier gate.
func return_to_gate() -> void:
	var pilot := client.player
	var gate := SectorMaps.gate_position(SectorMaps.LAST_LIGHT, 3)
	var start := pilot.position.distance_to(gate)
	var radio := client.story_sites.radio
	var heard: Array[String] = []
	var rate := Engine.physics_ticks_per_second
	Input.action_press("boost")
	for tick in 21 * rate:
		if not pilot.alive:
			break
		if radio.playing and radio.stream.resource_path not in heard:
			heard.append(radio.stream.resource_path)
			print("Return radio / frame ", Engine.get_frames_drawn(), " / ", heard.back().get_file())
		if tick == 3 * rate:
			Input.action_release("boost")
		var heading := pilot.position.direction_to(gate)
		fly_toward(heading, heading)
		if tick == rate:
			await capture("sample")
		if tick % (3 * rate) == 0:
			print("Return / frame ", Engine.get_frames_drawn(), " / hull ", pilot.hull, " / distance ", pilot.position.distance_to(gate))
		await physics_frame
	Input.action_release("boost")
	for action in THRUST:
		Input.action_release(action)
	pilot.release_mouse()
	# Accelerated headless simulations can finish ahead of the audio clock.
	if DisplayServer.get_name() != "headless" and "--mix-audio" in OS.get_cmdline_user_args():
		var closing := StoryRadio.line(Story.STEPS[Story.index("yellow_flag")], "done")
		var briefing := StoryRadio.line(Story.STEPS[Story.index("snow_line")], "briefing")
		check(heard.slice(-2) == [closing, briefing] and not radio.playing and radio.transmission.is_empty(), "Hear Sato and Brell in full on the way out")
	check(pilot.alive and pilot.hull > 0.0 and pilot.position.distance_to(gate) < start - 700.0, "Escape toward the Frontier while the next briefing plays")
	print("Departure / hull ", pilot.hull, " / distance ", pilot.position.distance_to(gate))
	await capture("departure")
