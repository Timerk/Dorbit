extends "res://tests/network_test.gd"
## A new offline pilot's first flight: the radar, destination card, control
## hints, target card, unused quickslots and station shortcuts wait for the
## Operations steps that use them, the HUD editor lesson arrives with the scan
## hold, and saved layouts, quickslot choices and later pilots are unaffected.
## Run rendered to save first-flight captures in build/validation.

# The reticle's segmented ring, drawn by FlightHud.draw_reticle.
const RETICLE_RADIUS := 15.0
# Clear space kept between the reticle and the first objective at launch.
const LAUNCH_GATE_MARGIN := 60.0


func make_offline(label: String) -> Sector:
	var viewport := SubViewport.new()
	viewport.name = label
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	worlds.append(viewport)
	set_multiplayer(SceneMultiplayer.new(), viewport.get_path())
	var sector := instantiate_sector()
	sector.offline = true
	viewport.add_child(sector)
	return sector


func docked(sector: Sector) -> bool:
	var session := sector.session
	return session.active and session.local and session.received_snapshot and not session.combat.inventory.is_empty() and not session.combat.station_pending


func resize(client: Sector, pixels: Vector2i) -> void:
	var viewport := client.get_viewport() as SubViewport
	viewport.size = pixels
	root.size = pixels
	await settle(0.3)


func capture(client: Sector, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	# A rendered run loses window focus, which pauses offline flight.
	client.set_paused(false)
	await settle(0.3)
	await RenderingServer.frame_post_draw
	var directory := ProjectSettings.globalize_path("res://build/validation")
	DirAccess.make_dir_recursive_absolute(directory)
	check(client.get_viewport().get_texture().get_image().save_png(directory.path_join(label + ".png")) == OK, "Save rendered " + label)


## Save a story step on the offline server and publish it through the normal
## inventory path. `observe` false returns once the inventory arrives, before
## StorySites has run for it; otherwise wait until StorySites has seen the step.
func at_step(client: Sector, step: int, observe: bool = true) -> void:
	var server := client.session.local_authority.server
	var id: int = server.session.ships.keys()[0]
	var combat := server.session.combat
	check(server.session.save_balances({id: int(combat.records[id]["credits"])}, {}, {}, {id: {"step": step, "progress": 0}}), "The offline server saves story step %d" % step)
	combat.announce_story(id)
	check(await wait_until(func(): return int(client.story_state().get("step", -1)) == step), "The client receives story step %d" % step)
	if observe:
		check(await wait_until(func(): return client.story_sites.seen_step == step), "StorySites shows story step %d" % step)
	client.hud.queue_redraw()
	await process_frame


## Whether a panel was drawn this frame, as its caption-avoidance rect.
func panel_drawn(client: Sector, id: String) -> bool:
	client.hud.queue_redraw()
	await process_frame
	await process_frame
	return client.hud.marker_labels.has(client.hud.layout.rect_for(id))


func station_drawn(client: Sector) -> bool:
	return await panel_drawn(client, "station")


## The quickslot actions the bar shows, in screen order.
func bar_slots(client: Sector) -> Array[String]:
	await process_frame
	# process_frame resumes before the bar's own _process; lay it out now.
	var bar := client.hud.ammo_bar
	bar.update_geometry()
	var result: Array[String] = []
	for index in bar.tiles.size():
		if bar.tiles[index].visible:
			result.append(bar.config.slots[index])
	return result


## Press a quickslot key through the flight input handler.
func press_quickslot(client: Sector, slot: int) -> void:
	var event := InputEventAction.new()
	event.action = "quickslot_%d" % slot
	event.pressed = true
	client._unhandled_input(event)
	await process_frame


## The on-screen centre of the tile showing an action, or a far point if hidden.
func tile_point(client: Sector, action: String) -> Vector2:
	var bar := client.hud.ammo_bar
	bar.update_geometry()
	var index := bar.config.slots.find(action)
	return bar.tiles[index].get_global_rect().get_center() if index >= 0 and bar.tiles[index].visible else Vector2(-1, -1)


## Whether the shown tiles sit side by side with the + button, centred on the
## bar's layout rect.
func bar_packed(client: Sector) -> bool:
	var bar := client.hud.ammo_bar
	var x := 0.0
	for tile: QuickslotTile in bar.tiles:
		if tile.visible:
			if not is_equal_approx(tile.position.x, x):
				return false
			x += 71
	var centre := client.hud.layout.rect_for("ammo").get_center().x
	return is_equal_approx(bar.toolbar.position.x, x) and absf(bar.get_global_rect().get_center().x - centre) < 1.0


## Pixels between the reticle's outer ring and the first objective's gate as
## seen from the launch camera at the given window size: negative when they
## overlap, and -1 when the gate centre is off screen.
func launch_gate_clearance(client: Sector, pixels: Vector2i) -> float:
	var viewport := client.get_viewport() as SubViewport
	var previous := viewport.size
	viewport.size = pixels
	var camera := client.player.camera
	var site := Story.site(client.story_state(), client.map_id)
	var location := Story.site_position(site)
	var centre := camera.unproject_position(location)
	# The gate quad, with its glow and ticks, reaches past the hoop.
	var extent := float(site["radius"]) * StorySites.GATE_SCALE
	var radius := centre.distance_to(camera.unproject_position(location + camera.global_basis.x * extent))
	var clearance := centre.distance_to(Vector2(pixels) * 0.5) - radius - RETICLE_RADIUS
	if camera.is_position_behind(location) or not Rect2(Vector2.ZERO, Vector2(pixels)).has_point(centre):
		clearance = -1.0
	viewport.size = previous
	return clearance


func check_departure(client: Sector) -> void:
	# The headless client skips rendering on launch. Exercise the same rig
	# explicitly there, and check the real Start hand-off in rendered runs.
	if DisplayServer.get_name() == "headless":
		BayDeparture.play(client)
	var camera := client.departure
	check(is_instance_valid(camera) and camera.current, "The bay camera follows launch confirmation")
	if not is_instance_valid(camera):
		return
	var pilot := client.player
	var spawn := pilot.global_transform
	var peer := Pilot.new()
	client.add_child(peer)
	peer.global_position = spawn.origin + Vector3.RIGHT * 6.0
	var berth := peer.global_transform
	var rest := peer.model.transform
	camera.join_launch(peer)
	check(not peer.model.visible and peer.visible, "The outside berth waits for the cut without hiding the network pilot")
	var briefing := client.story_sites.comm_time
	check(not client.hud.visible and not pilot.model.visible, "The launch shows a single hull without flight panels")
	check(camera.hull.global_position.distance_to(Sector.STATION_POSITION + BayDeparture.PAD) < 1.0, "The active hull lifts from inside the service bay")
	check(camera.service.shoes.size() == 2, "Two pairs of pressure shoes support the hull")
	for pad in camera.service.shoes:
		check(is_equal_approx(BayService.support_height(0.34, pad), BayDeparture.lift_height(0.34) + pad.y)
			and BayService.support_height(0.34, pad) > BayDeparture.PAD.y + pad.y + 0.3,
			"Pressure shoes lift the keel before the nose rotates")
		check(BayService.support_height(0.58, pad) < BayDeparture.lift_height(0.58) + pad.y
			and BayService.support_height(0.85, pad) < BayService.DECK,
			"Launch shoes let go before forward acceleration and collapse into the deck")
	await settle(0.18)
	check(client.story_sites.comm_time == briefing and briefing > 0.0, "The briefing waits for the pilot to see it")
	camera.elapsed = 0.79
	camera.frame(0.0)
	check(-camera.hull.global_basis.z.y > 0.08, "The hull pitches up as the drives lift it off the pad")
	var service := camera.service
	check(service.reflection.visible and service.spill.get_shader_parameter("heat") > 0.4
		and service.wash.light_energy > 4.0 and service.reflection.position.z < camera.hull.global_position.z - Sector.STATION_POSITION.z,
		"At release the jets light the lift behind the rising hull")
	camera.elapsed = BayDeparture.CUT - 0.01
	camera.frame(0.0)
	check(absf(camera.hull.global_basis.z.y) < 0.001, "The hull levels out before the broadside")
	check(is_zero_approx(service.spill.get_shader_parameter("heat")) and is_zero_approx(service.wash.light_energy),
		"The deck reflection and reflected light fade before the exterior cut")
	var mouth := camera.hull.global_position - Sector.STATION_POSITION
	var last_inside := camera.global_basis
	var inside_fov := camera.fov
	check(absf(mouth.x) < 1.0 and absf(mouth.y) < 8.0 and mouth.z > 14.5, "The hull clears the aperture before the exterior cut")
	# Check the full bank, including the closest approach to the camera.
	# Positive elevation in ship space keeps the dorsal panels in view.
	var minimum_elevation := 1.0
	var closest := INF
	var stays_framed := true
	var separation := INF
	var previous := last_inside
	var fastest := 0.0
	for step in 61:
		camera.elapsed = lerpf(BayDeparture.CUT, BayDeparture.DURATION, step / 60.0)
		camera.frame(0.0)
		var offset := camera.global_position - camera.hull.global_position
		if step > 0:
			fastest = maxf(fastest, previous.get_rotation_quaternion().angle_to(camera.global_basis.get_rotation_quaternion()))
		previous = camera.global_basis
		separation = minf(separation, peer.model.global_position.distance_to(camera.hull.global_position))
		if step == 0:
			check(peer.model.visible and peer.model.global_position.distance_to(berth.origin) > 10, "The second pilot emerges from the bay on the exterior cut")
			check(peer.exhaust.throttle > ShipExhaust.IDLE_THROTTLE, "The outside drives light for the climb")
			check(last_inside.get_rotation_quaternion().angle_to(camera.global_basis.get_rotation_quaternion()) < deg_to_rad(50.0), "The bay camera establishes the broadside direction before the cut")
			check(absf(camera.fov - inside_fov) <= 10, "The exterior cut retains a similar field of view")
			var bearing := offset.slide(Vector3.UP)
			check(bearing.angle_to(camera.hull.global_basis.x) < deg_to_rad(5.0), "The exterior cut opens broadside with the bay clear of the hull")
		minimum_elevation = minf(minimum_elevation, offset.normalized().dot(camera.hull.global_basis.y))
		closest = minf(closest, offset.length())
		if offset.angle_to(camera.global_basis.z) > deg_to_rad(camera.fov * 0.4):
			stays_framed = false
	check(minimum_elevation > 0.15, "The exterior tracking shot keeps the top of the banking hull visible")
	check(closest > 10.0, "The camera stays clear of the turning ship")
	check(stays_framed, "The hull stays inside the frame through the exterior pan")
	check(fastest < deg_to_rad(2.6), "The exterior camera rotates under 78 degrees per second throughout the bank")
	check(separation >= 5.9 and peer.global_transform.is_equal_approx(berth), "Formation preserves separation and the remote pilot's network pose")
	check(peer.model.transform.is_equal_approx(rest), "The second hull meets its live berth at handoff")
	check(camera.hull.global_transform.is_equal_approx(spawn) and camera.global_transform.is_equal_approx(pilot.camera.global_transform), "The exterior arc meets the pilot and chase camera")
	check(await wait_until(func(): return client.departure == null), "The bay camera retires on its own")
	check(pilot.global_transform.is_equal_approx(spawn) and pilot.velocity.is_zero_approx(), "Departure never displaces the network pilot")
	check(pilot.camera.current and pilot.model.visible and client.hud.visible, "Normal flight resumes with its hull, camera and instruments")
	client.settings.reduce_motion = true
	BayDeparture.play(client)
	check(client.departure == null, "Reduce motion skips the bay sequence")
	client.settings.reduce_motion = false
	BayDeparture.play(client)
	client.departure.join_launch(peer)
	peer.position += Vector3.FORWARD
	client.departure.frame(0.0)
	check(peer.model.visible and peer.model.transform.is_equal_approx(rest), "Remote movement returns its model to live flight immediately")
	peer.global_transform = berth
	client.departure.join_launch(peer)
	# Simulate the last hidden frame after a full-length departure.
	client.hud.intro_time = FlightHud.INTRO_TIME
	client.hud.ammo_bar.modulate.a = 1.0
	var skip := InputEventKey.new()
	client.departure.elapsed = BayDeparture.CUT + 0.42
	client.departure.frame(0.0)
	var screen_pos := client.departure.unproject_position(client.departure.hull.global_position)
	var nose := client.departure.unproject_position(client.departure.hull.to_global(Vector3.FORWARD))
	var lens := client.departure.fov
	skip.pressed = true
	skip.keycode = KEY_W
	client.get_viewport().push_input(skip)
	check(client.departure == null and pilot.camera.current and client.hud.visible, "The first flight input immediately restores the chase view")
	check(pilot.launch_blend > 0.0 and pilot.camera.unproject_position(pilot.model.global_position).distance_to(screen_pos) < 2.0,
		"Skipping during the turn preserves the ship's screen position on the live camera")
	check(is_equal_approx(pilot.camera.fov, lens)
		and pilot.camera.unproject_position(pilot.model.to_global(Vector3.FORWARD)).distance_to(nose) < 2.0,
		"The live hull preserves the last broadside heading and field of view")
	check(peer.model.visible and peer.model.transform.is_equal_approx(rest), "Skipping the departure also restores the joining ship")
	check(peer.exhaust.is_processing() and peer.exhaust.throttle == ShipExhaust.IDLE_THROTTLE, "Skipping restores live exhaust tracking")
	peer.free()
	check(client.hud.reveal("ship") == 0.0 and client.hud.ammo_bar.modulate.a == 0.0, "Instruments start transparent before the first chase draw")
	skip.pressed = false
	client.get_viewport().push_input(skip)
	await settle(Pilot.LAUNCH_BLEND_TIME + 0.1)
	check(pilot.launch_blend == 0.0 and pilot.camera.current, "The skip arc yields to ordinary chase without another input")
	BayDeparture.play(client)
	client.set_paused(true)
	check(await wait_until(func(): return client.departure == null) and pilot.model.visible, "Pausing ends the launch even without a key press")
	client.set_paused(false)


func check_bay_warmup(client: Sector) -> void:
	var warmup := client.browser_warmup
	if warmup == null:
		check(await wait_until(docked.bind(client)), "A new offline pilot docks at the outpost")
		if failures:
			return
		# Headless CI can still exercise an early START before the pad draws.
		warmup = BrowserWarmup.new()
		warmup.sector = client
		client.add_child(warmup)
		var model_visible := client.player.model.visible
		var hud_visible := client.hud.visible
		warmup.begin()
		client.main_menu.hide()
		client.main_menu.show()
		check(warmup.state == BrowserWarmup.State.IDLE and warmup.hidden.is_empty() and warmup.seen.is_empty()
			and warmup.probes.is_empty() and not client.warming_flight_view,
			"A same-frame disconnect and reopen cancels the draw without recording unseen groups")
		await process_frame
		warmup.begin()
		warmup.restore()
		warmup.begin_approach()
		var approach := warmup.approach_camera
		warmup._process(0.0)
		check(approach.current and warmup.approach_frame == 1, "The hidden approach waits for a completed draw")
		for _height in BrowserWarmup.APPROACH_HEIGHTS:
			check(not approach.has_node("FlightLightWarmup"), "The station views keep their normal lighting")
			warmup.on_frame_drawn()
			warmup._process(0.0)
		var fill := approach.get_node_or_null("FlightLightWarmup") as OmniLight3D
		check(fill != null and approach.is_position_in_frustum(fill.global_position)
			and not approach.is_position_in_frustum(Sector.STATION_POSITION),
			"The last sample sees the flight light with the station behind the camera")
		client.main_menu.hide()
		check(not is_instance_valid(approach) and not is_instance_valid(fill) and client.player.camera.current,
			"Leaving the menu during station preparation immediately restores the chase view")
		client.main_menu.show()
		warmup.begin_bay()
		var preview := warmup.bay_preview
		warmup._process(0.0)
		check(preview.current and not preview.can_process() and preview.elapsed == 0.0,
			"A preview waits for the pad to draw without processing flight input")
		check(client.departure == null and client.player.model.visible == model_visible and client.hud.visible == hud_visible,
			"Previewing the bay leaves live flight presentation alone")
		client.main_menu.hide()
		check(not is_instance_valid(preview) and client.player.camera.current and not client.warming_flight_view,
			"Leaving the menu immediately releases the preview and restores the chase camera")
		warmup.free()
		client.main_menu.show()
		return
	var poses := {}
	var approach_poses := {}
	var cargo_light_states := {}
	var gate_surfaces := {}
	var viewport := client.get_viewport()
	var observe := func():
		if warmup.shown_groups == warmup.total_groups and client.player.camera.current and not viewport.disable_3d:
			var cargo := client.get_node_or_null("WarmupExtraCargo") as MeshInstance3D
			var light := client.find_child("EffectLightWarmup", true, false) as OmniLight3D
			if cargo != null and client.player.camera.is_position_in_frustum(cargo.global_position):
				cargo_light_states[light != null and light.visible] = true
			for probe in warmup.probes:
				if probe.name.begins_with("WarmupExtraGate") and probe.is_visible_in_tree() \
						and client.player.camera.is_position_in_frustum(probe.global_position):
					gate_surfaces[probe.name] = true
		var camera := viewport.get_camera_3d()
		if camera != null and camera == warmup.approach_camera and not viewport.disable_3d:
			var fill := camera.get_node_or_null("FlightLightWarmup") as OmniLight3D
			approach_poses[camera.global_position] = fill != null and fill.is_visible_in_tree() and camera.is_position_in_frustum(fill.global_position)
		if camera is BayDeparture and not viewport.disable_3d:
			poses[camera.global_position] = true
			check(client.departure == null and client.preflight and client.main_menu.visible,
				"Only the hidden warm-up camera runs before launch")
	RenderingServer.frame_post_draw.connect(observe)
	check(await wait_until(docked.bind(client)), "A new offline pilot docks at the outpost")
	if not failures:
		check(await wait_until(func(): return not warmup.busy(), 60.0, "flight warm-up", true), "Warm-up finishes")
		check(warmup.prepared and not warmup.wants_docked_pass(), "Docking completes the flight pass without scheduling a repeat")
	RenderingServer.frame_post_draw.disconnect(observe)
	if not client.browser and not CombatVfx.cinematic():
		check(approach_poses.size() == 3 and approach_poses.values().count(true) == 1,
			"Compatibility draws the tower, upper deck and a single open-space view with the flight light")
		check(cargo_light_states.size() == 2, "Compatibility draws cargo with and without the combat light before launch")
	else:
		check(approach_poses.is_empty(), "Only desktop Compatibility needs extra station views")
		check(cargo_light_states.is_empty() if client.browser else cargo_light_states.has(false),
			"Forward+ prepares the first cargo drop before launch and the browser skips the desktop probe")
	check(not client.has_node("WarmupExtraCargo") and client.loot.meshes.is_empty(), "Warming cargo leaves no collectible or preview mesh")
	check(gate_surfaces.size() == (0 if client.browser else 2 if CombatVfx.cinematic() else 3),
		"Desktop draws the dust ring, extraction stream and any light-specific wreck finish before launch")
	check(client.find_child("WarmupExtraGate*", false, false) == null, "Gate surfaces leave the scene before flight")
	var expected := not client.browser and not client.settings.reduce_motion
	check(poses.size() >= 3 if expected else poses.is_empty(), "Desktop draws the pad, exterior cut and turn behind the menu")
	check(client.player.camera.current and viewport.disable_3d and client.departure == null,
		"The docked pilot gets its camera back with the flight viewport parked")


func check_compact_hints(hud: FlightHud) -> void:
	var layout := hud.layout
	var bar := hud.ammo_bar
	hud.refresh_control_hints(14)
	var needed := 6.0 * (hud.control_hints.size() - 1)
	for hint: Array in hud.control_hints:
		needed += hint[1] + 8 + hint[3]
	for mode in ["starter", "wrapped", "hidden", "vertical"]:
		bar.config.customized = mode != "starter"
		bar.config.vertical = mode == "vertical"
		layout.entries["ammo"] = {"visible": mode != "hidden"}
		bar.update_geometry()
		var row := layout.rect_for("controls")
		check(not row.intersects(layout.rect_for("speed")) and (mode == "hidden" or not row.intersects(bar.get_rect())),
			"Compact hints clear Speed and the %s bar" % mode)
		if mode == "wrapped":
			check(row.size.x >= FlightHud.CARD_WIDTH, "Wrapped slots leave the original hint space available")
		else:
			check(row.size.x >= needed, "All seven hints through Menu fit with the %s bar at 960 x 600" % mode)
	bar.config.vertical = false
	bar.config.customized = false
	layout.entries.erase("ammo")
	bar.update_geometry()


func check_small_arrival(client: Sector) -> void:
	var hud := client.hud
	var original_size := hud.size
	var original_toast := client.toast
	var arrival := FlightSession.arrival_notice(client.map_id)
	client.toast = arrival
	check(hud.context_toast(true) == "Arrived at M1 / Outpost 01.", "The live protected gate prompt leaves just the destination in the toast")
	check(hud.context_toast(false) == arrival, "Outside jump range the full arrival instructions remain")
	client.toast += " Hold RMB to steer."
	check(hud.context_toast(true) == client.toast, "An appended reminder survives the gate prompt")
	client.toast = original_toast

	# Measured below the opening transmission at 960 x 600. Even a single
	# line would run into the ship card, before adding the arrival toast.
	var start := Vector2(32, 326)
	var stack := Vector2(280, 82)
	hud.size = Vector2(960, 600)
	hud.layout.entries["guidance"] = {"visible": true}
	var clear_lane := Rect2(0, 208, 960, 228)
	check(hud.marker_bounds().has_point(Vector2(356, 380)), "Contacts below the old card edge still receive brackets")
	for id: String in ["ship", "target", "speed", "tutorial"]:
		check(not clear_lane.intersects(hud.layout.rect_for(id)), "Default %s clears the aim and chase lane at minimum size" % id)
	check_compact_hints(hud)
	var hints := hud.layout.rect_for("controls")
	check(not hints.intersects(hud.layout.speed_rect()) and not hints.intersects(hud.ship_rect()), "Speed and control hints have separate space below ship status")
	hud.layout.entries["ship"] = {"visible": true}
	check(not clear_lane.intersects(hud.ship_rect()), "Reopening status keeps the compact layout")
	hud.layout.editing = true
	hud.layout.store_rect("ship", Rect2(12, 300, 290, 174))
	hud.layout.editing = false
	check(hud.layout.rect_for("ship").is_equal_approx(Rect2(12, 300, 290, 174)), "Explicitly placed status retains the original meter layout")
	hud.layout.entries.erase("ship")
	hud.layout.entries.erase("guidance")
	var notices := Rect2(hud.notice_origin(start, stack), stack)
	check(Rect2(Vector2.ZERO, hud.size).encloses(notices) and not notices.intersects(hud.ship_rect().grow(8))
		and not notices.intersects(hud.tutorial_rect()), "Small-window gate notices clear ship instruments and Controls")
	hud.ammo_bar.update_geometry()
	var bar := hud.ammo_bar.get_rect()
	check(bar.end.y == hud.ship_rect().end.y and not bar.intersects(hud.layout.speed_rect())
		and not bar.intersects(hud.ship_rect()) and not bar.intersects(hud.target_rect()), "The packed starter bar docks between the status cards")
	hud.layout.entries["context"] = {"visible": true}
	check(hud.notice_origin(start, stack) == notices.position, "Reopening notifications preserves automatic placement")
	hud.layout.store_rect("context", Rect2(24, 200, 440, 80))
	check(hud.notice_origin(start, stack) == start, "Custom notifications retain their placement")
	hud.layout.entries.erase("context")
	hud.layout.entries["ammo"] = {"visible": true}
	var ammo := client.player.ammo.duplicate()
	client.player.ammo["x2"] = 100
	hud.ammo_bar.update_geometry()
	var expanded := hud.ammo_bar.get_rect()
	check(expanded.size.x > bar.size.x and expanded.end.y == bar.end.y and not expanded.intersects(hud.ship_rect())
		and not expanded.intersects(hud.target_rect()), "Buying Pulse II keeps the fourth slot in the dock after reopening")
	hud.layout.store_rect("speed", Rect2(400, 465, 130, 50))
	hud.ammo_bar.update_geometry()
	check(not hud.ammo_bar.get_rect().intersects(hud.layout.rect_for("speed"))
		and hud.ammo_bar.get_rect().end.y == bar.end.y and hud.ammo_bar.position.x > hud.size.x * 0.5,
		"Moving speed into the dock lets shortcuts use the vacant target corner, clear of the hull and aim")
	client.player.ammo = ammo
	hud.layout.entries.erase("speed")
	hud.layout.entries.erase("ammo")
	hud.size = Vector2(1440, 900)
	check(hud.notice_origin(start, stack) == start, "Roomy windows keep notices below the transmission")
	hud.size = original_size
	hud.ammo_bar.update_geometry()


func run() -> void:
	OfflineAuthority.discard_save()
	OfflineOwnership.remove_lock()
	var label := OS.get_environment("DORBIT_CAPTURE_LABEL")
	var client := make_offline("FirstFlight")
	await check_bay_warmup(client)
	if failures:
		finish()
		return
	var layout := client.hud.layout
	layout.save_path = "user://first-flight-test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(layout.save_path))
	layout.entries.clear()
	client.main_menu.start_button.pressed.emit()
	check(await wait_until(func(): return not client.preflight and client.story_state() == Story.empty()), "The new pilot launches on the first Operations step")
	await check_departure(client)
	await settle(1.0)
	# The launch view shows the rendezvous gate off to one side, not behind the reticle.
	for pixels in [Vector2i(1440, 900), Vector2i(1920, 1080), Vector2i(960, 600)]:
		var clearance := launch_gate_clearance(client, pixels)
		check(clearance >= LAUNCH_GATE_MARGIN, "At %dx%d the launch view shows the rendezvous gate clear of the reticle (%.0f px)" % [pixels.x, pixels.y, clearance])
	if not label.is_empty():
		for pixels in [Vector2i(1920, 1080), Vector2i(1920, 870)]:
			await resize(client, pixels)
			await capture(client, "first-flight-%s-%dx%d" % [label, pixels.x, pixels.y])
		var server := client.session.local_authority.server
		var ship: Pilot = server.session.ships[server.session.ships.keys()[0]]
		ship.position = Story.site_position(Story.STEPS[0])
		await wait_until(func(): return int(client.story_state().get("step", 0)) == 1)
		await settle(1.0)
		await capture(client, "first-flight-%s-survey-run-1920x870" % label)
		await at_step(client, Story.index("ring_scan"))
		await settle(1.0)
		await capture(client, "first-flight-%s-ring-scan-1920x870" % label)
		for id: String in ["first_contact", "heavier_resistance"]:
			await at_step(client, Story.index(id))
			await settle(1.0)
			await capture(client, "first-flight-%s-%s-1920x870" % [label, id.replace("_", "-")])
		finish()
		return
	var hud := client.hud
	var navigation := hud.navigation
	for id: String in ["radar", "guidance", "station", "target", "controls"]:
		check(not layout.shown(id), "The first flight hides the %s panel" % id)
	for id: String in ["objectives", "ship", "speed", "context", "ammo", "reticle", "tutorial"]:
		check(layout.shown(id), "The first flight keeps the %s panel" % id)
	check(not await panel_drawn(client, "target"), "No target card is drawn before First Contact")
	check(client.toast == "Launched at Outpost 01." and client.story_sites.tips == Story.CONTROLS["comms_check"], "The launch notice leaves steering to the Controls pop-up")
	check(not hud.show_toast(), "The briefing takes precedence over a redundant launch confirmation")
	check(hud.defer_controls() and hud.context_width() == hud.objectives_rect().size.x, "The opening briefing shares the Operations column and defers the controls card")
	check_small_arrival(client)
	var briefing_left := client.story_sites.comm_time
	client.story_sites.comm_time = 0.0
	check(not hud.defer_controls(), "Controls appear after the briefing")
	hud.combat_remaining = 3.0
	check(await panel_drawn(client, "tutorial") and hud.tutorial_rect().size.y == 38,
		"Combat keeps all three opening bindings in a single row")
	var row_width := hud.flight_hint_width
	hud.flight_hint_width = 281
	check(not hud.fold_flight_tips(), "Long bindings retain full movement instructions")
	hud.flight_hint_width = row_width
	hud.combat_remaining = 0.0
	client.story_sites.comm_time = briefing_left
	client.notify("Cargo full")
	check(hud.show_toast(), "An actionable message still appears during the briefing")
	check(hud.focus_rendezvous(Story.site(client.story_state(), client.map_id)), "Comms Check clears the gate and station labels near spawn")
	check(client.player.model.get_node_or_null("HullFill") is OmniLight3D, "The local hull carries the chase-view fill")
	check(client.player.arm.position.x < Pilot.ARM_POSITION.x and client.player.arm.position.y > 3, "The chase camera looks past the pier at launch")
	hud.objective_age = 0.25
	client.settings.reduce_motion = true
	check(hud.objective_reveal() == 1.0, "Reduced motion presents the objective immediately")
	client.settings.reduce_motion = false
	check(hud.objective_reveal() > 0.0 and hud.objective_reveal() < 1.0, "Normal motion eases the objective into place")
	check(Story.hint(Story.current(client.story_state())).contains(GameSettings.binding_text("steer")), "The Operations card also teaches steering")
	# The quickslot bar keeps only what the first steps use, packed and centred.
	var bar := hud.ammo_bar
	var starter_bar: Array[String] = ["ammo:x1", "ammo:r-310", "rocket:single"]
	check(await bar_slots(client) == starter_bar, "The first flight's quickslot bar shows only Pulse I, Kite I and rocket fire")
	check(bar_packed(client), "The shorter quickslot bar stays centred without gaps")
	check(bar.config.slots == Quickslots.DEFAULT_SLOTS and layout.entries.is_empty(), "The shorter bar changes no quickslot assignment or layout entry")
	bar.begin_editing()
	check(await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "Quickslot editing (+) shows every slot")
	bar.close_picker()
	layout.set_editing(true)
	check(await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "The HUD editor shows the whole quickslot bar")
	layout.set_editing(false)
	# A hidden slot's key cannot select ammunition the ship does not carry.
	await press_quickslot(client, 2)
	check(client.player.ammo_type == "x1" and client.toast == "No Pulse II ammunition.", "A hidden empty ammunition key keeps Pulse I selected and names the empty ammo")
	check(await bar_slots(client) == starter_bar, "A hidden slot's key does not reveal its tile")
	await press_quickslot(client, 9)
	check(await bar_slots(client) == starter_bar, "A hidden unload key does nothing")
	# Ammunition granted by the server joins the bar, in slot order.
	var server := client.session.local_authority.server
	var ship: Pilot = server.session.ships[server.session.ships.keys()[0]]
	ship.ammo["x2"] = 100
	check(await wait_until(func(): return int(client.player.ammo.get("x2", 0)) == 100), "The client receives x2 ammunition from the offline server")
	check(await bar_slots(client) == ["ammo:x1", "ammo:x2", "ammo:r-310", "rocket:single"] and bar_packed(client), "Ammunition the pilot holds joins the bar")
	ship.ammo["x2"] = 0
	check(await wait_until(func(): return int(client.player.ammo.get("x2", 0)) == 0), "The client receives the empty x2 count")
	# Loading the last launcher rounds keeps the launcher tile where Fire was.
	var rockets := client.player.rockets
	var saved := [rockets.capacity, rockets.loaded, int(client.player.ammo["eco-10"])]
	rockets.capacity = 3
	client.player.ammo["eco-10"] = 3
	rockets.loaded = 0
	var load_point := tile_point(client, "rocket:launcher")
	var ammo_point := tile_point(client, "ammo:eco-10")
	rockets.loaded = 3
	check(load_point.x > 0 and tile_point(client, "rocket:launcher") == load_point and tile_point(client, "ammo:eco-10") == ammo_point, "Loading every launcher round keeps Load and Fire on one spot")
	rockets.capacity = saved[0]
	rockets.loaded = saved[1]
	client.player.ammo["eco-10"] = saved[2]
	# Customizing the quickslots keeps the whole bar until Reset slots.
	bar.config.save_path = "user://first-flight-quickslots.cfg"
	bar.config.assign(9, "ammo:x3")
	check(await bar_slots(client) == bar.config.slots and bar.config.slots[9] == "ammo:x3", "A changed assignment shows every slot")
	bar.config.assign(9, "")
	check(await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "Clearing a changed slot back to the defaults keeps every slot")
	bar.config.load_from()
	check(bar.config.customized and await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "The customization survives a reload")
	bar.config.reset_slots()
	check(await bar_slots(client) == starter_bar, "Reset slots returns to the first-flight bar")
	bar.begin_editing()
	bar.toggle_orientation()
	check((await bar_slots(client)).size() == Quickslots.DEFAULT_SLOTS.size(), "A vertical bar shows every slot")
	bar.toggle_orientation()
	bar.close_picker()
	check(layout.entries.has("ammo") and await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "Turning the bar back horizontal keeps every slot")
	bar.config.reset_slots()
	check(await bar_slots(client) == starter_bar and bar_packed(client), "Reset slots after an orientation change returns to the first-flight bar")
	layout.entries.clear()
	layout.load_layout()
	check(layout.entries.has("ammo") and await bar_slots(client) == starter_bar, "The orientation placement reloads without hiding the first-flight bar")
	layout.entries.clear()
	layout.save_layout()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(bar.config.save_path))
	# Locking a target before First Contact shows the card for that lock.
	var alien: Alien = null
	for candidate: Alien in client.aliens.values():
		if candidate.alive:
			alien = candidate
			break
	check(alien != null, "The first flight has an alien to lock")
	if alien != null:
		client.select_target(alien)
		check(not layout.shown("target") and await panel_drawn(client, "target"), "Locking a target early shows the target card")
		client.select_target(null)
		check(not await panel_drawn(client, "target"), "Clearing the early lock hides the target card again")
	check(not navigation.range_less.visible and not navigation.map_button.visible, "Hidden radar buttons cannot be clicked")
	check(is_equal_approx(hud.tutorial_rect().position.y, FlightHud.TOP_MARGIN), "Controls tips move up into the free top centre")
	check(layout.entries.is_empty(), "Tutorial reveals are not written to the saved layout")
	navigation.open_overview()
	await settle()
	var rendezvous := navigation.contact_buttons.get("story_comms_check") as Button
	check(rendezvous != null and rendezvous.is_visible_in_tree(), "The local map lists the rendezvous")
	if rendezvous != null:
		var font := rendezvous.get_theme_font("font")
		var width := font.get_string_size(rendezvous.text, HORIZONTAL_ALIGNMENT_LEFT, -1, rendezvous.get_theme_font_size("font_size")).x
		var padding := rendezvous.get_theme_stylebox("normal").get_minimum_size().x
		check(rendezvous.text.contains("Rendezvous") and rendezvous.text.ends_with(" m") and width + padding <= rendezvous.size.x, "The rendezvous name and distance fit inside the map contact button")
	navigation.close_overview()
	# Complete the first step for real: the server sees the ship at the rendezvous.
	ship.position = Story.site_position(Story.STEPS[0])
	check(await wait_until(func(): return int(client.story_state().get("step", 0)) == 1), "Reaching the rendezvous advances the offline story")
	# Leave the rendezvous, so returning to the first step does not complete it again.
	ship.position = Sector.STATION_POSITION + Vector3(0, 0, 60)
	await settle(0.3)
	check(layout.shown("radar") and layout.shown("guidance") and layout.shown("controls") and not layout.shown("station") and not layout.shown("target"), "Survey Run brings back the radar, destination card and control hints")
	check(not hud.focus_rendezvous(Story.site(client.story_state(), client.map_id)), "Survey Run restores navigation markers at the outpost")
	check(client.session.launch_notice().contains(GameSettings.binding_text("steer")), "Without a steering pop-up the launch notice teaches steering")
	check(navigation.map_button.visible, "The revealed radar's buttons work again")
	check(hud.tutorial_rect().position.y > navigation.guidance_rect().end.y, "Controls tips return below the destination card")
	# An idle repair robot away from the outpost waits for the station shortcuts.
	var player := client.player
	var away := Sector.STATION_POSITION + Vector3(0, 0, Sector.REPAIR_RADIUS + 300)
	ship.position = away
	check(await wait_until(func(): return player.global_position.distance_to(Sector.STATION_POSITION) > Sector.REPAIR_RADIUS), "The client ship follows the server beyond the repair radius")
	# Stage repairs on the authority. A snapshot between the two draw frames
	# would otherwise overwrite a client-only repair flag on slower renderers.
	ship.repair_seconds = 30.0
	ship.hull = ship.max_hull * 0.5
	ship.time_since_hit = 10.0
	ship.time_since_attack = 10.0
	ship.repair_requested = true
	check(await wait_until(func(): return player.robot_repairing), "The client receives the running repair")
	check(await station_drawn(client), "A working repair robot reports its status before Beacon Parts")
	ship.repair_requested = false
	check(await wait_until(func(): return not player.robot_repairing), "The client receives the stopped repair")
	check(not await station_drawn(client), "An idle repair robot keeps the station panel hidden before Beacon Parts")
	ship.repair_seconds = 0.0
	ship.hull = ship.max_hull
	ship.position = Sector.STATION_POSITION + Vector3(0, 0, 60)
	# Opening the editor before StorySites refreshes still ticks the new lesson.
	client.story_sites.set_process(false)
	await at_step(client, Story.index("ring_scan"), false)
	check(client.story_sites.seen_step != Story.index("ring_scan"), "The editor opens before StorySites refreshes its rows")
	var early := Story.CONTROLS["ring_scan"].find_custom(func(tip: Array) -> bool: return tip[0] == [HudLayout.ACTION])
	layout.set_editing(true)
	check(client.story_sites.tips == Story.CONTROLS["ring_scan"] and client.story_sites.tips_used[early], "Opening the editor as Ring Scan arrives ticks its row")
	layout.set_editing(false)
	client.story_sites.set_process(true)
	await at_step(client, Story.index("survey_run"))
	await at_step(client, Story.index("ring_scan"))
	check(client.story_sites.tips == Story.CONTROLS["ring_scan"] and Story.CONTROLS["ring_scan"].any(func(row: Array) -> bool: return row[0] == [HudLayout.ACTION]), "Ring Scan's controls pop-up teaches the HUD editor")
	check(Story.hint(Story.current(client.story_state())).contains(GameSettings.binding_text(HudLayout.ACTION)), "The Ring Scan hint names the HUD editor chord")
	var row := Story.CONTROLS["ring_scan"].find_custom(func(tip: Array) -> bool: return tip[0] == [HudLayout.ACTION])
	check(not client.story_sites.tips_used[row], "The HUD editor row starts unticked")
	layout.set_editing(true)
	check(layout.editing and client.story_sites.tips_used[row], "Opening the HUD editor ticks its row")
	layout.set_editing(false)
	await at_step(client, Story.index("first_contact") - 1)
	check(not layout.shown("target") and await bar_slots(client) == starter_bar, "The target card and unused quickslots stay hidden before First Contact")
	await at_step(client, Story.index("first_contact"))
	check(layout.shown("target") and await panel_drawn(client, "target"), "First Contact brings back the target card")
	check(hud.duplicate_hint("fire") and hud.duplicate_hint("cycle_target") and not hud.duplicate_hint("boost"),
		"The footer leaves lock and fire to the live lesson and keeps unrelated actions")
	layout.entries["tutorial"] = {"visible": false}
	check(not hud.duplicate_hint("fire"), "Hiding the lesson restores its footer bindings")
	layout.entries.erase("tutorial")
	layout.entries["controls"] = {"visible": true}
	check(not hud.duplicate_hint("fire") and not hud.duplicate_hint("cycle_target"), "A requested footer keeps its entire binding list")
	layout.entries.erase("controls")
	hud.combat_remaining = 3.0
	check(not hud.fold_flight_tips(), "Combat keeps the full targeting and fire instructions")
	hud.combat_remaining = 0.0
	check(await bar_slots(client) == starter_bar, "Unused quickslots stay hidden during First Contact")
	await at_step(client, Story.index("heavier_resistance"))
	check(await bar_slots(client) == Quickslots.DEFAULT_SLOTS and bar_packed(client), "Heavier Resistance brings back the whole quickslot bar")
	var original_scale := client.settings.hud_scale
	client.settings.hud_scale = 1.15
	await resize(client, Vector2i(1920, 1080))
	hud.combat_remaining = 3.0
	check(await panel_drawn(client, "tutorial") and hud.tip_keys.size() == 3,
		"Combat keeps all three Heavier Resistance bindings visible")
	var lesson := hud.tutorial_rect()
	check(lesson.position.y > navigation.radar_rect().end.y and lesson.end.x == navigation.radar_rect().end.x,
		"The combat lesson uses the space under the radar")
	var warning := Rect2((hud.size * Vector2(0.5, 0.22) - Vector2(74, 14) * hud.contact_scale).round(), Vector2(148, 28) * hud.contact_scale)
	check(not lesson.intersects(warning) and navigation.guidance_rect().end.y < warning.position.y,
		"The combat lesson leaves the defense warning clear with Destination visible")
	check(not hud.radar_tutorial_rect().has_area(), "A reserved card in the same space prevents side placement")
	var mission := hud.objectives_rect()
	var radio := layout.rect_for("context")
	var prompt := hud.target_rect()
	check(mission.size.y == FlightHud.MISSION_HEADER and mission.end.y < radio.position.y and mission.size.x == radio.size.x,
		"One mission header precedes the transmission in the same column")
	check(mission.end.x < navigation.guidance_rect().position.x and not warning.intersects(radio),
		"The entire mission column clears guidance and the defense warning")
	hud.combat_remaining = 0.0
	check(await panel_drawn(client, "tutorial") and hud.tutorial_rect() == lesson,
		"Recovery keeps all three controls under the radar and the warning in view")
	check(hud.objectives_rect() == mission and layout.rect_for("context") == radio and hud.target_rect() == prompt,
		"Disengagement leaves the order, transmission and idle lock prompt in place")
	var remaining := client.story_sites.comm_time
	client.story_sites.comm_time = 0.0
	check(hud.objectives_rect().position == mission.position and hud.mission_hint.contains("shields") and hud.mission_hint != hud.story_hint,
		"The order stays anchored after the transmission, with tactical advice beside the rocket lesson")
	layout.entries["tutorial"] = {"visible": false}
	check(hud.objectives_rect().size.y > mission.size.y and hud.mission_hint == hud.story_hint,
		"Hiding the lesson restores the full bound instructions")
	layout.entries.erase("tutorial")
	client.story_sites.comm_time = remaining
	client.settings.hud_scale = original_scale
	await at_step(client, Story.index("beacon_parts") - 1)
	check(not layout.shown("station"), "Station shortcuts stay hidden before Beacon Parts")
	await at_step(client, Story.index("beacon_parts"))
	check(layout.shown("station"), "Beacon Parts brings back the station shortcuts")
	await at_step(client, Story.STEPS.size())
	for id: String in ["radar", "guidance", "station", "target", "controls"]:
		check(layout.shown(id), "A finished story shows the %s panel" % id)
	check(await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "A finished story shows every quickslot")
	# Explicit editor choices outrank the tutorial in both directions.
	await at_step(client, 0)
	layout.set_editing(true)
	layout.reopen("radar")
	layout.reopen("target")
	layout.close_item("ship")
	layout.store_rect("ammo", layout.rect_for("ammo"))
	layout.set_editing(false)
	check(layout.shown("radar") and layout.shown("target") and not layout.shown("guidance") and not layout.shown("ship"), "Panels shown or hidden in the editor keep that choice on the first step")
	check(await bar_slots(client) == Quickslots.DEFAULT_SLOTS, "A quickslot bar placed in the editor shows every slot")
	layout.close_item("target")
	if alien != null and is_instance_valid(alien):
		client.select_target(alien)
		check(not await panel_drawn(client, "target"), "A target card hidden in the editor stays hidden for an early lock")
		client.select_target(null)
	layout.reopen("target")
	layout.entries.clear()
	layout.load_layout()
	check(layout.shown("radar") and layout.shown("target") and not layout.shown("ship"), "Editor choices survive a reload")
	layout.reset_layout()
	check(not layout.shown("radar") and not layout.shown("target") and not layout.shown("controls") and layout.shown("ship"), "Reset restores the tutorial defaults")
	check(await bar_slots(client) == starter_bar, "Reset restores the first-flight quickslot bar")
	# A saved layout from an earlier build keeps every moved panel where it was.
	var config := ConfigFile.new()
	config.set_value("guidance", "visible", true)
	config.set_value("guidance", "position", Vector2(0.2, 0.3))
	config.set_value("guidance", "scale", 1.0)
	config.set_value("station", "visible", false)
	config.save(layout.save_path)
	layout.load_layout()
	check(layout.shown("guidance") and not layout.shown("station") and not layout.shown("radar"), "Saved panel entries keep their state; untouched panels follow the tutorial")
	# Without a synchronized inventory there is no step to wait for.
	layout.entries.clear()
	client.session.combat.inventory.erase("story")
	check(client.story_state() == Story.empty() and not layout.shown("radar"), "Pilots without saved progress start on the first step")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(layout.save_path))
	finish()


func finish() -> void:
	print("First flight: %d passed, %d failed" % [checks - failures, failures])
	for world in worlds:
		world.queue_free()
	await settle(0.2)
	OfflineAuthority.discard_save()
	OfflineOwnership.remove_lock()
	quit(0 if failures == 0 else 1)
