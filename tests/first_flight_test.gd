extends "res://tests/network_test.gd"
## A new offline pilot's first flight: the radar, destination card and station
## shortcuts wait for the Operations steps that use them, the HUD editor lesson
## arrives with the scan hold, and saved layouts and later pilots are unaffected.
## Run rendered to save first-flight captures in build/validation.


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


func wait_until(condition: Callable, seconds: float = 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await physics_frame
	return condition.call()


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


## Whether the station panel was drawn this frame, as its caption-avoidance rect.
func station_drawn(client: Sector) -> bool:
	client.hud.queue_redraw()
	await process_frame
	await process_frame
	return client.hud.marker_labels.has(client.hud.layout.rect_for("station"))


func run() -> void:
	OfflineAuthority.discard_save()
	OfflineOwnership.remove_lock()
	var label := OS.get_environment("DORBIT_CAPTURE_LABEL")
	var client := make_offline("FirstFlight")
	check(await wait_until(docked.bind(client)), "A new offline pilot docks at the outpost")
	if failures:
		finish()
		return
	var layout := client.hud.layout
	layout.save_path = "user://first-flight-test.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(layout.save_path))
	layout.entries.clear()
	client.session.launch()
	check(await wait_until(func(): return not client.preflight and client.story_state() == Story.empty()), "The new pilot launches on the first Operations step")
	await settle(1.0)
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
		finish()
		return
	var hud := client.hud
	var navigation := hud.navigation
	for id: String in ["radar", "guidance", "station"]:
		check(not layout.shown(id), "The first flight hides the %s panel" % id)
	for id: String in ["objectives", "ship", "target", "speed", "controls", "context", "ammo", "reticle"]:
		check(layout.shown(id), "The first flight keeps the %s panel" % id)
	check(not navigation.range_less.visible and not navigation.map_button.visible, "Hidden radar buttons cannot be clicked")
	check(is_equal_approx(hud.tutorial_rect().position.y, FlightHud.TOP_MARGIN), "Controls tips move up into the free top centre")
	check(layout.entries.is_empty(), "Tutorial reveals are not written to the saved layout")
	# Complete the first step for real: the server sees the ship at the rendezvous.
	var server := client.session.local_authority.server
	var ship: Pilot = server.session.ships[server.session.ships.keys()[0]]
	ship.position = Story.site_position(Story.STEPS[0])
	check(await wait_until(func(): return int(client.story_state().get("step", 0)) == 1), "Reaching the rendezvous advances the offline story")
	# Leave the rendezvous, so returning to the first step does not complete it again.
	ship.position = Sector.STATION_POSITION + Vector3(0, 0, 60)
	await settle(0.3)
	check(layout.shown("radar") and layout.shown("guidance") and not layout.shown("station"), "Survey Run brings back the radar and destination card")
	check(navigation.map_button.visible, "The revealed radar's buttons work again")
	check(hud.tutorial_rect().position.y > navigation.guidance_rect().end.y, "Controls tips return below the destination card")
	# An idle repair robot away from the outpost waits for the station shortcuts.
	var player := client.player
	var away := Sector.STATION_POSITION + Vector3(0, 0, Sector.REPAIR_RADIUS + 300)
	ship.position = away
	check(await wait_until(func(): return player.global_position.distance_to(Sector.STATION_POSITION) > Sector.REPAIR_RADIUS), "The client ship follows the server beyond the repair radius")
	player.repair_seconds = 30.0
	player.robot_repairing = true
	check(await station_drawn(client), "A working repair robot reports its status before Beacon Parts")
	player.robot_repairing = false
	check(not await station_drawn(client), "An idle repair robot keeps the station panel hidden before Beacon Parts")
	player.repair_seconds = 0.0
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
	await at_step(client, Story.index("beacon_parts") - 1)
	check(not layout.shown("station"), "Station shortcuts stay hidden before Beacon Parts")
	await at_step(client, Story.index("beacon_parts"))
	check(layout.shown("station"), "Beacon Parts brings back the station shortcuts")
	await at_step(client, Story.STEPS.size())
	for id: String in ["radar", "guidance", "station"]:
		check(layout.shown(id), "A finished story shows the %s panel" % id)
	# Explicit editor choices outrank the tutorial in both directions.
	await at_step(client, 0)
	layout.set_editing(true)
	layout.reopen("radar")
	layout.close_item("target")
	layout.set_editing(false)
	check(layout.shown("radar") and not layout.shown("guidance") and not layout.shown("target"), "Panels shown or hidden in the editor keep that choice on the first step")
	layout.entries.clear()
	layout.load_layout()
	check(layout.shown("radar") and not layout.shown("target"), "Editor choices survive a reload")
	layout.reset_layout()
	check(not layout.shown("radar") and layout.shown("target"), "Reset restores the tutorial defaults")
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
