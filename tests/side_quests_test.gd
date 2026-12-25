extends "res://tests/hunting_contracts_test.gd"
## Authenticated station transactions, deterministic flight poses and restart data.
const Q := preload("res://scripts/side_quests.gd")


func capture(client: Sector, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var viewport := client.get_viewport()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await settle(0.65)
	await RenderingServer.frame_post_draw
	var directory := "res://build/validation/side"
	DirAccess.make_dir_recursive_absolute(directory)
	check(viewport.get_texture().get_image().save_jpg(directory.path_join(label + ".jpg"), 0.96) == OK, label)


func run() -> void:
	var blank := Q.EMPTY.duplicate(true)
	var full := {"equipment": Equipment.starter(), "credits": PilotStore.MAX_CREDITS}
	full.equipment.side_quests = Q.EMPTY.duplicate(true)
	full.equipment.side_quests.steps[0] = 2
	check(not Q.transact(full, "0", "1", "").is_empty() and full.equipment.side_quests.endings[0] == 0, "A full wallet preserves the choice")
	check(Q.valid(blank) and Q.LENGTH == [2, Q.RINGS.size(), Q.CHORD.size()], "Quest lengths match the flight courses")
	for bad in [{"tracked": 3}, {"steps": [3, 0, 0]}, {"endings": [2, 0, 0]}, {"steps": [0.5, 0, 0]}, {"endings": []}]:
		var broken := blank.duplicate(true)
		broken.merge(bad, true)
		check(not Q.valid(broken), "Reject inconsistent quest progress")
	var server := make_sector("SideServer", true, CONTRACT_PORT)
	var client := make_sector("FirstPilot")
	var partner := make_sector("OtherPilot")
	await connect_pilot(client, 0)
	await connect_pilot(partner, 1)
	if not client.session.active or not partner.session.active:
		finish()
		return
	var session := server.session
	var id := client.multiplayer.get_unique_id()
	var ship := session.ships[id]
	var store := session.store
	var combat := client.session.combat
	var board := client.hud.quests.side
	var nav := client.hud.navigation
	client.get_viewport().size = Vector2i(960, 600)
	station(server, client)
	await action(server, client, "accept", "scout")
	client.main_menu.select_page("quests")
	board.tab.pressed.emit()
	await settle()
	check(board.action.is_visible_in_tree() and not board.action.disabled, "Available in Quests")
	await capture(client, "board")
	board.action.pressed.emit()
	await station_settled(client)
	check(board.state().tracked == 0 and client.active_contracts.has("scout"), "Board tracks a side quest alongside a hunt")
	check(nav.has_contact("side0_0_0") and not partner.hud.navigation.has_contact("side0_0_0"), "Private waypoint")
	client.autopilot.collect_obstacles()
	check(client.autopilot.segment_clear(Q.TRANSPONDER, Q.LIFEBOAT), "A clear path connects the rescue signals")
	combat.request_station("side_quest", "0", "2")
	await station_settled(client)
	check(client.credits == 0 and board.state().endings[0] == 0, "Early payout refused")
	ship.position = Q.TRANSPONDER
	Q.tick(session, id, 1.1)
	ship.position = Q.LIFEBOAT
	Q.tick(session, id, 3.8)
	ship.velocity = Vector3.RIGHT * 12
	Q.tick(session, id, 0.5)
	ship.velocity = Vector3.ZERO
	Q.tick(session, id, 1)
	check(store.pilots.pilot0.equipment.side_quests.steps[0] == 1, "Overspeed breaks the rescue seal")
	station(server, client)
	combat.request_station("side_quest", "0", "pause")
	await station_settled(client)
	ship.position = Q.LIFEBOAT
	Q.tick(session, id, 6)
	check(board.state().tracked == -1 and board.state().steps[0] == 1, "Pausing saves progress and stops flight triggers")
	station(server, client)
	combat.request_station("side_quest", "0", "track")
	await station_settled(client)
	ship.position = Q.LIFEBOAT
	Q.tick(session, id, 1)
	Q.tick(session, id, 3.1)
	await wait_until(func(): return board.state().steps[0] == 2, 5, "Rescue received")
	station(server, client)
	client.hud.quests.update_contract_panel()
	board.choices[1].pressed.emit()
	check(not combat.station_pending and board.armed == 2, "A decision needs confirmation")
	await capture(client, "decision")
	board.choices[1].pressed.emit()
	await station_settled(client)
	check(client.credits == 3000 and Research.state(combat.inventory).points == 2, "Alternative payment")
	combat.request_station("side_quest", "0", "1")
	await station_settled(client)
	check(client.credits == 3000 and board.state().endings[0] == 2, "A fresh request cannot change a choice or double pay")
	combat.request_station("side_quest", "1", "track")
	await station_settled(client)
	check(nav.suggested_waypoint(client.story_state()) == "gate1", "Suggest the correct outgoing gate")
	ship.map_id = 1
	var center: Vector3 = SectorMaps.origin(1) + Q.RINGS[0]
	var normal := Q.ring_normal(0)
	client.player.map_id = 1
	client.activate_map(1)
	client.autopilot.collect_obstacles()
	check(not Q.crossing(0, center - normal + Vector3.UP * 100, center + normal + Vector3.UP * 100), "A pass outside the hoop does not count")
	if DisplayServer.get_name() != "headless":
		client.hud.quests.hide()
		client.main_menu.hide()
		client.preflight = false
		client.set_paused(false)
		client.player.position = center - normal * 135
		client.player.look_at(center)
		client.player.sim_rotation = client.player.rotation
		await capture(client, "rings")
	ship.position = center - normal
	ship.velocity = normal * 35
	Q.tick(session, id, 0.04)
	ship.position = center + normal
	Q.tick(session, id, 0.04)
	check(store.pilots.pilot0.equipment.side_quests.steps[1] == 0, "Slow crossing refused")
	for i in Q.RINGS.size():
		center = SectorMaps.origin(1) + Q.RINGS[i]
		if i > 0:
			check(client.autopilot.segment_clear(SectorMaps.origin(1) + Q.RINGS[i - 1], center), "Sling lane %d has room to fly" % i)
		normal = Q.ring_normal(i)
		ship.velocity = normal * 70
		ship.position = center - normal
		Q.tick(session, id, 0.03)
		ship.position = center + normal
		Q.tick(session, id, 0.03)
		check(store.pilots.pilot0.equipment.side_quests.steps[1] == i + 1, "Sling crossing %d" % i)
	ship.map_id = 0
	station(server, client)
	combat.request_station("side_quest", "2", "track")
	await station_settled(client)
	check(board.state().tracked == 2 and board.state().steps[1] == 5, "Switch keeps unclaimed work")
	ship.map_id = 2
	client.player.map_id = 2
	client.activate_map(2)
	client.autopilot.collect_obstacles()
	for i in Q.TOWERS.size():
		check(client.autopilot.segment_clear(SectorMaps.origin(2) + Q.TOWERS[i], SectorMaps.origin(2) + Q.TOWERS[(i + 1) % 3]), "Clear passage to bell %d" % i)
	if DisplayServer.get_name() != "headless":
		client.player.position = SectorMaps.origin(2) + Vector3(730, 420, 810)
		client.player.look_at(SectorMaps.origin(2) + Vector3(875, 440, 1060))
		client.player.sim_rotation = client.player.rotation
		await capture(client, "bells")
	for note in [1, 1, 2, 0, 2, 1]:
		ship.position = SectorMaps.origin(2) + Q.TOWERS[note]
		Q.tick(session, id, 1.2)
		if note == 2 and store.pilots.pilot0.equipment.side_quests.steps[2] < 3:
			check(store.pilots.pilot0.equipment.side_quests.steps[2] == 1, "Wrong bell keeps the accepted prefix")
	ship.map_id = 0
	station(server, client)
	for i in [1, 2]:
		combat.request_station("side_quest", str(i), "1")
		await station_settled(client)
	await settle()
	check(client.story_sites.side.bell_ending == 1 and is_instance_valid(client.story_sites.side.memorial), "Open channel leaves a personal memorial")
	await capture(client, "memorial")
	var disk: Dictionary = PilotStore.new().load_ledger(FileAccess.get_file_as_string(store.path))
	var result: Dictionary = disk.pilots.pilot0.equipment.side_quests
	check(Q.valid(result), "Quest snapshot is valid JSON data")
	check(result.endings == [2, 1, 1] and result.tracked == -1, "All choices committed to the snapshot")
	check(client.credits == 35000 and Research.state(combat.inventory).points == 7, "All three rewards paid")
	check(client.story_state().step == 0 and Q.state(partner.session.combat.inventory) == blank, "Campaign and other pilots unaffected")
	await alongside(server, partner)
	finish()


## A side quest steers the flight guidance. The campaign mission and the hunt keep counting.
func alongside(server: Sector, pilot: Sector) -> void:
	var id := pilot.multiplayer.get_unique_id()
	var combat := pilot.session.combat
	var board := pilot.hud.quests
	var nav := pilot.hud.navigation
	var saved: Dictionary = server.session.store.pilots.pilot1.equipment
	saved["story"] = {"step": 3, "progress": 0}
	server.session.combat.publish_inventory(id)
	station(server, pilot)
	await action(server, pilot, "accept", "scout")
	combat.request_station("side_quest", "0", "track")
	await station_settled(pilot)
	await settle()
	check(Story.current(pilot.story_state()).kind == "Scout" and pilot.active_contracts.has("scout") and board.side.state().tracked == 0,
		"One pilot holds a mission, a hunt and a side quest")
	check(pilot.hud.tracking_side() and nav.suggested_waypoint(pilot.story_state()) == "side0_0_0", "The side quest leads the flight guidance")
	await kill(server, "Scout", [pilot])
	await settle()
	check(pilot.story_state().progress == 1 and pilot.active_contracts.scout.progress == 1 and board.side.state().steps[0] == 0,
		"One Scout counts for the mission and the hunt, not the side quest")
	station(server, pilot)
	pilot.player.position = Sector.SPAWN_POSITION # No reconciliation runs in this fixture.
	pilot.player.velocity = Vector3.ZERO
	pilot.main_menu.select_page("quests")
	await settle()
	check(board.side.visible and board.side.action.is_visible_in_tree() and not board.story_view, "The board opens on the tracked side quest")
	board.show_story()
	check(not board.side.visible and not board.side.action.visible and board.story_choices[3].visible
		and board.contract_objective.text == Story.current(pilot.story_state()).objective and board.objective_state.text == "1 / %d" % Story.current(pilot.story_state()).required, "The Story tab still shows the current mission")
	board.filter_contracts(true)
	check(not board.story_view and board.contract_choices.scout.visible and board.contract_abandon.visible
		and not board.contract_empty.visible and not board.side.rows[0].visible, "My hunts lists only the accepted hunt")
	board.side.open()
	check(board.side.rows[0].visible and not board.contract_abandon.visible and not board.contract_choices.scout.visible
		and not board.story_choices[3].visible, "Side quests replaces the hunt and mission rows")
	board.side.action.pressed.emit()
	await station_settled(pilot)
	board.hide()
	await settle()
	check(not pilot.hud.tracking_side() and not nav.suggested_waypoint(pilot.story_state()).begins_with("side")
		and pilot.active_contracts.scout.progress == 1 and pilot.story_state().progress == 1, "Pausing hands guidance back to the mission")
