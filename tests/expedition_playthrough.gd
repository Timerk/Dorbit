extends "res://tests/offline_economy_test.gd"
## Run with a disposable profile. A graphical run captures the actual map,
## automated flight and each approach with the installed renderer.

var client: Sector


func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	var output := "res://build/validation/expedition"
	DirAccess.make_dir_recursive_absolute(output)
	var frame := root.get_texture().get_image()
	check(frame.save_png(output.path_join(label + ".png")) == OK, "Save " + label)
	if label.begins_with("landmark") or label == "archive":
		check(frame.save_webp(output.path_join(label + ".webp"), true, 0.94) == OK, "Compress " + label)


func press(action: String) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	root.push_input(event)
	await process_frame
	event.pressed = false
	root.push_input(event)
	await process_frame


func run() -> void:
	OfflineAuthority.discard_save()
	client = instantiate_sector()
	client.offline = true
	root.add_child(client)
	if not await wait_until(docked.bind(client), 15.0, "offline launch"):
		finish()
		return
	var session := client.session
	var server := session.local_authority.server
	var id: int = server.session.ships.keys()[0]
	var ship := server.session.ships[id]
	# Keep roaming AI out of this navigation and timing test.
	for alien: Alien in server.world_aliens.values():
		alien.laser_damage = 0.0
	session.launch()
	await wait_until(func(): return not client.preflight, 8, "released from dock")
	await wait_until(func(): return client.departure == null, 8, "departure returns control to the flight HUD")
	await create_timer(1.0).timeout
	var nav := client.hud.navigation
	var dimensions := Vector2i(960, 600)
	root.size = dimensions
	root.content_scale_size = dimensions
	DisplayServer.window_set_size(dimensions)
	await press("field_journal")
	await process_frame
	check(nav.overview.visible and nav.tabs.current_tab == 2, "Journal opens from flight")
	var journal := nav.journal
	# The keys the page names: arrows walk the records and Enter opens one.
	for row in Expedition.HUB:
		await press("ui_up")
	await press("ui_accept")
	check(journal.rows[0].has_focus() and journal.current == 0, "Arrows and Enter open a journal record")
	await press("ui_down")
	journal.rows[0].pressed.emit()
	await process_frame
	check(not journal.rows[0].disabled and journal.rows[1].disabled, "One lead available at launch")
	await capture("signal")
	check(Rect2(Vector2.ZERO, Vector2(dimensions)).encloses(nav.overview.get_global_rect()), "Journal fits the smallest window")
	journal.action.pressed.emit()
	check(not nav.overview.visible and nav.waypoint_key == "field0", "Plotting the signal resumes flight")
	await press("autopilot")
	var peak := 0.0
	var seen_field := false
	var deadline := Time.get_ticks_msec() + 55000
	while Time.get_ticks_msec() < deadline and Expedition.state(session.combat.inventory)["intel"] == 0:
		if not seen_field and client.story_sites.survey.visible:
			seen_field = true
			await capture("approach-signal")
		peak = maxf(peak, ship.velocity.length())
		if client.autopilot.status == "ROUTE BLOCKED":
			break
		await physics_frame
	print("Field flight: peak ", peak, " m/s, distance ", ship.position.distance_to(ExpeditionSites.point(0, 0)), " m, ", client.autopilot.status)
	check(seen_field, "The sampling shell appears on approach")
	check(peak > 150.0 and ship.position.distance_to(ExpeditionSites.point(0, 0)) <= 42, "Autopilot uses cruise and brakes inside the sampling zone")
	check(Expedition.state(session.combat.inventory)["intel"] == 1 and Expedition.state(saved_pilot()["equipment"])["intel"] == 1, "The in-process server saves and publishes the discovery")
	await capture("survey")
	await press("field_journal")
	journal.rows[0].pressed.emit()
	await process_frame
	await capture("archive")
	check(journal.headline.text == "Last boat out" and not journal.rows[1].disabled, "The journal decodes a record and exposes the next lead")
	await press("field_journal")
	if DisplayServer.get_name() != "headless":
		# Present a populated local journal at minimum size before staging the
		# inspection cameras. The server still owns the discovery tested above.
		client.set_physics_process(false)
		server.set_physics_process(false)
		var chart := Expedition.state(session.combat.inventory).duplicate(true)
		chart.merge({"intel": 4, "archive": 15, "signals": 15}, true)
		session.combat.inventory["expedition"] = chart
		client.set_construction(PackedByteArray([2, 2, 2, 2]))
		await press("field_journal")
		journal.select(Expedition.SEARCH)
		await capture("search")
		check(journal.rows.back().visible and Rect2(Vector2.ZERO, Vector2(dimensions)).encloses(nav.overview.get_global_rect()), "Hidden lead fits the smallest journal")
		journal.select(Expedition.HUB)
		await capture("assignment")
		await press("field_journal")
		dimensions = Vector2i(1440, 900)
		root.size = dimensions
		root.content_scale_size = dimensions
		DisplayServer.window_set_size(dimensions)
		client.player.position = ExpeditionSites.memory(0) + Vector3(15, 20, 91)
		client.player.look_at(ExpeditionSites.memory(0))
		client.player.sim_rotation = client.player.rotation
		await capture("memory")
		client.player.position = Sector.STATION_POSITION + Vector3(50, 45, 114)
		client.player.look_at(Sector.STATION_POSITION)
		client.player.sim_rotation = client.player.rotation
		client.hud.hide()
		await capture("retrofit")
		client.hud.show()
		for map in SectorMaps.network_maps():
			client.player.map_id = map
			client.activate_map(map)
			# Frame the structure from a flight approach. Ashfall's slipway
			# hangs below the navigation point to leave the centre open.
			var focus := ExpeditionSites.hub(map)
			if map == 2:
				focus.y -= 181
			var approach: Vector3 = [Vector3(190, 185, 825), Vector3(280, 214, 660),
				Vector3(-399, 209, 548), Vector3(220, 124, 690), Vector3(380, 200, 1550)][ExpeditionSites.ledger_slot(map)]
			client.player.position = focus + approach
			client.player.look_at(focus)
			client.player.sim_rotation = client.player.rotation
			client.hud.navigation.choose_contact("field4")
			await capture("approach-%d" % map)
			client.hud.hide()
			await capture("landmark-%d" % map)
			client.hud.show()
	client.queue_free()
	await process_frame
	finish()
