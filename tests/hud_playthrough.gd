extends "res://tests/map_layout_playthrough.gd"
## Real viewport layout/input checks and deterministic presentation-state captures.


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	sector.set_physics_process(false)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	sector.settings.configure_input()
	sector.show_performance = false
	sector.toast_time = 0
	await sync_physics()
	var player := sector.player
	var hud := sector.hud
	var navigation := hud.navigation
	player.position = Vector3(500, 350, 600)
	player.rotation = Vector3(0.1, 0.5, 0)
	sector.aliens[1].position = Vector3(600, 440, 320)
	sector.select_target(sector.aliens[1])
	# Presentation fixture only: networking/payouts are covered by the existing
	# dedicated-server and hunting-contract suites. Freeze simulation throughout.
	sector.session.active = true
	for kind: String in ["scout", "sentinel", "heavy"]:
		sector.active_contracts[kind] = HuntingContracts.accept(kind)
	sector.active_contracts["scout"]["progress"] = 1
	# 1600 x 900 and 1986 x 900 are the stretched HUDs of a 16:9 screen and a
	# 1920 x 870 browser window.
	for pixels in [Vector2i(960, 600), Vector2i(1440, 900), Vector2i(1600, 900), Vector2i(1986, 900), Vector2i(1920, 1080)]:
		root.size = pixels
		root.content_scale_size = pixels
		DisplayServer.window_set_size(pixels)
		# Resizing the desktop window can lose focus and cancel autopilot.
		# Set up the active label after the resize for each layout sample.
		await process_frame
		sector.autopilot.enabled = true
		await capture("hud-flight-%d" % pixels.x)
		var viewport := Rect2(Vector2.ZERO, Vector2(pixels))
		var cards: Array[Rect2] = [hud.objectives_rect(), navigation.radar_rect(), hud.ship_rect(), navigation.guidance_rect(), hud.target_rect(), hud.ammo_bar.get_rect(), hud.layout.rect_for("speed")]
		for card: Rect2 in cards:
			check(viewport.encloses(card), "Flight cards stay inside the %d viewport" % pixels.x)
		for first in range(cards.size()):
			for second in range(first + 1, cards.size()):
				# Speed nests in the ship dial's lower-right corner, as in the Orbital layout.
				if first == 2 and second == 6:
					continue
				check(not cards[first].intersects(cards[second]), "Flight cards do not overlap at %d: %s / %s" % [pixels.x, cards[first], cards[second]])
		var dial_face := Rect2(hud.ship_rect().position, Vector2.ONE * hud.ship_rect().size.y)
		var speed := hud.layout.rect_for("speed")
		check(not speed.intersects(dial_face) and (not speed.intersects(hud.ship_rect()) or speed.position.y >= hud.ship_rect().position.y + hud.ship_rect().size.y * 0.66),
			"Speed clears the dial face and its figures at %d" % pixels.x)
		check(hud.objectives_rect().position.y == navigation.radar_rect().position.y and navigation.radar_rect().position.y <= 24, "Contracts and radar share a small top margin")
		check(is_equal_approx(hud.ship_rect().end.y, hud.target_rect().end.y), "Ship and target retain their bottom edge")
		# Wrapped slots can use the space between the hints and speed readout.
		var bar := hud.ammo_bar.get_rect()
		var prompt := hud.arrival.lower_rect(hud)
		check(prompt.get_center().x == hud.size.x * 0.5 and prompt.end.y < bar.position.y
			and prompt.position.y > hud.size.y * 0.5 + 40 and not prompt.intersects(hud.ship_rect())
			and not prompt.intersects(hud.ammo_bar.laser_leader()),
			"Gate prompt clears the dial, aim and quickslots at %d" % pixels.x)
		check(not bar.grow(24).has_point(hud.size * 0.5), "The quickslot bar clears the aiming area at %d" % pixels.x)
		if pixels == Vector2i(960, 600):
			check(bar.end.y == hud.size.y - 16 and not bar.intersects(hud.layout.rect_for("controls")), "Wrapped slots clear the compact hint row")
		elif pixels.x >= 1440:
			check(bar.end.y <= hud.ship_rect().end.y and bar.end.y <= hud.layout.rect_for("controls").position.y - 8, "The quickslot bar sits above the control hints at %d" % pixels.x)
		else:
			check(bar.end.y <= hud.ship_rect().position.y - 8, "The quickslot bar stacks above the status cards at %d" % pixels.x)
		var hud_size := hud.size
		hud.size.y += 16
		check(is_equal_approx(hud.ammo_bar.get_rect().end.y, bar.end.y + 16), "Ammo bar follows its HUD parent immediately during resize")
		hud.size = hud_size
		check(navigation.guidance_rect().position.y == navigation.radar_rect().position.y, "Destination guidance moves to the top row")
		check(navigation.autopilot_status.visible and navigation.autopilot_status.position.y >= navigation.radar_rect().end.y, "Active autopilot label sits below radar")
		if DisplayServer.get_name() != "headless":
			# The active autopilot reserves another row before the speed card.
			# Start at the actual end of the card reservations.
			for caption in hud.marker_labels.slice(hud.cards_reserved):
				for card: Rect2 in cards:
					check(not caption.intersects(card), "World captions avoid every HUD card after displacement")
		for button in [navigation.range_less, navigation.range_more, navigation.map_button]:
			check(navigation.radar_rect().encloses(button.get_rect()), "Radar click targets remain inside their card")
		for button in [navigation.range_less, navigation.range_more]:
			check(button.size == Vector2(26, 26), "Radar range buttons retain their compact size")
			check(button.get_rect().end.y <= navigation.radar_rect().position.y + 34, "Radar range buttons leave a gap above the header divider")
		await click_at(navigation.range_more.get_global_transform_with_canvas() * (navigation.range_more.size * 0.5))
		check(navigation.range_index == 2, "Native radar button changes range after repositioning")
		await click_at(navigation.range_less.get_global_transform_with_canvas() * (navigation.range_less.size * 0.5))
		check(navigation.range_index == 1, "Native radar button restores range")
		await click_at(navigation.map_button.get_global_transform_with_canvas() * (navigation.map_button.size * 0.5))
		check(navigation.overview.visible and not sector.auto_fire and not sector.autopilot.enabled, "Map button still opens overview and releases fire/autopilot")
		navigation.close_overview()
		await sync_physics()
		sector.auto_fire = false
		check(hud.fire_feedback().contains(GameSettings.binding_text("fire")), "Fire hint uses current binding")
		for reason in ["OUT OF RANGE", "TURN TOWARD TARGET", "LINE OF SIGHT BLOCKED"]:
			sector.auto_fire = true
			sector.weapon_status = reason
			check(hud.fire_feedback() == ("OUTSIDE FIRING ARC" if reason == "TURN TOWARD TARGET" else reason), "HUD retains authoritative firing blocker %s" % reason)
		sector.auto_fire = false
		sector.active_contracts["scout"]["required"] = 90
		sector.active_contracts["scout"]["progress"] = 90
		sector.cargo = {"prometium": sector.cargo_capacity}
		sector.notify("Reward pending: wallet full. Cargo full; return to Outpost 01 to trade.")
		sector.show_performance = true
		await capture("hud-alerts-%d" % pixels.x)
		check(not hud.layout.rect_for("performance").intersects(hud.ship_rect()), "Performance figures clear the ship name at %d" % pixels.x)
		sector.show_performance = false
		sector.active_contracts["scout"]["required"] = 3
		sector.active_contracts["scout"]["progress"] = 1
		sector.cargo = {}
		sector.toast_time = 0
	check(FlightHud.number(116000) == "116,000" and FlightHud.number(100000000) == "100,000,000", "Large health and credit values remain legible")
	root.size = Vector2i(960, 600)
	root.content_scale_size = root.size
	DisplayServer.window_set_size(root.size)
	sector.settings.rebind("fire", KEY_G)
	check(hud.fire_feedback().contains("G"), "Rebound fire appears in current HUD feedback")
	sector.settings.bindings = GameSettings.DEFAULT_BINDINGS.duplicate()
	sector.settings.configure_input()
	sector.session.active = false
	sector.autopilot.enabled = false
	sector.select_target(null)
	player.position = Sector.SPAWN_POSITION
	player.velocity = Vector3.ZERO
	player.time_since_hit = 10
	sector.objective_stage = 0
	await capture("hud-station-960")
	check(not navigation.autopilot_status.visible, "Disabled autopilot has no label")
	for stage in range(5):
		sector.objective_stage = stage
		await capture("hud-solo-%d-960" % stage)
	player.position = Vector3(0, 300, Sector.MAP_RADIUS)
	player.radiation_exposure = 5
	await capture("hud-radiation-960")
	check(navigation.destination()["key"] == "safe", "Radiation still takes navigation priority")
	player.alive = false
	sector.player_respawn = 3
	await capture("hud-rescue-960")
	check(not navigation.map_button.visible and not navigation.autopilot_status.visible, "Rescue hides live navigation actions")
	player.reset_health()
	await check_arrival()
	sector.client_only = true
	sector.session.status = "Connection lost. Reconnect from the menu."
	await capture("hud-disconnected-960")
	check(not navigation.map_button.visible, "Disconnected pilot has no live map action")
	sector.preflight = true
	await sync_physics()
	check(not navigation.map_button.visible, "Docked pilot has no flight map action")
	print("HUD replay: %d passed, %d failed" % [checks - failures, failures])
	sector.free()
	quit(0 if failures == 0 else 1)


func check_arrival() -> void:
	var hud := sector.hud
	var player := sector.player
	var travel := hud.arrival
	check(travel.threat(0) == "Home station", "Home is identified by its station role in both travel readouts")
	check(travel.threat(SectorMaps.LAST_LIGHT) == "Tier 4  /  Needles, Grafters and the Custodian",
		"M5 uses its connected-sector tier and threat despite its later network ID")
	sector.set_paused(false)
	player.position = SectorMaps.gate_position(0, 1)
	player.radiation_exposure = 0.0
	await sync_physics()
	sector.settings.reduce_motion = true
	travel.update(hud, 0.01, true)
	check(travel.progress == 1 and travel.destination == 1 and not travel.sealed, "Reduced motion shows the gate action immediately")
	hud.layout.entries["context"] = {"visible": false}
	travel.update(hud, 0.01, true)
	check(travel.progress == 0 and not hud.gate_prompt(1, true).is_empty(), "Hidden notifications leave the jump key to guidance")
	hud.layout.entries["context"] = {"visible": true, "position": Vector2(0.7, 0.65), "scale": 0.85}
	await process_frame
	await process_frame
	var placed := hud.layout.rect_for("context")
	check(travel.prompt_rect.position.is_equal_approx(placed.position) and is_equal_approx(travel.prompt_rect.size.x, placed.size.x),
		"A customized gate prompt follows the position and scale of Notifications")
	hud.layout.entries.clear()
	sector.settings.reduce_motion = false
	player.position = Sector.SPAWN_POSITION
	travel.update(hud, travel.PROMPT_TIME * 0.5, true)
	check(is_equal_approx(travel.progress, 0.5), "Leaving a gate eases out the prompt")
	travel.update(hud, travel.PROMPT_TIME, true)
	check(travel.progress == 0, "Leaving a gate clears the prompt")
	sector.settings.reduce_motion = true
	for destination in [1, 3, SectorMaps.LAST_LIGHT, 3, 1, 0, 4, 0]:
		var source := sector.map_id
		player.map_id = destination
		player.position = SectorMaps.arrival(destination, source)
		sector.session.finish_local_jump()
		await process_frame
		await process_frame
		check(travel.age < 0 and travel.progress == 0, "Travel to %d waits for the warp flash and withholds the prompt" % destination)
		sector.session.prompt_after = 0
		travel.update(hud, 1.0, true)
		check(travel.age > 0 and travel.age < travel.TITLE_TIME, "A new crossing to %d introduces the sector" % destination)
		var can_return := SectorMaps.links(destination, sector.open_rift).has(source)
		check(travel.progress == 0 and hud.gate_prompt(source, true).is_empty() != can_return, "An active title delays the return prompt without changing gate availability")
		# Inspect the actual reservation. World captions have already claimed
		# the remaining space by the end of the draw.
		await process_frame
		await process_frame
		var title := travel.title_rect
		check(title.has_area() and not title.intersects(hud.navigation.guidance_rect()) and not title.intersects(hud.navigation.radar_rect())
			and not title.intersects(hud.objectives_rect()) and title.end.y < hud.size.y * 0.5 - 60, "Title to %d clears the instruments and aim at minimum size: %s" % [destination, title])
		hud.marker_labels.assign([hud.navigation.guidance_rect(), hud.navigation.radar_rect(), hud.objectives_rect()])
		hud.marker_labels.append(Rect2(320, 100, 320, 150))
		check(not travel.upper_rect(hud, Vector2(296, 96)).has_area(), "An obstructing tutorial takes precedence over a title")
		hud.marker_labels.pop_back()
		travel.update(hud, 4.0, true)
		await sync_physics()
		check(travel.age == travel.TITLE_TIME, "Staying at the gate cannot replay the title")
		if can_return:
			check(travel.progress == 1 and travel.destination == source, "The return prompt follows the title")
		else:
			check(travel.progress == 0, "A collapsed rift has no return prompt")
		if destination == 4:
			sector.session.prompt_after = 0
			sector.session.combat.gate_summary = {"phase": "fighting"}
			travel.update(hud, 0.1, true)
			check(travel.sealed and travel.destination == 0, "A fighting arena seals the return prompt")
			sector.session.combat.gate_summary = {}
	var home := Vector3i(1, 0, 3)
	var outer := Vector3i(1, 1, 4)
	player.position = Sector.SPAWN_POSITION
	travel.crossing(hud, outer, home)
	check(travel.age == travel.TITLE_TIME, "A rescue to the home berth does not introduce M1")
	travel.crossing(hud, home, Vector3i(1, 0, 4))
	check(travel.age == travel.TITLE_TIME, "A relay or respawn in the same sector cannot replay an arrival")
	player.position = SectorMaps.arrival(0, 1)
	travel.crossing(hud, outer, home)
	hud.combat_remaining = 2.0
	travel.update(hud, 0.5, true)
	check(travel.age == travel.TITLE_TIME and travel.progress == 1, "Combat cancels the arrival and leaves the gate prompt available")
	hud.combat_remaining = 0.0
	travel.crossing(hud, outer, home)
	sector.set_paused(true)
	travel.update(hud, 0.5, true)
	sector.set_paused(false)
	check(travel.age == travel.TITLE_TIME, "Closing a menu cannot replay an arrival")
	sector.settings.reduce_motion = false
	sector.session.prompt_after = 0
	player.position = Sector.SPAWN_POSITION
