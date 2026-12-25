extends "res://tests/encounter_test.gd"
## Flight HUD caches: shared contacts, fitted text sizes and binding labels.


func run() -> void:
	sector = preload("res://scenes/sector.tscn").instantiate()
	sector.client_only = false
	root.add_child(sector)
	# Freeze simulation so only explicit changes alter the contact list.
	sector.set_physics_process(false)
	sector.settings.configure_input()
	await sync_physics()
	var navigation := sector.hud.navigation
	var alien: Alien = sector.aliens[1]
	navigation.contacts()
	var builds := navigation.contact_builds
	var shared := navigation.contacts()
	for frame in range(10):
		await process_frame
	navigation.sync_waypoint()
	navigation.destination()
	check(navigation.contact_builds == builds, "Steady frames, radar, guidance and waypoint checks reuse one contact list")
	check(is_same(navigation.contacts(), shared), "Every caller receives the same shared contact list")
	var key := "alien%d" % alien.alien_id
	alien.position += Vector3(40, 0, 0)
	var moved: Array = navigation.contacts().filter(func(contact: Dictionary): return contact["key"] == key)
	check(moved.size() == 1 and moved[0]["position"] == alien.position and navigation.contact_builds == builds, "Moving contacts update their cached position without a rebuild")
	alien.alive = false
	check(not navigation.has_contact(key) and navigation.contact_builds == builds + 1, "A contact leaving rebuilds the list once")
	navigation.contacts()
	check(navigation.contact_builds == builds + 1, "The rebuilt list is shared again")
	alien.alive = true
	check(navigation.has_contact(key) and navigation.contact_builds == builds + 2, "A contact entering rebuilds the list once")
	sector.select_target(alien)
	navigation.sync_waypoint()
	check(navigation.destination()["ship"] == alien and navigation.contact_builds == builds + 2, "Target selection guides to the cached contact")
	sector.player.position = SectorMaps.origin(sector.map_id) + Vector3(0, Sector.MAP_RADIUS + 20, 0)
	var safe := navigation.destination()
	check(safe["key"] == "safe" and safe["position"].distance_to(SectorMaps.origin(sector.map_id)) < Sector.MAP_RADIUS, "Radiation guidance still points to safe space")
	sector.player.position = Sector.SPAWN_POSITION
	check_friend_labels(navigation)

	var long_text := "DESTINATION / A VERY LONG CONTACT NAME THAT DOES NOT FIT"
	var fitted := FlightHud.fit_pixels(long_text, 18, 120)
	check(fitted < 18 and fitted >= 12 and FlightHud.fit_pixels(long_text, 18, 120) == fitted, "Long text shrinks and its fitted size is reused")
	check(FlightHud.fit_pixels(long_text, 18, 4000) == 18, "A wider bound measures the text again")
	check(FlightHud.fit_pixels("FIT", 16, 186) == 16, "Short text keeps its requested size")

	var revision := GameSettings.binding_revision
	sector.hud.refresh_control_hints(16)
	check(sector.hud.control_hints[2][0] == GameSettings.binding_text("fire"), "Control hints use the cached fire label")
	var original := GameSettings.binding_text("fire")
	sector.auto_fire = false
	sector.select_target(alien)
	check(sector.hud.fire_feedback().contains(original) and GameSettings.binding_text("fire") == original, "Cached binding labels match the installed key")
	sector.settings.rebind("fire", KEY_G)
	check(GameSettings.binding_revision > revision, "Rebinding advances the binding revision")
	check(GameSettings.binding_text("fire") == "G" and sector.hud.fire_feedback().contains("G"), "Rebinding refreshes cached labels and HUD phrases")
	var forward := GameSettings.binding_text("forward")
	sector.settings.rebind("fire", KEY_W)
	check(GameSettings.binding_text("fire") == "W" and GameSettings.binding_text("forward") == "G" and forward == "W", "Swapped bindings refresh both labels")
	sector.hud.refresh_control_hints(16)
	check(sector.hud.control_hints.any(func(hint: Array): return hint[0] == "W" and hint[2] == "Fire"), "Control hints rebuild after a rebind")
	sector.settings.reset_controls()
	check(GameSettings.binding_text("fire") == original and GameSettings.binding_text("forward") == "W", "Restoring defaults refreshes cached labels")
	check_return_gate(navigation)
	check_final_call(navigation)
	sector.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)


func check_friend_labels(navigation: FlightNavigation) -> void:
	var session := sector.session
	var was_active := session.active
	session.active = true
	var first := 1733335337
	var second := 1733205337
	var newcomer := 1733065337
	session.ships[first] = Pilot.new()
	session.ships[second] = Pilot.new()
	navigation.choose_contact("friend%d" % second)
	var label := navigation.friend_label(second)
	check(label == "FRIEND 02" and navigation.friend_label(first) == "FRIEND 01", "Similar ten-digit peers have distinct compact markers")
	check(navigation.destination()["name"] == label and navigation.destination()["ship"] == session.ships[second], "The waypoint shares the marker label and retains the selected ship")
	session.ships[first].free()
	session.ships.erase(first)
	session.ships[newcomer] = Pilot.new()
	check(navigation.friend_label(newcomer) == "FRIEND 01" and navigation.destination()["name"] == label, "A new peer reuses the vacant slot without renumbering the remaining pilot")
	for id in [second, newcomer]:
		session.ships[id].free()
		session.ships.erase(id)
	session.active = was_active
	navigation.sync_waypoint()


func check_return_gate(navigation: FlightNavigation) -> void:
	sector.player.map_id = 1
	sector.activate_map(1)
	sector.player.position = SectorMaps.origin(1)
	sector.objective_stage = 1
	navigation.sync_waypoint()
	var gate := navigation.destination()
	check(gate.key == "gate0" and navigation.fold_guidance(gate), "A default return gate does not interrupt the hunt")
	sector.session.active = true
	check(not navigation.fold_guidance(gate), "Session contracts may need the return gate")
	sector.session.active = false
	sector.hud.layout.editing = true
	check(not navigation.fold_guidance(gate), "The layout editor keeps the course card visible")
	sector.hud.layout.editing = false
	sector.player.position = gate.position
	check(not navigation.fold_guidance(gate), "Jump instructions remain available at the gate")
	sector.player.position = SectorMaps.origin(1)
	sector.autopilot.enabled = true
	check(not navigation.fold_guidance(gate), "Autopilot keeps its course visible")
	sector.autopilot.cancel()
	sector.objective_stage = 3
	check(not navigation.fold_guidance(gate), "Returning for repairs keeps the way home")
	sector.objective_stage = 1
	navigation.choose_contact(gate.key)
	check(not navigation.fold_guidance(gate), "Explicitly choosing the same gate restores turn commands")
	sector.select_target(sector.alien)
	navigation.sync_waypoint()
	sector.select_target(null)
	navigation.sync_waypoint()
	check(navigation.fold_guidance(navigation.destination()), "Losing a target restores the automatic gate")
	sector.player.position += Vector3.UP * (Sector.MAP_RADIUS + 20)
	check(not navigation.fold_guidance(navigation.destination()), "Radiation guidance overrides a hunt")


func check_final_call(navigation: FlightNavigation) -> void:
	var inventory := sector.session.combat.inventory
	inventory.story = {"step": Story.index("open_channel"), "progress": 0}
	inventory.side_quests = SideQuests.EMPTY.duplicate(true)
	inventory.side_quests.tracked = SideQuests.RESCUE
	sector.session.active = true
	sector.player.map_id = SectorMaps.LAST_LIGHT
	sector.activate_map(sector.player.map_id)
	var site := sector.story_site()
	var center := Story.site_position(site)
	sector.player.position = center
	navigation.sync_waypoint()
	var gate := navigation.destination()
	check(gate.key == "gate3" and navigation.guiding_call(gate), "The side route stays on the radar while choosing a channel")
	navigation.manual_waypoint = true
	check(not navigation.guiding_call(gate), "An explicit gate selection keeps its own compass")
	navigation.manual_waypoint = false
	sector.story_sites.scan_seconds = 2.0
	check(navigation.fold_guidance(gate), "Automatic gate guidance does not interrupt the final call")
	inventory.side_quests.tracked = -1
	navigation.sync_waypoint()
	var call := navigation.destination()
	check(call.key == "story_open_channel" and navigation.fold_guidance(call), "The call also silences its own approach instructions")
	sector.story_sites.scan_seconds = 0.0
	for route: Dictionary in [gate, call]:
		for distance in [0.0, site.radius]:
			sector.player.position = center + Vector3.RIGHT * distance
			check(not navigation.fold_guidance(route) and navigation.guiding_call(route), "An interrupted call prompts for a facing, not thrust")
		sector.player.position += Vector3.RIGHT
		check(not navigation.fold_guidance(route) and not navigation.guiding_call(route), "Leaving the field restores the approach compass")
	sector.session.active = false
